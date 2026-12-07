#!/usr/bin/env python3
"""Bake the whole shelf into one GLB (render/assembly.glb) from site/assets/rack.json.

Same scene as the web viewer, flattened for offline tools: Blender renders
(render/render.py), any glTF viewer, CAD reference.  Objects are named
`<category>:<detail>` and carry one material per category so the Blender
script can restyle them.  Units: metres, Y-up (glTF convention).

    python tools/assembly_glb.py [--open 0.0] [--explode 0]
    python tools/assembly_glb.py --explode-bay B2 --out render/bay-exploded.glb   # one bay, laid flat, layers apart
"""

from __future__ import annotations

import argparse
import json
import math
import shutil
import subprocess
from pathlib import Path

import numpy as np
import trimesh
from trimesh.visual.material import PBRMaterial

REPO = Path(__file__).resolve().parents[1]
ASSETS = REPO / "site" / "assets"
OUT = REPO / "render" / "assembly.glb"

MATS = {
    "ladders": ([0.16, 0.18, 0.21, 1], 0.0, 0.62),
    "trays": ([0.23, 0.25, 0.29, 1], 0.0, 0.58),
    "braces": ([1.0, 0.45, 0.12, 1], 0.0, 0.42),
    "frameplates": ([0.19, 0.21, 0.25, 1], 0.0, 0.6),
    "drawers": ([0.90, 0.91, 0.92, 1], 0.0, 0.45),
    "plates": ([0.13, 0.36, 0.86, 1], 0.0, 0.42),
    "chain": ([0.05, 0.05, 0.06, 1], 0.1, 0.5),
    "chainparts": ([1.0, 0.45, 0.12, 1], 0.0, 0.45),
    "cameras": ([0.16, 0.18, 0.21, 1], 0.0, 0.55),
    "psu": ([0.72, 0.74, 0.77, 1], 0.9, 0.3),
    "powerbox": ([0.075, 0.08, 0.09, 1], 0.0, 0.55),
    "powerlabels": ([0.93, 0.92, 0.89, 1], 0.0, 0.6),
    "clear": ([0.89, 0.93, 0.94, 1], 0.0, 0.75),       # matte clear PETG, drawn frosted
    "pcbgreen": ([0.06, 0.24, 0.14, 1], 0.1, 0.42),
    "silver": ([0.78, 0.8, 0.82, 1], 0.95, 0.25),
    "plug": ([0.11, 0.115, 0.13, 1], 0.0, 0.72),        # matte black overmold
    "black": ([0.07, 0.07, 0.08, 1], 0.0, 0.6),
}
USB_BLACK = [0.09, 0.094, 0.106, 1]                    # every USB cable black, as bought
CABLE = {k: USB_BLACK for k in ("c-to-c", "c-to-micro-b", "c-to-mini-b", "c-to-c-straight", "c-to-micro-b-straight",
                                "power", "pc", "ext")} | {"usb-pd": [0.06, 0.06, 0.07, 1]}


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def mat(name_or_rgba, metallic=0.0, rough=0.55):
    """Colours are written as sRGB (like CSS); glTF baseColorFactor is linear."""
    if isinstance(name_or_rgba, str):
        rgba, metallic, rough = MATS[name_or_rgba]
    else:
        rgba = name_or_rgba
    lin = [srgb_to_linear(c) for c in rgba[:3]] + [rgba[3] if len(rgba) > 3 else 1.0]
    return PBRMaterial(baseColorFactor=lin, metallicFactor=metallic, roughnessFactor=rough)


# USB plugs and the panel-mount socket: the parts.glb meshes (mechanical/parts/usb_plugs.scad, sized by
# tools/webscene.py), as in the viewer.  Plug frame: +z into the receptacle, x = width, y = up.
def plug_basis(e: dict) -> np.ndarray:
    """A cable end's frame: +z along `dir` (into the receptacle), y towards `up`, at `at`."""
    z = np.array(e["dir"], float)
    z /= np.linalg.norm(z)
    up = np.array(e.get("up", (0, 0, 1)), float)
    x = np.cross(up, z)
    x = x / np.linalg.norm(x) if np.linalg.norm(x) > 1e-6 else np.array([1.0, 0, 0])
    y = np.cross(z, x)
    B = np.eye(4)
    B[:3, 0], B[:3, 1], B[:3, 2], B[:3, 3] = x, y, z, e["at"]
    return B


