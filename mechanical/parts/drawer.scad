// Bay drawer (one per bay) — drawer coordinates: origin at the front-left
// corner of the drawer body, z = 0 on the tray's ledges.
//
//   -D 'PART="drawer"'  the drawer (default), without its front
//   -D 'PART="front"'   its front, face down as printed (PART="front_in_place": in drawer coordinates)
//   -D 'PART="sled"'    a sled bay's plate: the drawer cut 1 mm in front of its port wall, no chain foot,
//                       no magnet; two flange segments at its rear (lock screws in a fixed bay)
//   -D 'PART="block"'   a sled bay's port block: the drawer's rear bay on its own, locked into the tray by
//                       two PT 2.3 × 8 through the guide lips
//
// - Front panel with a finger pull, the display's window (a label recess optional), its frame behind:
//   its own part, printed face down (the window's a plain hole, the frame stands straight up), pulled onto the
//   side walls, a PT 2.3 × 8 either side from inside the drawer into its back.
// - Board-plate pocket: plates drop in (two 180°-symmetric locating pins).
// - Rear bay behind the port wall, one for both DATA boards (a bay converts by changing the board, not the
//   drawer): six identical upright slots in the wall on one grid, the DATA ×6's ports, the v2's in slots 2–5,
//   a straight plug in each (an angled one only if its cable leaves upwards).  No numbers: on either board
//   port 1 is the leftmost seen from the DUT's side (docs/mechanical.md).  Either
//   board stands in the same cradle (parts/x4_cradle.scad) on three floor bosses (where v1's holes were), the
//   optional AUX pigtail through a free slot.  The board's PH 8 lead comes up through the cable window at the
//   rear right, from the drag chain's moving end, and over the cradle to the board's rear face.  The chain foot slides
//   into the rear-open groove under the bottom and is locked by one PT 2.3 × 8 screw from inside the rear bay.
// - Rear flange segments run under the guide lips (anti-tip); a notch under the left wall takes the bump of
//   the tray's printed detent tab (or, drawer.detent: magnet, a magnet under the rear bay over the left ledge).
// - It rides on the tray's two side ledges (parts/tray.scad), so its floor only carries the
//   board plate: nine windows.
// - Pin holes over the node's RESET and BOOT (through every plate too): press them with the drawer in.
// Print: bottom down, PETG, 3 walls, no supports.
include <../lib/carrier.scad>

PART = "drawer";
FRONT_DISPLAY = true;                      // false: the front without the display's window and frame, its pull (and label)
                                           // centred (tools/build.py: drawer_front_plain.stl), for a node with no
                                           // connector for it (node 1.0)
FRONT_WIN = HAS_DISPLAY && FRONT_DISPLAY;
FRONT_LABEL = false;                       // a recess on its face for the bay label (parts/label.scad) or 12 mm tape
                                           // (-D FRONT_LABEL=true)
FRONT_SEAT = DRAWER_DETENT == "catch" || DRAWER_DETENT == "notch" ? DRAWER_DETENT : "none";
                                           // the seat's teeth under the front (lib/carrier.scad › SEAT_*): "catch" or
                                           // "notch" (tools/build.py: the test fronts drawer_front_plain_catch, _notch)

// drawer.detent: magnet: the magnet sits right inside the left wall, its boss within the drawer's footprint (a boss
// sticking out of the wall would hit the tray's guide lip on the last 10 mm before closing)
DETENT = [DRAWER_MAGNET[0] / 2 + 1, DRAWER_D - 14];
DETENT_BOSS = DRAWER_MAGNET[0] + 2;
RIB = 6;                                       // floor ribs

