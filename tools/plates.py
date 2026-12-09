#!/usr/bin/env python3
"""Print plates for the first rack (A1 + A2 side by side in one row) on a Bambu Lab H3C.

    python tools/plates.py                  # write every plate's Bambu Studio project to mechanical/plates/
    python tools/plates.py ladder_a_cap_petg  # just that one
    python tools/plates.py --slice          # also slice them with Bambu Studio's CLI: time and grams in plates.json
    python tools/plates.py --table          # the plates' table for docs/print-plates.md

Each project carries its parts placed on the 330 x 320 mm bed (from mechanical/stl/), the process, the filament and
its colour, the pegs' brims and a brim ear on each stacking hook's tip.  Bambu Studio must be installed: the process
and the filament are its system presets with the few changes below.
"""

from __future__ import annotations

import argparse
import io
import json
import math
import re
import subprocess
import sys
import tempfile
import uuid
import zipfile
from pathlib import Path

import numpy as np
import trimesh

REPO = Path(__file__).resolve().parents[1]
MECH = REPO / "mechanical"
STL = MECH / "stl"
OUT = MECH / "plates"
TEMPLATE = OUT / "project_template.json"   # a project's settings as Bambu Studio saves them for the H3C
APP = Path("/Applications/BambuStudio.app/Contents")
PROFILES = APP / "Resources/profiles/BBL"
BAMBU = APP / "MacOS/BambuStudio"

# the system presets' changes, on every plate (docs/mechanical.md › Printing)
PROCESS_CHANGES = {
    "wall_loops": "3",
    "sparse_infill_pattern": "gyroid",
    "sparse_infill_acceleration": ["8000", "8000", "8000"],
    "xy_hole_compensation": "0.1",
    "thick_bridges": "1",               # the tray's ledges bridge the row cable's window
    "bridge_flow": "0.9",
    "bridge_speed": ["25", "25", "25"],
}
PRESETS = {                             # name: (process, filament)
    "petg": ("0.20mm Standard @BBL H3C", "Bambu PETG Basic @BBL H3C"),
    "pla": ("0.20mm Standard @BBL H3C", "Bambu PLA Basic @BBL H3C"),
    "pla_016": ("0.16mm Standard @BBL H3C", "Bambu PLA Basic @BBL H3C"),   # the power box's labels
}
BLACK, WHITE, CLEAR, GREY = "#000000", "#FFFFFF", "#E8F1F5", "#8E9089"   # grey: test pieces

# ------------------------------------------------------------------ the stacking hooks' tips
# For its first layers a hook stands alone on the bed, cut off from the band by its reliefs: a brim ear (Bambu Studio's
# painted brim ears) on its tip holds it down.  The tips in the STL's plane (x = frame Y, y = frame Z), as ladder.scad
# draws them, from the rack's config and lib/panels.scad.


def scad_values(path: Path) -> dict:
    return {k: eval(v) for k, v in re.findall(r"^(\w+)\s*=\s*([-\d.\[\], ]+);", path.read_text(), re.M)}


CFG = scad_values(MECH / "generated/config.scad") | scad_values(MECH / "lib/panels.scad")
HOOKED = {"ladder_a": 0, "ladder_b": 1, "ladder_c": 2, "ladder_cap": len(CFG["ROW_HEIGHTS"])}   # part: its row
EAR_R = 5


def hook_tips(k: int) -> list[tuple[float, float]]:
    t = math.radians(CFG["FRAME_TILT"])
    rows = CFG["ROW_HEIGHTS"]
    z0 = CFG["FRAME_BASE_H"] + sum(rows[min(i, len(rows) - 1)] for i in range(k))
    d = -CFG["HOOK_DROP"]
    return [(CFG["FRAME_ROW_Y0"] + y * math.cos(t) - d * math.sin(t), z0 + y * math.sin(t) + d * math.cos(t))
            for y in CFG["HOOK_Y"]]


# ------------------------------------------------------------------ the plates


def obj(label: str, parts: list, x: float, y: float, **own: str) -> dict:
    """An object centred at (x, y) on the bed: parts [(STL name, filament 1-based, rotation about z in degrees)],
    and its own process settings (Bambu Studio's keys), if any."""
    return {"label": label, "parts": parts, "x": x, "y": y, "own": own}