def dupont_meshes(e: dict, D: dict) -> list:
    """A Dupont female housing pushed down on a header pin (tools/webscene.py › DUPONT, as site/app.js draws it):
    black and square, a slight shoulder at its back, the contact's latch in its window, the crimp's barrel."""
    w, ln, sh, cr = D["W"], D["L"], D["SHOULDER"], D["CRIMP"]
    B = plug_basis(e)
    parts = [(trimesh.creation.box([w, w, ln - sh], transform=translate([0, 0, -(ln - sh) / 2])), "plug"),
             (trimesh.creation.box([w - 0.3, w - 0.3, sh], transform=translate([0, 0, -ln + sh / 2])), "plug"),
             (trimesh.creation.box([1.1, 0.06, 2.4], transform=translate([0, w / 2 + 0.02, -4.6])), "silver"),
             (trimesh.creation.cylinder(radius=0.76, height=cr, sections=14, transform=translate([0, 0, -ln - cr / 2])),
              "silver")]
    return [with_mat(m, mat(c)).apply_transform(B) for m, c in parts]


def header_meshes(h: dict, H: dict) -> list:
    """A 2.54 mm pin header (rack.json › headers): a black strip per pin, its gold pin from the tail under the
    board to the tip.  Pins up from a board's top (pins [x, y], z), or along `dir` from a face (pins [x, y, z]; an
    SMD header's `tail` 0)."""
    p, base, pin = H["PITCH"], H["BASE"], H["PIN"]
    tail = h.get("tail", H["TAIL"] + 1.6)
    dv = np.asarray(h.get("dir", [0, 0, 1]), float)
    turn = trimesh.geometry.align_vectors([0, 0, 1], dv)
    strips, pins = [], []
    for q in h["pins"]:
        at = np.array([q[0], q[1], q[2] if len(q) > 2 else h["z"]], float)
        strips.append(trimesh.creation.box([p - 0.04, p - 0.04, base],
                                           transform=translate(at + dv * base / 2) @ turn))
        n = tail + base + pin
        pins.append(trimesh.creation.box([0.64, 0.64, n], transform=translate(at + dv * (base + pin - n / 2)) @ turn))
    return [with_mat(trimesh.util.concatenate(strips), mat("black")),
            with_mat(trimesh.util.concatenate(pins), mat([0.84, 0.71, 0.37, 1.0], 1.0, 0.28))]


def plug_meshes(e: dict, geoms: dict, dupont: dict | None = None) -> list:
    """Meshes of one cable end (tools/webscene.py writes them into rack.json), in its space."""
    if e["type"] == "dupont":
        return dupont_meshes(e, dupont)
    t = e["type"] if f"usbplug_{e['type']}_shell" in geoms else "usb-c"
    names = [(f"usbplug_{t}_shell", "silver")]
    if e["type"] in ("ph5", "ph8"):           # the DATA lead's JST PHR-5, the camera lead's PHR-8
        names = [(f"{e['type']}_plug", "powerlabels")]
    elif e.get("style") == "adapter":           # a 90° adapter, its female facing up (the cable's plug stands on it)
        names += [(f"usbplug_{t}_adapter_mold", "plug"), (f"usbplug_{t}_adapter_metal", "silver")]
    else:
        names += [(f"usbplug_{t}_{'right' if e.get('style') == 'right' else 'straight'}", "plug")]
    B = plug_basis(e)
    return [with_mat(geoms[n], mat(m)).apply_transform(B) for n, m in names if n in geoms]


def with_mat(m: trimesh.Trimesh, material) -> trimesh.Trimesh:
    m = m.copy()
    m.visual = trimesh.visual.TextureVisuals(material=material)
    return m


LVGL_FRAMES = REPO / "render" / "assets" / "lvgl"       # tools/lvgl_frame.mjs output (not committed)