FRONT_OVERHANG = DRAWER_X0 - 1;            // front panel overhangs the guides
FOOT_GROOVE = [6.4, DRAWER_D - FOOT_HOLE[1] + 1, 2.3];
LABEL_Z = DRAWER_FRONT_H * 0.42;           // the label recess's centre height
// with a display, the pull and the label share the front's left part, the window and its frame the right one
FRONT_LEFT_X = FRONT_WIN ? (DISPLAY_WIN[0] - DISPLAY_FRAME[0] - FRONT_OVERHANG) / 2 : DRAWER_W / 2;
// the front's joint: a PT 2.3 × 8 either side, from inside the drawer along the drawer through a post hanging off
// the side wall (its underside at 45° from the plate's top) into a boss on the front's back, 0.3 short of the post:
// the screw pulls the front onto the walls' and the floor's front ends.  On the right the display frame's leg runs
// into the boss.  [screw x, boss x0, boss x1]
// The posts' place and size (JOINT_Y, JOINT_T, JOINT_W): lib/carrier.scad, where the plate's bevels follow them.
JOINT_Z = 13.5;                            // the screws' height
JOINTS = [[DRAWER_WALL + 2.75, DRAWER_WALL + 0.3, DRAWER_WALL + JOINT_W],
          [DRAWER_W - DRAWER_WALL - 2.9, DRAWER_W - DRAWER_WALL - JOINT_W, DRAWER_W - DRAWER_WALL - 0.3]];
// the front panel: R3 on its two front vertical corners (its back joins the drawer), a 0.5 × 45° chamfer round its
// front and side bed edges, a 0.8 round on its top edges (lib/common.scad › the visual language)
module front_panel() {
    w = DRAWER_W + 2 * FRONT_OVERHANG;
    x0 = -FRONT_OVERHANG;
    r = VL_R[0];
    module outline(inset = 0) intersection() {
        hull() {
            for (x = [x0 + r, x0 + w - r]) translate([x, r]) circle(r = r - inset, $fn = 48);
            translate([x0 + inset, r]) square([w - 2 * inset, DRAWER_FRONT_T - r]);
        }
        translate([x0 - 1, -1]) square([w + 2, DRAWER_FRONT_T + 1]);
    }
    difference() {
        hull() {
            linear_extrude(EPS) outline(VL_CHAMFER);
            translate([0, 0, VL_CHAMFER]) linear_extrude(DRAWER_FRONT_H - VL_CHAMFER) outline();
        }
        translate([x0, 0, DRAWER_FRONT_H]) mirror([0, 0, 1]) edge_round(w);
        translate([x0, DRAWER_FRONT_T, DRAWER_FRONT_H]) mirror([0, 1, 0]) mirror([0, 0, 1]) edge_round(w);
        // finger pull: scoop at the top centre (of the left part, with a display)
        translate([FRONT_LEFT_X, -EPS, DRAWER_FRONT_H]) rotate([-90, 0, 0])
            scale([1, 0.32, 1]) cylinder(r = 28, h = DRAWER_FRONT_T + 2 * EPS, $fn = 96);
        // label recess (FRONT_LABEL; the bay label, or 12 mm tape): its ceiling at 45°, opening towards the face, so
        // nothing overhangs as printed (the label fits the 12.4 at its back; docs/printed-parts-fdm-review.md, item 7)
        if (FRONT_LABEL) translate([FRONT_LEFT_X, -EPS, LABEL_Z]) rotate([90, 0, 0]) mirror([0, 0, 1]) hull() {
            linear_extrude(EPS) translate([0, 0.45]) offset(r = 0.6) square([LABEL_RECESS_W, 12.4 - 1.2 + 0.9], center = true);
            translate([0, 0, 0.9 - EPS]) linear_extrude(EPS) offset(r = 0.6) square([LABEL_RECESS_W, 12.4 - 1.2], center = true);
        }
        if (FRONT_WIN) display_window();
    }
}

// the display goes in from the front through a plain window, DISPLAY_CLEAR round its glass
module display_window() let (w = DISPLAY_WIN)
    translate([w[0], -EPS, w[1]]) cube([w[2] - w[0], DRAWER_FRONT_T + 2 * EPS, w[3] - w[1]]);