PEGS = ["peg_cam"] * 4 + ["peg_stop_h6"] * 4 + ["peg_base_h6"] * 2 + ["peg_base_h9"] * 2 + ["peg_pin_d21_h9"] * 2

# name: preset, colours (filament 1, 2), copies to print, objects
PLATES = {
    # ladders: one per column boundary (left, middle, right)
    "ladders_base_petg": ("petg", [BLACK], 1, [obj("ladder_base_1", [("ladder_base", 1, 90)], 85, 160),
                                                obj("ladder_base_2", [("ladder_base", 1, 90)], 245, 160)]),
    "ladder_base_petg": ("petg", [BLACK], 1, [obj("ladder_base", [("ladder_base", 1, 90)], 165, 160)]),
    "ladder_a_cap_petg": ("petg", [BLACK], 3, [obj("ladder_a", [("ladder_a", 1, 0)], 112, 160),
                                               obj("ladder_cap", [("ladder_cap", 1, 90)], 270, 160)]),
    "ladder_cap_petg": ("petg", [BLACK], 0, [obj("ladder_cap", [("ladder_cap", 1, 90)], 165, 160)]),   # a spare
    # the rear braces of one bay (base and row A): one plate per bay
    "braces_petg": ("petg", [BLACK], 2, [obj("brace_a", [("brace_a", 1, 0)], 165, 101.05),
                                         obj("brace_base", [("brace_base", 1, 0)], 165, 218.95)]),
    # the DATA board cradles
    "cradles_petg": ("petg", [BLACK], 1, [
        obj("cradle_1", [("x4_cradle", 1, 0)], 165, 95), obj("cradle_2", [("x4_cradle", 1, 0)], 165, 140),
        obj("strip_1", [("x4_strip", 1, 0)], 165, 175), obj("strip_2", [("x4_strip", 1, 0)], 165, 190)]),
    # the camera pod and its screw
    "pod_petg": ("petg", [BLACK], 1, [obj("camera_pod", [("camera_pod", 1, 0)], 150, 160),
                                      # its thread's lower flank overhangs 0.6 mm in 0.35 mm of height
                                      obj("camera_screw", [("camera_screw", 1, 0)], 235, 160, layer_height="0.12")]),
    # the board plates' pegs
    "pegs_petg": ("petg", [BLACK], 1, [obj(f"{n}_{k}", [(n, 1, 0)], 85 + 20 * (k % 9), 147.5 + 25 * (k // 9))
                                       for k, n in enumerate(PEGS)]),
    # the camera's window in clear PETG: its outer face on the textured plate comes out matte
    "diffuser_petg_clear": ("petg", [CLEAR], 1, [obj("diffuser", [("camera_diffuser", 1, 0)], 165, 160)]),
    # the front clips: floor (front row) and cap (back row), on the left, middle and right ladders
    "clips_petg": ("petg", [BLACK], 1, [obj(f"clip_{p}_{s}", [(f"clip_{p}_{s}", 1, 0)], 130 + 35 * i, 150 + 25 * j)
                                        for j, p in enumerate(("floor", "cap"))
                                        for i, s in enumerate(("left", "middle", "right"))]),
    # the bars across the ladders' front edges, low and high (front_bar.scad): 343 mm long, along the bed's diagonal
    "front_bars": ("pla", [BLACK], 1, [obj(f"front_bar_{k + 1}", [("front_bar", 1, 44)], 165 + 8.5 * s, 160 - 8.8 * s)
                                       for k, s in enumerate((-1, 1))]),
    "covers_petg": ("petg", [BLACK], 1, [obj("cover_1", [("cover_box4", 1, 0)], 165, 120),
                                         obj("cover_2", [("cover_box4", 1, 0)], 165, 200)]),
    # the two drawers' drag chains: anchor, foot, 8 links and their bars each
    "chain_petg": ("petg", [BLACK], 1, [
        *[obj(f"anchor_{k + 1}", [("chain_anchor", 1, 0)], 95 + 30 * k, 205) for k in range(2)],
        *[obj(f"foot_{k + 1}", [("chain_foot", 1, 0)], 155 + 25 * k, 205) for k in range(2)],
        *[obj(f"link_{k + 1}", [("chain_link", 1, 0)], 100 + 40 * (k % 4), 110 + 22 * (k // 4)) for k in range(16)],
        *[obj(f"bar_{k + 1}", [("chain_bar", 1, 0)], 100 + 10 * (k % 8), 230 + 14 * (k // 8)) for k in range(16)]]),
    # one short chain to try first: the anchor, the foot, 2 links and their bars
    "chain_test_petg": ("petg", [BLACK], 0, [
        obj("anchor", [("chain_anchor", 1, 0)], 140, 160), obj("foot", [("chain_foot", 1, 0)], 165, 160),
        *[obj(f"link_{k + 1}", [("chain_link", 1, 0)], 195, 149 + 22 * k) for k in range(2)],
        *[obj(f"bar_{k + 1}", [("chain_bar", 1, 0)], 220 + 10 * k, 160) for k in range(2)]]),
    # another way to close the links, one test link each: a hinged bar, soft (one dot) and firm (two dots)
    "chain_closure_test_petg": ("petg", [BLACK], 0, [
        obj(n, [(f"chain_link_{n}", 1, 0)], x, 160) for n, x in (("hinge_soft", 150), ("hinge_firm", 185))]),
    # and a slot between two lips, the wires pressed in one by one: 1, 1.2 and 1.4 mm (one, two and three dots)
    "chain_slot_test_petg": ("petg", [BLACK], 0, [
        obj(f"slot_{n}", [(f"chain_link_slot_{n}", 1, 0)], x, 160) for n, x in (("1", 132.5), ("1_2", 167.5), ("1_4", 202.5))]),
    # A2's slot bin: PETG, its thin walls stand on the bed, their feet across the layers
    "slot_bin_petg": ("petg", [BLACK], 1, [obj("slot_bin", [("slot_bin", 1, 0)], 165, 160)]),
    # three pieces of its wall, to break: how strong its walls really are across the layers (slot_bin.scad › test_piece)
    "slot_bin_test_petg": ("petg", [BLACK], 0, [obj(f"wall_{k + 1}", [("slot_bin_test", 1, 0)], 105 + 60 * k, 160)
                                                for k in range(3)]),
    # A1 (left latch) and A2 (right latch)
    "tray": ("pla", [BLACK], 1, [obj("tray", [("tray", 1, 0)], 165, 160)]),
    "tray_right": ("pla", [BLACK], 1, [obj("tray_right", [("tray_right", 1, 0)], 165, 160)]),
    "drawer": ("pla", [BLACK], 1, [obj("drawer", [("drawer", 1, 0)], 165, 160)]),
    "drawer_fronts": ("pla", [BLACK], 1, [
        obj("drawer", [("drawer", 1, 0)], 84, 160),
        obj("front_1", [("drawer_front_plain", 1, 90)], 185, 160), obj("front_2", [("drawer_front_plain", 1, 90)], 232, 160)]),
    # two plain fronts with the seat's teeth under them (lib/carrier.scad › SEAT_*), to try on a drawer: catch, notch
    "drawer_fronts_seat_test": ("pla", [GREY], 0, [obj(f"front_{k}", [(f"drawer_front_plain_{k}", 1, 90)], x, 160)
                                                  for k, x in (("catch", 137.5), ("notch", 192.5))]),
    "plate": ("pla", [BLACK], 1, [obj("plate", [("plate", 1, 0)], 165, 160)]),   # A1's
    "floor_plate": ("pla", [BLACK], 1, [obj("floor_plate", [("floor_plate", 1, 0)], 165, 160)]),
    "floor_plate_right": ("pla", [BLACK], 1, [obj("floor_plate_right", [("floor_plate_right", 1, 0)], 165, 160)]),
    "cap_plate": ("pla", [BLACK], 1, [obj("cap_plate", [("cap_plate", 1, 0)], 165, 160)]),
    "cap_plate_right_petg": ("petg", [BLACK], 1, [obj("cap_plate_right", [("cap_plate_right", 1, 0)], 165, 160)]),
    # the power box, its labels and the bay labels inlaid in white
    "power_box": ("pla_016", [BLACK, WHITE], 1, [
        obj("power_box_base", [("power_box_base", 1, 0), ("power_box_labels", 2, 0)], 165, 160),
        obj("label_a1", [("bay_label_a1", 1, 0), ("bay_label_a1_inlay", 2, 0)], 250, 120),
        obj("label_a2", [("bay_label_a2", 1, 0), ("bay_label_a2_inlay", 2, 0)], 250, 145)]),
    "power_box_lid": ("pla", [BLACK], 1, [obj("power_box_lid", [("power_box_lid", 1, 0)], 165, 160)]),
}

# ------------------------------------------------------------------ Bambu Studio projects


def system_preset(kind: str, name: str) -> dict:
    """A Bambu Studio system preset with everything it inherits."""
    index = {}
    for f in (PROFILES / kind).rglob("*.json"):
        try:
            d = json.loads(f.read_text())
        except (ValueError, UnicodeDecodeError):
            continue
        if "name" in d:
            index[d["name"]] = d

    def flat(n):
        d = dict(index[n])
        parent = d.pop("inherits", None)
        return flat(parent) | d if parent else d
    return flat(name)


def fmt(v: float) -> str:
    s = f"{v:.5f}".rstrip("0").rstrip(".")
    return "0" if s in ("", "-0") else s


def plate_mesh(o: dict) -> tuple[list, tuple]:
    """The object's parts, rotated and centred on their common box (x, y, z): Bambu Studio's object coordinates."""
    meshes = []
    for name, fil, rot in o["parts"]:
        m = trimesh.load(STL / f"{name}.stl", force="mesh")
        if rot:
            m.apply_transform(trimesh.transformations.rotation_matrix(math.radians(rot), [0, 0, 1]))
        meshes.append((name, fil, m))
    lo = np.min([m.bounds[0] for _, _, m in meshes], axis=0)
    hi = np.max([m.bounds[1] for _, _, m in meshes], axis=0)
    c = (lo + hi) / 2
    return [(n, f, m.vertices - c, m.faces) for n, f, m in meshes], (c, lo, hi)


def project(name: str) -> bytes:
    preset, colours, _, objects = PLATES[name]
    process_name, filament_name = PRESETS[preset]
    nfil = max(f for o in objects for _, f, _ in o["parts"])
    def uid(*k):                        # stable ids: the same plate writes the same file
        return uuid.uuid5(uuid.NAMESPACE_URL, "/".join(["hw-testing-rack/plates", name, *map(str, k)]))
    ns = ('xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" '
          'xmlns:BambuStudio="http://schemas.bambulab.com/package/2021" '
          'xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06"')
    hdr = '<?xml version="1.0" encoding="UTF-8"?>\n'
    files, tops, items, cfg_objs, insts, ears = {}, [], [], [], [], []
    mesh_id, top_id = 0, 100
    for k, o in enumerate(objects, start=1):
        path = f"3D/Objects/object_{k}.model"
        parts, (c, lo, hi) = plate_mesh(o)
        meshes, comps, cfg_parts = [], [], []
        for pname, fil, verts, faces in parts:
            mesh_id += 1
            vs = "".join(f'<vertex x="{fmt(x)}" y="{fmt(y)}" z="{fmt(z)}"/>' for x, y, z in verts)
            ts = "".join(f'<triangle v1="{a}" v2="{b}" v3="{cc}"/>' for a, b, cc in faces)
            meshes.append(f'<object id="{mesh_id}" p:UUID="{uid(k, pname, mesh_id)}" type="model"><mesh>'
                          f'<vertices>{vs}</vertices><triangles>{ts}</triangles></mesh></object>')
            comps.append(f'<component p:path="/{path}" objectid="{mesh_id}" p:UUID="{uid(k, "c", mesh_id)}" '
                         'transform="1 0 0 0 1 0 0 0 1 0 0 0"/>')
            cfg_parts.append(f'<part id="{mesh_id}" subtype="normal_part"><metadata key="name" value="{pname}"/>'
                             f'<metadata key="extruder" value="{fil}"/></part>')
        files[path] = (f'{hdr}<model unit="millimeter" xml:lang="en-US" {ns} requiredextensions="p">'
                       f'<metadata name="BambuStudio:3mfVersion">1</metadata><resources>{"".join(meshes)}</resources>'
                       '<build/></model>')
        top_id += 1
        tops.append(f'<object id="{top_id}" p:UUID="{uid(k, "top")}" type="model"><components>{"".join(comps)}'
                    '</components></object>')
        items.append(f'<item objectid="{top_id}" p:UUID="{uid(k, "item")}" transform="1 0 0 0 1 0 0 0 1 '
                     f'{fmt(o["x"])} {fmt(o["y"])} {fmt((hi[2] - lo[2]) / 2)}" printable="1"/>')
        own = dict(o["own"])
        if o["label"].startswith("peg_") and not o["label"].startswith("peg_cam"):
            own |= {"brim_type": "outer_only", "brim_width": "5", "brim_object_gap": "0.1"}   # they stand on their plug
        tips = []
        for pname, _, rot in o["parts"]:
            if pname in HOOKED:
                cr, sr = math.cos(math.radians(rot)), math.sin(math.radians(rot))
                tips += [(x * cr - y * sr, x * sr + y * cr) for x, y in hook_tips(HOOKED[pname])]
        if tips:
            own |= {"brim_type": "brim_ears"}
            # object coordinates, at the bed (z at or under it, or Bambu Studio skips the ear)
            ears.append(f"object_id={k}|" + " ".join(f"{x - c[0]:f} {y - c[1]:f} {lo[2] - c[2] - 0.001:f} {EAR_R:f}"
                                                     for x, y in tips))
        meta = "".join(f'<metadata key="{key}" value="{v}"/>' for key, v in own.items())
        cfg_objs.append(f'<object id="{top_id}"><metadata key="name" value="{o["label"]}"/>'
                        f'<metadata key="extruder" value="{o["parts"][0][1]}"/>{meta}{"".join(cfg_parts)}</object>')
        insts.append(f'<model_instance><metadata key="object_id" value="{top_id}"/><metadata key="instance_id" value="0"/>'
                     f'<metadata key="identify_id" value="{200 + k}"/></model_instance>')

    main = (f'{hdr}<model unit="millimeter" xml:lang="en-US" {ns} requiredextensions="p">'
            '<metadata name="Application">BambuStudio-02.09.02.62</metadata><metadata name="BambuStudio:3mfVersion">1</metadata>'
            f'<metadata name="Title">{name}</metadata><resources>{"".join(tops)}</resources>'
            f'<build p:UUID="{uid("build")}">{"".join(items)}</build></model>')
    cfg = (f'{hdr}<config>{"".join(cfg_objs)}<plate><metadata key="plater_id" value="1"/>'
           f'<metadata key="plater_name" value="{name}"/><metadata key="locked" value="false"/>{"".join(insts)}</plate></config>')
    ct = (f'{hdr}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>'
          '<Default Extension="config" ContentType="text/xml"/></Types>')
    def rel(targets):
        return (f'{hdr}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                + "".join(f'<Relationship Target="/{t}" Id="rel-{i}" '
                          'Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>'
                          for i, t in enumerate(targets, start=1)) + '</Relationships>')

    # the project's settings: the template, the process and the filament with the changes
    skip = ("name", "from", "inherits", "instantiation", "type", "setting_id")
    p = json.loads(TEMPLATE.read_text())
    proc = system_preset("process", process_name)
    fil = system_preset("filament", filament_name)
    for key, val in list(p.items()):
        if isinstance(val, list) and len(val) == 1 and (key in fil or key.startswith("filament_")):
            p[key] = val * nfil
    p.update({key: val for key, val in proc.items() if key not in skip})
    p.update({key: val for key, val in PROCESS_CHANGES.items()})
    for key, val in fil.items():
        if key not in skip and key in p:
            p[key] = val * nfil if isinstance(val, list) and len(val) == 1 else val
    p.update({
        "print_settings_id": process_name,
        "filament_settings_id": [filament_name] * nfil,
        "filament_colour": colours[:nfil],
        "filament_self_index": [str(i + 1) for i in range(nfil)],
        "filament_map": ["1"] * nfil,
        "filament_nozzle_map": ["1"] * nfil,
        "filament_volume_map": ["0"] * nfil,
        "filament_map_mode": "Auto For Flush",
        "curr_bed_type": "Textured PEI Plate",
        "different_settings_to_system": [";".join(sorted(k for k, v in PROCESS_CHANGES.items() if proc.get(k) != v))]
                                        + [""] * (nfil + 1),
        "inherits_group": [""] * (nfil + 2),
    })
    if nfil == 2:
        p["flush_volumes_matrix"] = ["0", "540", "270", "0"]
        p["flush_volumes_vector"] = ["140"] * 4

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        def put(arc, data):
            z.writestr(zipfile.ZipInfo(arc, date_time=(2026, 1, 1, 0, 0, 0)), data, zipfile.ZIP_DEFLATED)
        put("[Content_Types].xml", ct)
        put("_rels/.rels", rel(["3D/3dmodel.model"]))
        put("3D/3dmodel.model", main)
        put("3D/_rels/3dmodel.model.rels", rel(list(files)))
        for path, xml in files.items():
            put(path, xml)
        put("Metadata/model_settings.config", cfg)
        put("Metadata/project_settings.config", json.dumps(p, indent=1))
        if ears:
            put("Metadata/brim_ear_points.txt", "brim_points_format_version=0\n" + "\n".join(ears) + "\n")
    return buf.getvalue()


def slice_plate(path: Path) -> dict:
    """Bambu Studio's CLI on the project: print time (s), grams, and whether anything lies outside the bed."""
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run([str(BAMBU), "--debug", "1", "--datadir", f"{tmp}/data", "--slice", "0",
                        "--export-3mf", "out.gcode.3mf", "--outputdir", tmp, str(path)], capture_output=True, text=True)
        g = Path(tmp) / "out.gcode.3mf"
        if not g.exists():
            raise RuntimeError(f"{path.name}: Bambu Studio did not slice it")
        info = zipfile.ZipFile(g).read("Metadata/slice_info.config").decode()
    def get(k):
        return re.search(rf'key="{k}" value="([^"]*)"', info).group(1)
    return {"time_s": int(get("prediction")), "grams": round(float(get("weight")), 1), "outside": get("outside") == "true"}


def table() -> str:
    """The plates as docs/print-plates.md lists them, from plates.json's last slice."""
    summary = json.loads((OUT / "plates.json").read_text())
    def hm(s):
        return f"{s // 3600} h {s % 3600 // 60:02d}"
    rows = ["| Plate | Parts | Filament | Copies | Time | g |", "|---|---|---|---|---|---|"]
    total_s = total_g = 0
    for n, (preset, colours, copies, objects) in PLATES.items():
        counts = {}
        for o in objects:
            for pname, _, _ in o["parts"]:
                if not pname.endswith(("_inlay", "_labels")):
                    counts[pname] = counts.get(pname, 0) + 1
        parts = ", ".join(f"`{p}`" + (f" ×{c}" if c > 1 else "") for p, c in counts.items())
        fil = ("PETG" if preset == "petg" else "PLA") + " " + " + ".join({BLACK: "black", WHITE: "white", CLEAR: "clear", GREY: "grey"}[c] for c in colours)
        s = summary.get(n, {})
        rows.append(f"| `{n}` | {parts} | {fil} | {copies or ('test' if '_test' in n else 'spare')} | {hm(s['time_s']) if s else ''} | {s.get('grams', '')} |")
        if s:
            total_s += s["time_s"] * copies
            total_g += s["grams"] * copies
    rows.append(f"| **All** | | | | **{hm(total_s)}** | **{total_g:.0f}** |")
    return "\n".join(rows)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("names", nargs="*", help="plates (default: all)")
    ap.add_argument("--slice", action="store_true", help="slice them too; time and grams in mechanical/plates/plates.json")
    ap.add_argument("--table", action="store_true", help="print the plates' table for docs/print-plates.md, and stop")
    a = ap.parse_args()
    if a.table:
        print(table())
        return 0
    names = a.names or list(PLATES)
    unknown = [n for n in names if n not in PLATES]
    if unknown:
        ap.error(f"unknown plate(s): {', '.join(unknown)}")
    OUT.mkdir(exist_ok=True)
    summary_path = OUT / "plates.json"
    summary = json.loads(summary_path.read_text()) if summary_path.exists() else {}
    for n in names:
        path = OUT / f"{n}.3mf"
        path.write_bytes(project(n))
        line = f"{n:<22} {PLATES[n][0]:<8} x{PLATES[n][2]}"
        if a.slice:
            r = slice_plate(path)
            summary[n] = {"copies": PLATES[n][2], **r}
            line += f"  {r['time_s'] // 3600} h {r['time_s'] % 3600 // 60:02d}  {r['grams']} g" + ("  OUTSIDE THE BED" if r["outside"] else "")
        print(line)
    if a.slice:
        summary = {n: summary[n] for n in PLATES if n in summary}
        summary_path.write_text(json.dumps(summary, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