def screen_quad(sc: dict):
    """A board's display lit with one frame of the viewer's LVGL demo (rack.json › boards › screen: the image's
    bottom-left, bottom-right and top-left corners in the board's frame, the glass's height): a textured,
    emissive quad 0.05 mm over the glass.  None when tools/lvgl_frame.mjs hasn't written the frame."""
    from PIL import Image
    png = LVGL_FRAMES / f"{sc.get('demo', 'music')}-{sc['px'][0]}x{sc['px'][1]}.png"
    if not png.exists():
        return None
    z = sc["z"] + 0.05
    bl, br, tl = (np.array([*sc[k], z], float) for k in ("bl", "br", "tl"))
    v = np.array([bl, br, br + tl - bl, tl])
    q = trimesh.Trimesh(vertices=v, faces=[[0, 1, 2], [0, 2, 3]], process=False)
    img = Image.open(png).convert("RGB")
    material = PBRMaterial(baseColorTexture=img, emissiveTexture=img, emissiveFactor=[1.0, 1.0, 1.0],
                           metallicFactor=0.0, roughnessFactor=0.15)
    q.visual = trimesh.visual.TextureVisuals(uv=[[0, 0], [1, 0], [1, 1], [0, 1]], material=material)
    return q


def front_frames():
    """Every bay's front display frame from rack.json (tools/lvgl_frame.mjs status): its status changes with the
    population, so it is drawn again at each bake.  Without node, the frames already there."""
    node = shutil.which("node")
    if node:
        subprocess.run([node, str(REPO / "tools" / "lvgl_frame.mjs"), "status"], check=True)
    else:
        print("node not found: the front displays keep their last frames")


def front_screen_quad(s: dict):
    """A drawer front's display lit with its bay's status (rack.json › screens: the active area's bottom-left
    corner and size, on the glass; render/assets/lvgl/status-<bay>.png): a textured, emissive quad facing out of
    the front.  None when its frame isn't there."""
    from PIL import Image
    png = LVGL_FRAMES / f"status-{s['status']['id']}.png"
    if not png.exists():
        return None
    (x, y, z), (w, h) = s["pos"], s["size"]
    v = np.array([[x, y, z], [x + w, y, z], [x + w, y, z + h], [x, y, z + h]], float)
    q = trimesh.Trimesh(vertices=v, faces=[[0, 1, 2], [0, 2, 3]], process=False)
    img = Image.open(png).convert("RGB")
    material = PBRMaterial(baseColorTexture=img, emissiveTexture=img, emissiveFactor=[1.0, 1.0, 1.0],
                           metallicFactor=0.0, roughnessFactor=0.15)
    q.visual = trimesh.visual.TextureVisuals(uv=[[0, 0], [1, 0], [1, 1], [0, 1]], material=material)
    return q


def hex_rgba(h):
    h = h.lstrip("#")
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)] + [1.0]


def part_category(name):
    if name.endswith("_labels") or name.startswith("dataport_ph"):
        return "powerlabels"
    if name in ("mega_camera", "podpcb_dupont"):
        return "black"
    if name == "podpcb_parts":                               # the LEDs and connectors
        return "powerlabels"
    if name == "camera_diffuser":                            # clear PETG
        return "clear"
    if name == "podpcb":
        return "pcbgreen"
    if name == "peg_cam":                                    # the honeycomb plate's cams (orange: you turn them)
        return "chainparts"
    if name.startswith("peg_"):                              # its stops, pins, cam bases, bobbin (white PETG)
        return "powerlabels"
    if name.startswith(("dataport_pcb", "dataport_usb")):       # the DATA board, and the DATA ×4 one (…_x4)
        return "pcbgreen" if name.startswith("dataport_pcb") else "silver"
    for prefix, cat in (("ladder_", "ladders"), ("brace_", "braces"), ("tray", "trays"), ("floor_plate", "frameplates"),
                        ("cap_plate", "frameplates"), ("drawer", "drawers"), ("chain_", "chainparts"),
                        ("plate", "plates"), ("slot_bin", "plates"), ("camera_", "cameras"), ("power_box_", "powerbox")):
        if name.startswith(prefix):
            return cat
    return "trays"


def rot_xyz(deg):
    rx, ry, rz = (math.radians(d) for d in deg)
    return (trimesh.transformations.rotation_matrix(rz, [0, 0, 1])
            @ trimesh.transformations.rotation_matrix(ry, [0, 1, 0])
            @ trimesh.transformations.rotation_matrix(rx, [1, 0, 0]))


def translate(v):
    return trimesh.transformations.translation_matrix(v)