// its frame on the front's back: a leg either side of the window and two bars across behind it at its holes'
// heights.  Its stand-offs seat on the bars, an M2 from behind into each.  Printed face down, the legs stand
// straight up and the bars bridge between them; the bottom bar steps back over its SH header and plug
module display_frame() {
    w = DISPLAY_WIN;
    leg = DISPLAY_FRAME[0];
    bar = DISPLAY_FRAME[1];
    h = display_holes();
    z = [h[0][1] - 2.5, h[1][1] + 2.5];
    y1 = DISPLAY_SEAT_Y + bar;
    difference() {
        union() {
            // the right leg fills the room to the right wall: the front's right screw goes into it
            for (x = [[w[0] - leg, w[0]], [w[2], JOINTS[1][2]]]) translate([x[0], DRAWER_FRONT_T - EPS, z[0]])
                cube([x[1] - x[0], y1 - DRAWER_FRONT_T + EPS, z[1] - z[0]]);
            for (zc = [h[0][1], h[1][1]]) translate([w[0] - EPS, DISPLAY_SEAT_Y, zc - 2.5]) cube([w[2] - w[0] + 2 * EPS, bar, 5]);
        }
        // the screw holes from 0.2 behind the seat: the bars' first layer bridges whole, the screw pierces it
        for (p = h) translate([p[0], DISPLAY_SEAT_Y + 0.2, p[1]]) rotate([-90, 0, 0])
            cylinder(d = DISPLAY_FIT[3] + 0.4, h = bar, $fn = 24);
        sh = display_sh_x();
        translate([sh[0] - 2, DISPLAY_SEAT_Y - EPS, z[0] - EPS]) cube([sh[1] - sh[0] + 4, 1 + EPS, 5 + 2 * EPS]);
    }
}

// the seat's teeth (FRONT_SEAT), their profile in the drawer's y-z plane: the face, its tip SEAT_DEPTH under the
// fascia's top, the ramp up behind it, upright to the floor's plane.  The catch's face runs at SEAT_FACE through the
// fascia's rear top edge (SEAT_GAP 0).  The notch's runs from the panel's bottom chamfer (VL_CHAMFER, so the tooth
// grows out of the panel from the bed up) to the fascia's top, SEAT_GAP behind its rear edge (≈ 50° as printed),
// then upright for SEAT_BAND, then back at 45° to the tip
function seat_profile(kind) = let (
        k = kind == "catch" ? 0 : 1, f = DRAWER_Y0 + CARRIER_FASCIA + SEAT_GAP[k], top = -SEAT_DROP,
        tip = top - SEAT_DEPTH[k], run = 1 / tan(SEAT_FACE[k]), band = k == 0 ? top : top - SEAT_BAND,
        y0 = k == 0 ? f + top * run : DRAWER_Y0 + VL_CHAMFER,
        t0 = f + (band - tip) * run, t1 = t0 + SEAT_TIP, r1 = t1 + (-2 - tip) / tan(SEAT_RAMP))
    concat([[y0, 0], [f, top]], k == 1 ? [[f, band]] : [], [[t0, tip], [t1, tip], [r1, -2], [r1, 0]]);
module seat_teeth(kind) for (t = SEAT_TEETH)
    translate([t[0], 0, 0]) rotate([90, 0, 90]) linear_extrude(t[1] - t[0]) polygon(seat_profile(kind));

// the front on its own (PART "front"): the panel, the display's frame and the joint's bosses, clear of the display's
// way in through the window
module front() difference() {
    union() {
        front_panel();
        if (FRONT_SEAT != "none") seat_teeth(FRONT_SEAT);
        if (FRONT_WIN) display_frame();
        for (j = JOINTS) translate([j[1], DRAWER_FRONT_T - EPS, JOINT_Z - 3.5]) cube([j[2] - j[1], JOINT_Y - 0.3 - DRAWER_FRONT_T + EPS, 7]);
    }
    for (j = JOINTS) translate([j[0], JOINT_Y - 0.3 + EPS, JOINT_Z]) rotate([90, 0, 0]) cylinder(d = PT_PILOT, h = 5.3, $fn = 16);
    // 0.3 clear of the posts (the display frame's right leg runs to them)
    for (x = [[-EPS, DRAWER_WALL + JOINT_W], [DRAWER_W - DRAWER_WALL - JOINT_W, DRAWER_W + EPS]])
        translate([x[0], JOINT_Y - 0.3, DRAWER_BOTTOM + PLATE_T]) cube([x[1] - x[0], 0.3 + EPS, DRAWER_WALL_H - DRAWER_BOTTOM - PLATE_T + EPS]);
    if (FRONT_WIN) let (w = DISPLAY_WIN) translate([w[0], -EPS, w[1]]) cube([w[2] - w[0], DISPLAY_SEAT_Y + EPS, w[3] - w[1]]);
}

// the joint's posts (drawer side) and their screws' clearance
module joint_posts() for (i = [0, 1]) let (o = i == 0 ? 0 : DRAWER_W, s = i == 0 ? 1 : -1, z0 = DRAWER_BOTTOM + PLATE_T,
                                          w = DRAWER_WALL + JOINT_W)
    translate([0, JOINT_Y, 0]) rotate([90, 0, 0]) mirror([0, 0, 1]) linear_extrude(JOINT_T)
        polygon([[o, z0], [o + s * DRAWER_WALL, z0], [o + s * w, z0 + JOINT_W], [o + s * w, DRAWER_WALL_H], [o, DRAWER_WALL_H]]);
module joint_holes() for (j = JOINTS)
    translate([j[0], JOINT_Y - EPS, JOINT_Z]) rotate([-90, 0, 0]) cylinder(d = PT_CLEAR, h = JOINT_T + 2 * EPS, $fn = 24);

// the DATA ports along the port wall: the grid's six (lib/carrier.scad › DATA_PORTS), the v2's four on it, six
// identical standing slots (the user, 2026-11-01: never mixed orientations)
PORT_XS = DATA_PORTS;
assert(len([for (r = DATA_PORT_ROT) if (r != 90) 1]) == 0 && len(DATA_PORT_ROT) == len(PORT_XS),
       "a DATA ×6 receptacle not standing: the wall's slots are all alike");
// the v2's four on the grid too (pcb.data_port_x4_v2: its positions 2–5)
assert(len([for (u = DATA_V2_USB) if (min([for (x = PORT_XS) abs(x - DATA_V2_X0 - u)]) > 0.01) 1]) == 0,
       "a DATA ×4 v2 port off the grid");
assert(len([for (i = [1 : len(PORT_XS) - 1]) if (PORT_XS[i] - PORT_XS[i - 1] < USBC_PLUG_CUT[1] + 1.6) 1]) == 0,
       "a rib between two slots is under 1.6 mm");
// the DATA ×4's bosses: v1's first three holes, which the v2's cradle shares (v1 is not ordered: its front-edge
// ledges are gone, docs/printed-parts-review.md); a fourth hole, if v1 has one, stays unused
X4_HOLES = [for (i = [0 : 2]) let (h = DATA_X4_HOLES[i]) [DATA_X4_X0 + h[0], DATA_PCB_Y0 + DATA_X4_SIZE[1] - h[1]]];
X4_BOSS_D = INSERT_M3[0] + 4;                     // the DATA ×4 bosses take M3 inserts (the cradle's M3 × 8): 2 mm of wall
function pin_spots() = [for (k = [NODE_RESET, NODE_BOOT]) node_xy(k) - [DRAWER_X0, 0]];   // the node's buttons, drawer xy

module port_wall() {
    y = DRAWER_PORT_WALL_Y;
    t = DRAWER_WALL;
    w = USBC_PLUG_CUT[1];
    r = USBC_PLUG_R;                                // the slot's bottom corners, as the plug cut's (lib/carrier.scad)
    difference() {
        translate([0, y - t, 0]) cube([DRAWER_W, t, DRAWER_WALL_H]);
        // the DATA ports: the USB-C plug cut stood on end, from its bottom up through the wall's top
        for (x = PORT_XS) translate([x, y - t - EPS, PORT_Z - USBC_PLUG_CUT[0] / 2]) hull() {
            for (s = [-1, 1]) translate([s * (w / 2 - r), 0, r]) rotate([-90, 0, 0]) cylinder(r = r, h = t + 2 * EPS);
            translate([-w / 2, 0, r]) cube([w, t + 2 * EPS, DRAWER_WALL_H]);
        }
        // the display's lead into the rear bay: a notch at the wall's foot over the plate's right gap
        if (HAS_DISPLAY) translate([DRAWER_W - DRAWER_WALL - DRAWER_PLATE_GAP[1] - 0.5, y - t - EPS, DRAWER_BOTTOM - EPS])
            cube([DRAWER_PLATE_GAP[1] + 0.5 + EPS, t + 2 * EPS, 5.5 + EPS]);
    }
}