def tube(points, radius, sides=10):
    """Simple swept circle along a polyline (Catmull-Rom smoothed)."""
    p = np.asarray(points, float)
    if len(p) > 2:  # smooth
        q = [p[0]]
        for i in range(len(p) - 1):
            p0, p1, p2, p3 = p[max(i - 1, 0)], p[i], p[i + 1], p[min(i + 2, len(p) - 1)]
            for t in np.linspace(0, 1, 5)[1:]:
                q.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t ** 2
                                + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
        p = np.asarray(q)
    n = len(p)
    tang = np.gradient(p, axis=0)
    tang /= np.linalg.norm(tang, axis=1, keepdims=True) + 1e-12
    ref = np.array([0, 0, 1.0])
    verts, faces = [], []
    normal = np.cross(tang[0], ref)
    if np.linalg.norm(normal) < 1e-6:
        normal = np.cross(tang[0], [1, 0, 0])
    normal /= np.linalg.norm(normal)
    for i in range(n):
        # parallel transport
        normal = normal - np.dot(normal, tang[i]) * tang[i]
        normal /= np.linalg.norm(normal) + 1e-12
        binorm = np.cross(tang[i], normal)
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(p[i] + radius * (math.cos(a) * normal + math.sin(a) * binorm))
    for i in range(n - 1):
        for k in range(sides):
            a, b = i * sides + k, i * sides + (k + 1) % sides
            c, d = a + sides, b + sides
            faces += [[a, b, d], [a, d, c]]
    return trimesh.Trimesh(np.asarray(verts), np.asarray(faces), process=False)


def chain_path(ch, frac):
    t = ch["travel"] * frac
    fx, fy = ch["fixed"]
    mx, my = ch["moving_x"], ch["moving_y"] - t
    b, r = ch["bend_y"] - t / 2, ch["radius"]
    cx = (fx + mx) / 2
    pts = [(fx, y) for y in np.arange(fy, b, 3)]
    pts += [(cx + r * math.cos(a), b + r * math.sin(a)) for a in np.linspace(math.pi, 0, 25)]
    pts += [(mx, y) for y in np.arange(b - 3, my, -3)] + [(mx, my)]
    o = ch["origin"]
    return np.array([(o[0] + x, o[1] + y, o[2] + ch["z"]) for x, y in pts])


BOARD_MODELS = REPO / "render" / "assets" / "boards"      # tools/board_models.py output (not committed)
_LIB = None
_MODELS: dict = {}


def real_board(b):
    """The vendor's 3D model of this board, if tools/board_models.py normalised one, turned like
    rackcfg.orient_board() turns the board (debug USB towards the drawer rear)."""
    global _LIB
    f = BOARD_MODELS / f"{b['id']}.norm.glb"
    if not f.exists():
        return None
    if _LIB is None:
        import yaml
        _LIB = yaml.safe_load((REPO / "mechanical" / "boards" / "boards.yaml").read_text(encoding="utf-8"))["boards"]
    spec = _LIB[b["id"]]
    w, l = spec["size"]
    edge = spec.get("usb", {}).get("edge", "top")
    M = np.eye(4)
    if edge == "bottom":
        M = translate([w, l, 0]) @ rot_xyz([0, 0, 180])
    elif edge == "left":
        M = translate([0, w, 0]) @ rot_xyz([0, 0, -90])
    elif edge == "right":
        M = translate([l, 0, 0]) @ rot_xyz([0, 0, 90])
    if b.get("usb_side", spec.get("orient") == "side"):   # rear edge → right edge (rackcfg.orient_board); a
        # converted bay's board faces the port wall whatever its library orient (the scene's usb_side says)
        top_w = w if edge in ("top", "bottom") else l
        M = translate([0, top_w, 0]) @ rot_xyz([0, 0, -90]) @ M
    if b["id"] not in _MODELS:          # its parts merged by material (board_models.by_material, as the viewer's
        import board_models             # copy): a few dozen meshes rather than one per CAD body
        sc, _ = board_models.by_material(board_models.baked(trimesh.load(f, force="scene")), b["id"])
        _MODELS[b["id"]] = [sc.geometry[g].copy().apply_transform(tf) for tf, g in
                            (sc.graph[n] for n in sc.graph.nodes_geometry)]
    return [m.copy().apply_transform(M) for m in _MODELS[b["id"]]]