// rear = the rear bay (port wall, DATA board, window); foot = the chain foot's groove and boss, the magnet
module drawer(rear = true, foot = true) {
    difference() {
        union() {
            translate([0, DRAWER_FRONT_T, 0]) rbox([DRAWER_W, DRAWER_D - DRAWER_FRONT_T, DRAWER_BOTTOM], r = 2);
            joint_posts();
            // side and rear walls
            for (x = [0, DRAWER_W - DRAWER_WALL]) translate([x, DRAWER_FRONT_T, 0]) cube([DRAWER_WALL, DRAWER_D - DRAWER_FRONT_T, DRAWER_WALL_H]);
            translate([0, DRAWER_D - DRAWER_WALL, 0]) cube([DRAWER_W, DRAWER_WALL, DRAWER_WALL_H]);
            if (rear) port_wall();
            // flange segments captured by the guides
            for (x = [-DRAWER_FLANGE[0], DRAWER_W]) translate([x, FLANGE_Y[0], 0]) cube([DRAWER_FLANGE[0] + EPS, FLANGE_Y[1] - FLANGE_Y[0], DRAWER_FLANGE[1]]);
            // plate locating pins
            for (p = plate_pins()) translate([PLATE_X0 + p[0], PLATE_Y0 + p[1], DRAWER_BOTTOM]) cylinder(d = 3.8, h = 2.2);
            // boss for the foot lock screw, and for the detent magnet (drawer.detent: magnet)
            if (foot) {
                translate([FOOT_HOLE[0], FOOT_HOLE[1], 0]) cylinder(d = 9, h = DRAWER_BOTTOM + 4);
                if (DRAWER_DETENT == "magnet") translate([DETENT[0], DETENT[1], 0]) cylinder(d = DETENT_BOSS, h = DRAWER_MAGNET[1] + 1.2);
            }
            if (rear) {
                // the cradle's bosses
                for (h = X4_HOLES) translate([h[0], h[1], 0]) cylinder(d = X4_BOSS_D, h = DATA_PCB_Z);
            }
        }
        // rear-open groove for the chain foot, and its lock screw
        if (foot) {
            translate([FOOT_HOLE[0] - FOOT_GROOVE[0] / 2, FOOT_HOLE[1] - 5, -EPS]) cube([FOOT_GROOVE[0], FOOT_GROOVE[1] + 5, FOOT_GROOVE[2]]);
            translate([FOOT_HOLE[0], FOOT_HOLE[1], -EPS]) {
                cylinder(d = 2.8, h = DRAWER_BOTTOM + 5);
                translate([0, 0, DRAWER_BOTTOM + 4 - 2]) cylinder(d = 5.4, h = 2 + EPS);
            }
            // detent magnet from below
            if (DRAWER_DETENT == "magnet") translate([DETENT[0], DETENT[1], 0]) mirror([0, 0, 1]) magnet_pocket(DRAWER_MAGNET[0], DRAWER_MAGNET[1]);
        }
        detent_notch();
        joint_holes();
        // the optional covers' pockets (parts/covers.scad): in the rear wall's inner face, a tab's bump in each
        if (rear) for (x = COVER_TABS)
            translate([x + 3 - 0.5, DRAWER_D - DRAWER_WALL - EPS, 6 + 0.7]) cube([6, COVER_BUMP + 0.2 + EPS, 2 * COVER_BUMP + 1 + 0.6]);
        if (rear) {
            // the cradle's bosses: an M3 insert in each, its hole running on through the floor (an M3 × 8 from
            // the cradle goes 0.7 mm past the insert)
            for (h = X4_HOLES) translate([h[0], h[1], DATA_PCB_Z]) insert_hole(INSERT_M3, runout = DATA_PCB_Z - INSERT_M3[1] + 1);
            // cable window in the rear-bay floor, from 1.5 mm right of the third boss, up to 1 mm off the rear
            // wall and 1 mm short of the foot's boss: the board's lead comes up there, behind its cradle
            wx = X4_HOLES[2][0] + X4_BOSS_D / 2 + 1.5;
            we = FOOT_HOLE[0] - 5.5;
            wr = DRAWER_D - DRAWER_WALL - 1;
            translate([0, 0, -EPS]) linear_extrude(DRAWER_BOTTOM + 2 * EPS) offset(r = 2) offset(delta = -2)
                translate([wx, DATA_WIN_Y]) square([we - wx, wr - DATA_WIN_Y]);
        }
        // pin holes over the node's RESET and BOOT
        for (p = pin_spots()) translate([p[0], p[1], -EPS]) cylinder(d = 3.2, h = DRAWER_BOTTOM + 2 * EPS);
        // open floor: 3 × 3 windows between 6 mm ribs, solid side strips (they ride on the
        // tray ledges) and solid rings around the plate pins
        x0 = 8;
        y0 = DRAWER_FRONT_T + 6;
        cw = (DRAWER_W - 2 * x0 - 2 * RIB) / 3;
        ch = (DRAWER_PORT_WALL_Y - 6 - y0 - 2 * RIB) / 3;
        translate([0, 0, -EPS]) linear_extrude(DRAWER_BOTTOM + 2 * EPS) offset(r = 4) offset(delta = -4) difference() {
            for (i = [0 : 2], j = [0 : 2]) translate([x0 + i * (cw + RIB), y0 + j * (ch + RIB)]) square([cw, ch]);
            for (p = plate_pins()) translate([PLATE_X0 + p[0], PLATE_Y0 + p[1]]) circle(r = 7);
        }
    }
}