def board_meshes(b):
    w, l = b["size"][:2]
    out = [with_mat(trimesh.creation.box([w, l, 1.6], transform=translate([w / 2, l / 2, 0.8])),
                    mat(hex_rgba(b["color"]), 0.05, 0.5))]
    rng = np.random.default_rng(abs(hash(b["id"] + b["bay"])) % 2 ** 32)
    side = b.get("usb_side")                  # the USB on the right edge instead of the rear one
    for i in range(max(3, int(w * l / 1400))):
        cw, cl = 4 + rng.random() * min(14, w * .3), 4 + rng.random() * min(14, l * .25)
        cx = 3 + rng.random() * max(1, w - cw - (14 if side else 6))
        cy = 3 + rng.random() * max(1, l - cl - (6 if side else 14))
        h = 1 + rng.random() * 1.4
        out.append(with_mat(trimesh.creation.box([cw, cl, h], transform=translate([cx + cw / 2, cy + cl / 2, 1.6 + h / 2])),
                            mat("black" if i % 3 else "silver")))
    # header rows along the two edges either side of the USB edge
    if (l > 24 and w > 40) if side else (w > 24 and l > 40):
        for e in ((1.2, l - 3.7) if side else (1.2, w - 3.7)):
            size, at = ([w * .62, 2.5, 8.5], [w * .5, e + 1.25]) if side else ([2.5, l * .62, 8.5], [e + 1.25, l * .5])
            out.append(with_mat(trimesh.creation.box(size, transform=translate([*at, 1.6 + 4.25])), mat("black")))
    for ux in (b.get("usb_x"), b.get("usb2_x")):
        if ux is not None and b.get("usb_side"):
            out.append(with_mat(trimesh.creation.box([7.4, 9, 3.2], transform=translate([w - 2.9, ux, 1.6 + 1.6])),
                                mat("silver")))
        elif ux is not None:
            out.append(with_mat(trimesh.creation.box([9, 7.4, 3.2], transform=translate([ux, l - 2.9, 1.6 + 1.6])),
                                mat("silver")))
    return out


# stack-up order of one bay, for --explode-bay (multiples of the layer gap, along the shelf normal)
BAY_LAYERS = [("pcb:data-port", 3), ("pcb:camera-pod", 4), ("dataport", 3), ("podpcb", 4), ("tray", 0), ("chain", 1), ("pcb", 1), ("led", 1), ("drawer", 3), ("plate", 4), ("boards", 5),
              ("camera", 4), ("mega", 4)]   # the pod already hangs a row pitch higher


def bay_layer(name):
    return next((k for key, k in BAY_LAYERS if key in name), None)


def build(open_frac=None, explode=0.0, out_path=OUT, with_pc=False, explode_bay=None, gap=45.0, open_bays=(),
          hq=False):
    scene_json = json.loads((ASSETS / "rack.json").read_text(encoding="utf-8"))
    parts_glb = ASSETS / "parts.glb"
    if hq:
        # full-resolution printed parts for the renders ($fn=64, not decimated like the viewer's)
        parts_glb = REPO / "render" / "parts-hq.glb"
        stls = list((REPO / "mechanical" / "stl").glob("*.stl"))
        if not parts_glb.exists() or any(s.stat().st_mtime > parts_glb.stat().st_mtime for s in stls):
            # rebuilt when any STL is newer: a stale cache silently drops parts renamed since
            import sys
            sys.path.insert(0, str(REPO / "tools"))
            import rackcfg
            import webscene
            webscene.build_parts_glb(rackcfg.load(), rackcfg.load_boards(), hq=True)
    parts = trimesh.load(parts_glb)
    geoms = {}
    for node in parts.graph.nodes_geometry:
        tf, g = parts.graph[node]
        geoms[node] = parts.geometry[g].copy().apply_transform(tf)
    pcb = {}
    for name in ("bay-node", "power-hub", "camera-pod", "data-port-x4", "data-port-x4-base",
                 "data-port-x6"):
        # the v2's viewer copy is meshopt-compressed (trimesh can't read it): its plain twin from tools/pcb_glb.py
        f = REPO / "render" / "assets" / "pcb" / f"{name}.glb"
        f = f if f.exists() else ASSETS / "pcb" / f"{name}.glb"
        if f.exists():
            s = trimesh.load(f)
            pcb[name] = [(s.geometry[g].copy().apply_transform(tf)) for tf, g in
                         (s.graph[n] for n in s.graph.nodes_geometry)]
    rows = scene_json["rack"]["rows"]
    travel = scene_json["rack"]["drawer_travel"]
    row_tf = []
    for i, r in enumerate(rows):
        T = translate(np.add(r["origin"], [0, 0, explode * i * 150])) @ rot_xyz([r["tilt"], 0, 0])
        row_tf.append(T)
    initial = {c["bay"]: c["open"] for c in scene_json["chains"]}
    flat = np.eye(4)
    if explode_bay:
        base = next(i for i in scene_json["instances"] if i.get("bay") == explode_bay and i["part"] == "tray")
        flat = np.linalg.inv(row_tf[base["row"]])

    def place(space, row, local):
        return (row_tf[row] if space == "row" and row is not None else
                translate([0, 0, explode * (row or 0) * 150]) if row is not None else np.eye(4)) @ local

    def drawer_dy(item):
        if not item.get("movable") or not item.get("bay"):
            return 0.0
        if item["bay"] in open_bays:
            return -travel * (1.0 - initial.get(item["bay"], 0))
        if open_frac is None:
            return 0.0
        return -travel * (open_frac - initial.get(item["bay"], 0))

    out = trimesh.Scene()
    k = 0

    def add(mesh, name, T, bay=None, layer=None):
        nonlocal k
        if explode_bay:
            layer = bay_layer(name) if layer is None else layer
            if bay != explode_bay or layer is None:
                return
            T = translate([0, 0, layer * gap]) @ flat @ T
        k += 1
        out.add_geometry(mesh, node_name=f"{name}#{k}", geom_name=f"{name}#{k}", transform=T)

    for it in scene_json["instances"]:
        g = geoms.get(it["part"])
        if g is None:
            continue
        local = translate(np.add(it["pos"], [0, drawer_dy(it), 0])) @ rot_xyz(it["rot"])
        add(with_mat(g, mat(part_category(it["part"]))), f"{part_category(it['part'])}:{it['part']}",
            place(it.get("space"), it.get("row"), local), it.get("bay"))
    for b in scene_json["boards"]:
        # a dense bay's board stands on edge: turned about y round its PCB's corner (rack.json › boards › rot)
        local = translate(np.add(b["pos"], [0, drawer_dy(b), 0])) @ rot_xyz(b.get("rot", [0, 0, 0]))
        for m in real_board(b) or board_meshes(b):
            add(m, f"boards:{b['id']}", place("row", b["row"], local), b.get("bay"))
        if b.get("screen") and (q := screen_quad(b["screen"])) is not None:
            add(q, f"screen:{b['id']}", place("row", b["row"], local), b.get("bay"))
    for p in scene_json["pcbs"]:
        dy = drawer_dy(p) if p.get("movable") else 0.0
        for m in pcb.get(p["board"], []):
            add(m, f"pcb:{p['board']}", place(p.get("space"), p.get("row"),
                                              translate(np.add(p["pos"], [0, dy, 0])) @ rot_xyz(p.get("rot", [0, 0, 0]))),
                p.get("bay"))
    for bx in scene_json["boxes"]:
        m = trimesh.creation.box(bx["size"], transform=translate(np.array(bx["size"]) / 2))
        dy = drawer_dy(bx) if bx.get("movable") else 0.0
        add(with_mat(m, mat("psu") if bx["kind"] == "psu" else mat(hex_rgba(bx["color"]))), f"{bx['kind']}:{bx.get('bay', '')}",
            place(bx.get("space"), bx.get("row"), translate(np.add(bx["pos"], [0, dy, 0]))), bx.get("bay"),
            bay_layer("drawer") if bx.get("layer") == "drawers" else None)   # the front display goes with its drawer
    if scene_json.get("screens"):
        front_frames()
    for s in scene_json.get("screens", []):          # the drawer fronts' displays, each its bay's status
        if (q := front_screen_quad(s)) is not None:
            dy = drawer_dy(s) if s.get("movable") else 0.0
            add(q, f"screen:front:{s['bay']}", place(s.get("space"), s.get("row"), translate([0, dy, 0])), s.get("bay"),
                bay_layer("drawer"))
    for h in scene_json.get("headers", []):          # pin headers, pins up (the boards', the DATA ×4's)
        dy = drawer_dy(h) if h.get("movable") else 0.0
        for m in header_meshes(h, scene_json["header"]):
            add(m, f"boards:header:{h.get('board', '')}", place(h.get("space"), h.get("row"), translate([0, dy, 0])),
                h.get("bay"))
    for led in scene_json.get("leds", []):
        rgb = hex_rgba(led["color"])[:3]
        em = PBRMaterial(baseColorFactor=[*(srgb_to_linear(c) for c in rgb), 1.0], emissiveFactor=rgb,
                         metallicFactor=0.0, roughnessFactor=0.3)
        m = trimesh.creation.cylinder(radius=1.5, height=1.2, sections=16,
                                      transform=translate([0, 0.6, 0]) @ rot_xyz([90, 0, 0]))
        add(with_mat(m, em), f"led:{led.get('bay', 'power')}",
            place(led.get("space", "row"), led.get("row"), translate(led["pos"])), led.get("bay"))
    for ch in scene_json["chains"]:
        link = trimesh.creation.box([ch["pitch"] * 0.94, ch["height"], ch["width"]])
        frac = 1.0 if ch["bay"] in open_bays else (ch["open"] if open_frac is None else open_frac)
        pts = chain_path(ch, frac)
        seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
        cum = np.concatenate([[0], np.cumsum(seg)])
        links = []
        for d in np.arange(ch["pitch"] / 2, cum[-1], ch["pitch"]):
            i = min(np.searchsorted(cum, d) - 1, len(seg) - 1)
            t = (d - cum[i]) / max(seg[i], 1e-9)
            pos = pts[i] + t * (pts[i + 1] - pts[i])
            R = trimesh.geometry.align_vectors([1, 0, 0], (pts[i + 1] - pts[i]) / max(seg[i], 1e-9))
            links.append(link.copy().apply_transform(translate(pos) @ R))
        add(with_mat(trimesh.util.concatenate(links), mat("chain")), f"chain:{ch['bay']}",
            place("row", ch["row"], np.eye(4)), ch["bay"])
    for c in scene_json["cables"]:
        if c["kind"] == "pc" and not with_pc:
            continue
        col = c.get("color")
        rgba = hex_rgba(col) if col else CABLE.get(c.get("type") or c["kind"], [0.5, 0.5, 0.5, 1])
        pts = np.array(c["points"], float)
        if c.get("space", "row") == "row" and c.get("movable"):
            pts = pts + [0, drawer_dy(c), 0]
        add(with_mat(tube(pts, c.get("radius", 1.5)), mat(rgba, 0, 0.5)), f"cable:{c['kind']}",
            place(c.get("space"), c.get("row"), np.eye(4)))
        dy = drawer_dy(c) if c.get("space", "row") == "row" and c.get("movable") else 0.0
        for e in c.get("ends", []):
            for m in plug_meshes(e, geoms, scene_json.get("dupont")):
                add(m, f"plug:{c['kind']}", place(c.get("space"), c.get("row"), translate([0, dy, 0])), c.get("bay"))
    # mm, Z-up → m, Y-up
    out.apply_transform(rot_xyz([-90, 0, 0]))
    out.apply_scale(0.001)
    dst = Path(out_path)
    dst.parent.mkdir(parents=True, exist_ok=True)
    out.export(dst)
    print("wrote", dst, f"{dst.stat().st_size / 1e6:.1f} MB, {len(out.geometry)} objects")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--open", type=float, default=None, help="open every drawer by this fraction")
    ap.add_argument("--explode", type=float, default=0.0)
    ap.add_argument("--out", default=str(OUT))
    ap.add_argument("--with-pc-cable", action="store_true", help="include the demo laptop cable")
    ap.add_argument("--explode-bay", metavar="BAY", help="only this bay, laid flat, its layers pulled apart")
    ap.add_argument("--gap", type=float, default=45.0, help="layer gap for --explode-bay (mm)")
    ap.add_argument("--open-bays", metavar="B3,B4", help="also pull these drawers fully out")
    ap.add_argument("--hq", action="store_true", help="full-resolution part meshes (render/parts-hq.glb)")
    a = ap.parse_args()
    build(a.open, a.explode, a.out, a.with_pc_cable, a.explode_bay, a.gap,
          tuple(b for b in (a.open_bays or "").split(",") if b), a.hq)