// a sled: the drawer's front, flange segments under the guide lips at its rear.  Its floor ends open: the board
// plate runs to the port wall (y PLATE_D), over the sled's rear edge, so no rail can cross it there
// the printed detent's notch under the left wall (and a sled's flange): the tray's bump drops into it as the
// drawer closes; a sled gets the same detent
module detent_notch() if (DRAWER_DETENT == "printed")
    translate([DETENT_TAB_X - DRAWER_X0 - 0.2, DETENT_TAB_Y - DETENT_BUMP[1] / 2 - 0.2, -EPS])
        cube([DETENT_TAB[0] + 0.4, DETENT_BUMP[1] + 0.4, DETENT_BUMP[0] + 0.2]);

module sled() difference() {
    union() {
        intersection() {
            drawer(rear = false, foot = false);
            translate([-50, -50, -10]) cube([DRAWER_W + 100, SPLIT + 50, 100]);
        }
        for (x = [-DRAWER_FLANGE[0], DRAWER_W]) translate([x, SLED_FLANGE_Y[0], 0])
            cube([DRAWER_FLANGE[0] + EPS, SLED_FLANGE_Y[1] - SLED_FLANGE_Y[0], DRAWER_FLANGE[1]]);
    }
    lock_holes(SLED_LOCK_Y);
    detent_notch();
}

// the port block: the drawer's rear bay on its own, its flanges drilled for the two lock screws
module block() difference() {
    intersection() {
        drawer(rear = true, foot = false);
        translate([-50, SPLIT, -10]) cube([DRAWER_W + 100, 100, 100]);
    }
    lock_holes(BLOCK_LOCK_Y);
}

// under the tray's lip screws (STOP_PIN_X, mirrored on the right): open at the flange's outer edge
module lock_holes(y) for (x = [STOP_PIN_X - DRAWER_X0, DRAWER_W - (STOP_PIN_X - DRAWER_X0)])
    translate([x, y, -EPS]) cylinder(d = LIP_SCREW[3], h = DRAWER_FLANGE[1] + 2 * EPS);

if (PART == "front") rotate([90, 0, 0]) front();
else if (PART == "front_in_place") front();
else if (PART == "sled") sled();
else if (PART == "block") block();
else drawer();
