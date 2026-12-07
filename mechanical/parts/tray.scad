// Tray — one per bay in the panel frame: carrier base + deck + both drawer guides in one part.
//
//   openscad -D 'PART="tray"'        -o tray.stl        parts/tray.scad
//   openscad -D 'PART="cap_plate"'   -o cap_plate.stl   parts/tray.scad   (top row's ceiling)
//   openscad -D 'PART="floor_plate"' -o floor_plate.stl parts/tray.scad   (ties the base ladders)
//   each with -D 'LATCH="right"' for the right half of the rack (tray_right.stl, cap_plate_right.stl, ...)
//
// Same plenum as the carrier base (bay node standoffs, drag chain anchor and rails, fascia
// with the PC port / LED / SERVICE switch, camera inserts underneath), without the deck: the
// drawer now rides on two ledges along the side walls, under the same C-channel lips as the
// old guides.  The plenum is open under the drawer, so the node is in reach once the drawer
// is pulled out.  Each side wall carries a runner that slides into the ladder groove from
// the front; near the middle, a flex arm in one wall (LATCH) clicks a barb into the groove's window.
// To remove a tray: push the barb in through the window, from the rack's side or from the empty bay next
// to it, and slide the tray forwards.
// Print: bottom down, PETG, 3 walls, 15 % infill, no supports (each ledge sits on its side wall,
// its inner edge on 45° gussets with short bridges between them; over the row cable's window it bridges
// from the fascia to the wall behind, on the left from a rib behind the node's access hole (access_rib),
// and over the latch arm's window, in two halves either side of a rib
// standing on the floor (latch_rib); round the RESET notch and the rear access hole, on a 45° wedge
// (reset_fill); the lips' undersides rise at 45°
// from the guide walls; the latch arm stands on the bed; the magnet pad on a 45° gusset, or a printed detent tab on a skin
// under its slits, cut after).
include <../lib/panels.scad>
// fascia_cutouts(): lib/carrier.scad

PART = "tray";
FASCIA_LABEL = false;                    // a recess for a bay label on the fascia (tools/build.py: tray_label.stl)
// The one wall whose arm clicks into the ladder, the other plain.  Its barb is pushed in through the ladder's
// window from the far side, which a neighbour's runner covers: "left" in the rack's left half, "right" in its
// right half (rackcfg.Rack.latch_side), so it faces the rack's side or bays that come out first.  The same
// for the floor and cap plates.  A drawer pulled out stands its DATA board in front of the arm: no way to it
// from inside the bay (2026-12-06)
LATCH = "left";
assert(LATCH == "left" || LATCH == "right", "LATCH: left or right");
function latch_y(side) = LATCH == side ? LATCH_Y[side == "left" ? 0 : 1] : undef;   // its barb's catch face, or undef

LEDGE_X = DRAWER_X0 + 4;                 // ledge reaches 4 mm under the drawer's bottom edge
LEDGE_T = 2.5;
LEDGE_Z = CARRIER_PLENUM;                // ledge top = the old deck surface (drawer bottom)
LIP_X = DRAWER_X0 - 1;                   // the lip's tip
// the lip's underside rises at 45° from the guide wall's face and passes 0.4 over the flange's outer edge
// (GUIDE_LIP_Z, as the old flat lip: the anti-tip contact), so it prints without support; 2 mm at the tip
LIP_UNDER = LEDGE_Z + GUIDE_LIP_Z - 0.5;       // at the wall's face
GUIDE_TOP = LIP_UNDER + (LIP_X - GUIDE_WALL_T) + GUIDE_LIP_T;
DETENT_LEDGE = [DRAWER_X0 + DRAWER_MAGNET[0] / 2 + 1, DRAWER_Y0 + DRAWER_D - 14];   // magnet in the left ledge, under the drawer's
DETENT_PAD = [DETENT_LEDGE[0] + DRAWER_MAGNET[0] / 2 + 1, DRAWER_MAGNET[0] + 2];   // the ledge widened around it: x end, length (y)
FLOOR_D = PR - 2 - (PF + 1);             // as in ladder.scad
HOLE_R = 7;                              // bottom relief: hexagons on a 16 mm grid
HOLE_PITCH = 16;
GUSSET_T = 2;                            // ribs under the ledges
GUSSET_STEP = 24;
CHAIN_X = [CHAIN_FIXED_RUN_X - CHAIN_H / 2 - 3, CHAIN_MOVING_X + CHAIN_H / 2 + 3];   // chain sweep (x)
// the row cable's tie anchors (x, y of their centre): it runs at y ≤ 9 from x 112 to the right wall, the
// chain foot reaching y 12 at x 133-145 with the drawer out; a cable tie round it through each one's tunnel,
// its strap passing between the anchor's front face and the fascia (TIE_STRAP)
TIE = [4.6, 5.5, 5];                      // an anchor: x, y, height above the floor; its tunnel along y, 3 × 2.2 (a 2.5 mm tie)
TIE_STRAP = 2;
JUMPER_TIES = [for (x = [118, CARRIER_W - 8]) [x, CARRIER_FASCIA + TIE_STRAP + TIE[1] / 2]];   // y 7.25

module tie_anchor() translate([-TIE[0] / 2, -TIE[1] / 2, CARRIER_BOTTOM - EPS]) difference() {
    cube([TIE[0], TIE[1], TIE[2] + EPS]);
    translate([0.8, -1, 1.2]) cube([TIE[0] - 1.6, TIE[1] + 2, 2.2]);
}
// the node's left M3 screws sit under the left ledge and lip: a hole through both over each passes the
// screw (pan head Ø5.6) and a Ø5 screwdriver shaft, tray at the bench and drawer out.  Countersunk under the
// lip and on the ledge, so the drawer's rear flange can't catch an edge; at the ledge's front end it opens
// forwards and inwards (no thin finger left)
NODE_ACCESS_D = 6.4;
NODE_ACCESS = [for (h = NODE_HOLES) if (node_xy(h)[0] < LEDGE_X + NODE_ACCESS_D / 2) node_xy(h)];
// low rails keeping the two runs straight, [x, y0, y1]: the fixed one starts behind the anchor
CHAIN_RAILS = [[CHAIN_FIXED_RUN_X - CHAIN_H / 2 - 1.6, ANCHOR_Y0 + ANCHOR[1] + 1, CARRIER_D - 30],
               [CHAIN_MOVING_X + CHAIN_H / 2 + 0.4, CHAIN_FIXED[1], CARRIER_D - 30]];

// ------------------------------------------------------------------ shell (shared with the plates)
// Left side wall with its runner and barb (x <= WALL); `ly` = barb catch face (undef: a plain wall, no barb).
// latch_cuts() frees the arm.
module side_wall(d, h, ly, runner_end) {
    rh = RUNNER_Z[1] - RUNNER_Z[0];
    cube([WALL, d, h]);
    translate([-RUNNER_OUT, RUNNER_Y0, RUNNER_Z[0]]) cube([RUNNER_OUT + EPS, runner_end - RUNNER_Y0, rh]);
    // its underside at 45° from the tip down to the wall: nothing overhangs as printed (the ladders'
    // grooves take the same chamfer, lib/panels.scad › GROOVE_LIP)
    translate([0, runner_end, 0]) rotate([90, 0, 0]) linear_extrude(runner_end - RUNNER_Y0)
        polygon([[-RUNNER_OUT, RUNNER_Z[0] + EPS], [EPS, RUNNER_Z[0] + EPS], [EPS, RUNNER_Z[0] - RUNNER_OUT]]);
    if (!is_undef(ly)) translate([-RUNNER_OUT, ly, RUNNER_Z[0]]) hull() {      // barb: square catch face, ramp behind,
        translate([-EPS, 0, 0]) cube([EPS, 4, rh]);                           // its tip's underside chamfered
        translate([-BARB + BARB_CHAMFER, 0, 0]) cube([BARB - BARB_CHAMFER, 1.5, rh]);
        translate([-BARB, 0, BARB_CHAMFER]) cube([BARB, 1.5, rh - BARB_CHAMFER]);
    }
}

module both_sides(d, h, runner_end) {
    side_wall(d, h, latch_y("left"), runner_end);
    translate([CARRIER_W, 0, 0]) mirror([1, 0, 0]) side_wall(d, h, latch_y("right"), runner_end);
}

// The flex arm: the wall (and its runner) from the bed up to the runner's top, LATCH_ARM long, free at its
// front end (the barb).  Cut free by a slot in front of it, a slit in the floor along its inner face, and a
// window over it up to `top`.  The window's ends rise at 45° (the wall over the arm's two ends grows from the
// wall beside it) and over the root it starts LATCH_SLOT above the arm: nothing floats as printed, and the
// one bridge left is the ledge over the window's top, halved by a rib (latch_rib).  Left side; `ly` = barb catch face.
module latch_cut(ly, top) {
    s = LATCH_SLOT;
    zr = RUNNER_Z[1];
    root = ly + LATCH_ARM;
    x0 = -RUNNER_OUT - BARB - 1;
    x1 = WALL + LATCH_FLOOR;
    translate([x0, ly - s, -1]) cube([x1 - x0, s, zr + 1 + EPS]);                   // in front of the arm
    hull() {                                                                         // floor slit, round at the root
        translate([WALL, ly - s, -1]) cube([LATCH_FLOOR, EPS, zr + 1]);
        translate([WALL + LATCH_FLOOR / 2, root - LATCH_FLOOR / 2, -1]) cylinder(d = LATCH_FLOOR, h = zr + 1, $fn = 24);
    }
    translate([x0, 0, 0]) rotate([90, 0, 90]) linear_extrude(x1 - x0) {             // window: y, z
        polygon([[ly - s, zr], [root - s / 2, zr], [root - s / 2, zr + s], [root - s / 2 - (top - zr - s), top],
                 [ly - s + (top - zr), top]]);
        translate([root - s / 2, zr + s / 2]) circle(d = s, $fn = 24);
    }
}

module latch_cuts(top) {
    if (LATCH == "left") latch_cut(LATCH_Y[0], top);
    else translate([CARRIER_W, 0, 0]) mirror([1, 0, 0]) latch_cut(LATCH_Y[1], top);
}

// hexagon relief, kept clear of `keep` (list of [x, y, r]) and of a margin along the edges
module relief_2d(d, keep, margin = 9, r = HOLE_R, pitch = HOLE_PITCH, skip_x = [0, 0]) {
    for (j = [0 : floor(d / (pitch * 0.866))], i = [0 : floor(CARRIER_W / pitch)]) {
        c = [margin + r * 0.866 + i * pitch + (j % 2) * pitch / 2, margin + r + j * pitch * 0.866];
        if (c[0] + r <= CARRIER_W - margin && c[1] + r <= d - margin
            && (c[0] + r < skip_x[0] || c[0] - r > skip_x[1])
            && min([for (k = concat(keep, [[-1e3, -1e3, 0]])) norm([c[0], c[1]] - [k[0], k[1]]) - k[2]]) > r + 2)
            translate(c) rotate(30) circle(r = r, $fn = 6);
    }
}

// nx × ny rounded windows between ribs, with solid rings around `keep` ([x, y, r])
module window_grid_2d(d, nx, ny, margin, rib, keep) {
    cw = (CARRIER_W - 2 * margin - (nx - 1) * rib) / nx;
    ch = (d - 2 * margin - (ny - 1) * rib) / ny;
    offset(r = 4) offset(delta = -4) difference() {
        for (i = [0 : nx - 1], j = [0 : ny - 1]) translate([margin + i * (cw + rib), margin + j * (ch + rib)]) square([cw, ch]);
        for (k = keep) translate([k[0], k[1]]) circle(r = k[2] + 4);
    }
}

// ------------------------------------------------------------------ tray
// Under the drag chain (it slides along y over the bottom), slots along y instead of hexagons
module chain_slots_2d(keep) {
    difference() {
        for (x = [CHAIN_X[0] + 3 : 9 : CHAIN_X[1] - 5], y0 = [22 : 46 : CARRIER_D - 50])
            translate([x, y0]) square([5, 40]);
        for (k = keep) translate([k[0], k[1]]) circle(r = k[2] + 2.5);
        for (r = CHAIN_RAILS) translate([r[0] - 2, r[1] - 2]) square([5.2, r[2] - r[1] + 4]);   // under the rails
    }
}

module tray_bottom_2d() {
    keep = concat(
        [for (h = NODE_HOLES) concat(node_xy(h), [5])],
        [for (c = cam_inserts()) concat(c, [5])],
        [for (b = ANCHOR_BOSSES) concat(b, [5])],
        [for (t = JUMPER_TIES) concat(t, [6])]);
    difference() {
        square([CARRIER_W, CARRIER_D]);
        relief_2d(CARRIER_D, keep, skip_x = CHAIN_X);
        chain_slots_2d(keep);
    }
}

// ledge (drawer runner surface) + guide wall + lip, left side; 45° gussets below, every GUSSET_STEP and
// either side of what they must clear (the row cable's window, this side's latch arm, the node's screws),
// the ledge bridging between them.  The ledge runs from the fascia (raised to it, tray()): over the window
// it is a bridge from the fascia to the wall behind.  `latch_y`: this side's latch arm (undef: none)
module guide_left(latch_y, free_more = []) {
    y0 = GUIDE_Y0;
    y1 = CARRIER_D - 2;
    free = concat([[JUMPER_Y[0] - 1, JUMPER_Y[1] + 1]], is_undef(latch_y) ? [] : [[latch_y - 2, latch_y + LATCH_ARM + 1]],
                  [for (p = NODE_ACCESS) [p[1] - NODE_ACCESS_D / 2 - 1, p[1] + NODE_ACCESS_D / 2 + 1]], free_more);
    gussets = concat([for (g = [y0 : GUSSET_STEP : y1 - GUSSET_T]) g], [y1 - GUSSET_T],
                     [for (f = free) each [f[0] - GUSSET_T - 0.5, f[1] + 0.5]]);
    difference() {
        union() {
            translate([0, 0, LEDGE_Z - LEDGE_T]) cube([LEDGE_X, y1, LEDGE_T]);
            // the side wall stops at CARRIER_WALL_H (the old deck's underside): raise it to the
            // ledge, which then sits on the wall all along instead of on the gussets alone
            translate([0, 0, CARRIER_WALL_H - EPS]) cube([WALL, y1, LEDGE_Z - LEDGE_T - CARRIER_WALL_H + 2 * EPS]);
            for (y = gussets)
                if (y >= y0 && y <= y1 - GUSSET_T && len([for (f = free) if (y + GUSSET_T > f[0] && y < f[1]) 1]) == 0)
                    translate([0, y, LEDGE_Z - LEDGE_T]) rotate([90, 0, 0]) mirror([0, 0, 1])
                        linear_extrude(GUSSET_T) polygon([[WALL - EPS, 0], [LEDGE_X, 0], [WALL - EPS, -(LEDGE_X - WALL)]]);
            translate([0, y0, LEDGE_Z]) cube([GUIDE_WALL_T, y1 - y0, GUIDE_TOP - LEDGE_Z]);
            translate([0, y1, 0]) rotate([90, 0, 0]) linear_extrude(y1 - y0)
                polygon([[GUIDE_WALL_T - EPS, LIP_UNDER - EPS], [LIP_X, LIP_UNDER + LIP_X - GUIDE_WALL_T], [LIP_X, GUIDE_TOP],
                         [GUIDE_WALL_T - EPS, GUIDE_TOP]]);
        }
        // lead-in under the lip at the front: a 45° chamfer (test print, 2026-12-05: the old 1.4-in-6 ramp
        // printed as a stair of curled steps, one per layer, where the drawer's flange goes in)
        translate([GUIDE_WALL_T, y0 - EPS, LEDGE_Z + GUIDE_LIP_Z - EPS]) hull() {
            cube([DRAWER_X0, EPS, 1.4]);
            translate([0, 1.4, 0]) cube([DRAWER_X0, EPS, EPS]);
        }
        // drawer end stop: a PT 2.3 × 8 screw (LIP_SCREW) through the lip, biting into the ledge; and a
        // sled bay's lock screws, the same way: its port block's flanges, and a fixed bay's sled (in a drawer
        // bay the first pair locks the drawer shut, for carrying the rack).  Round each shank, between the
        // ledge and the lip, the guide wall is relieved (its face is 0.15 mm inside the shank's reach).  The head sits
        // in a counterbore at the old flat lip's top, so the screw reaches as deep into the ledge as it did.  The
        // pilot stops 0.4 above the ledge's underside: where the ledge is a bridge (the stop screw, over the row
        // cable's window) its first layers pass over it instead of ending on a rim over air; the tip pierces it
        for (y = [STOP_Y, BLOCK_LOCK_Y, SLED_LOCK_Y]) {
            translate([STOP_PIN_X, y, LEDGE_Z - LEDGE_T + 0.4]) cylinder(d = LIP_SCREW[2], h = 10);
            translate([STOP_PIN_X, y, LEDGE_Z + GUIDE_LIP_Z - 1]) cylinder(d = LIP_SCREW[3], h = GUIDE_TOP - LEDGE_Z - GUIDE_LIP_Z + 2);
            translate([STOP_PIN_X, y, LEDGE_Z + GUIDE_LIP_Z + GUIDE_LIP_T]) cylinder(d = LIP_SCREW[1] + 0.5, h = GUIDE_TOP);
            translate([STOP_PIN_X, y, LEDGE_Z - EPS]) cylinder(d = LIP_SCREW[0] + 0.8, h = GUIDE_LIP_Z + 2 * EPS);
        }
    }
}

// over each latch arm's window the ledge gets no gusset (one would grow from the arm): a rib standing on the
// floor mid-window, clear of the arm's travel, halves the ledge's bridge there.  Its top widens at 45° to the
// wall's outer face and to the ledge's inner edge.  Added after the cuts (the window's cut would take its top
// off).  Left side; `ly` = barb catch face
module latch_rib(ly) {
    top = LEDGE_Z - LEDGE_T;
    x0 = WALL + LATCH_FLOOR + 1;                        // 1 mm past the arm's travel
    x1 = x0 + 3;                                        // the floor's hexagon relief starts at x 9
    yc = ly + (LATCH_ARM - 1) / 2;                      // midway between the window's two gussets (guide_left)
    translate([0, yc + GUSSET_T / 2, 0]) rotate([90, 0, 0]) linear_extrude(GUSSET_T)
        polygon([[x0, 0], [x1, 0], [x1, top - (LEDGE_X - x1)], [LEDGE_X, top + EPS], [0, top + EPS], [x0, top - x0]]);
}

// a node access hole over the row cable's window cuts the ledge's bridge there off from the fascia: the
// bridge's lines would start at the hole's rim, over air (test print, 2026-12-05: they hung in loops).  A
// rib standing on the floor just behind the hole, in front of the J1 plug's band (JUMPER_W) and clear of
// the node's edge, anchors them; its top widens at 45° to the wall's outer face and to the ledge's inner
// edge.  The ledge between the rib and the hole's rim (3.5 mm at the rim's corners) sits on a corbel growing
// forwards from the rib at 45°, under the rib's own 45° top towards the ledge's inner edge, cut round the
// screw's path (0.2 outside the hole).  Added after the cuts, as latch_rib.  `p` = the hole's centre
module access_rib(p) {
    top = LEDGE_Z - LEDGE_T;
    x1 = NODE_X0 - 0.5;
    y0 = p[1] + NODE_ACCESS_D / 2 + 0.3;
    y1 = PWR_NOTCH_Y - JUMPER_W / 2 - 0.5;
    yf = p[1];                                          // the ledge's edge behind the opening to the front
    translate([0, y1, 0]) rotate([90, 0, 0]) linear_extrude(y1 - y0)
        polygon([[WALL - EPS, 0], [x1, 0], [x1, top - (LEDGE_X - x1)], [LEDGE_X, top + EPS], [0, top + EPS], [WALL - EPS, top - WALL]]);
    difference() {
        intersection() {
            translate([WALL - EPS, 0, 0]) rotate([90, 0, 90]) linear_extrude(LEDGE_X - WALL + EPS)
                polygon([[yf, top + EPS], [y0 + EPS, top + EPS], [y0 + EPS, top - (y0 + EPS - yf)]]);
            translate([0, y0 + EPS, 0]) rotate([90, 0, 0]) linear_extrude(y0 - yf + 2 * EPS)
                polygon([[WALL - EPS, top + EPS], [LEDGE_X, top + EPS], [WALL - EPS, top - (LEDGE_X - WALL)]]);
        }
        translate([p[0], p[1], 0]) cylinder(d = NODE_ACCESS_D + 0.4, h = top + 1);
    }
}

// the RESET notch and the node's rear access hole cut the left ledge's bridge between two gussets: its lines
// would end on their rims, over air, and so would the rims' own walls (G-code check, 2026-12-05).  From a
// gusset's width in front of the notch to the gusset behind the hole, the ledge sits on the gussets' 45° wedge
// instead, cut round the pin's path and the screw's (0.2 outside the hole, as access_rib).  Clear of the
// node: only SW1 (1.5 mm tall) and H1 lie under it.  Added after the cuts, as latch_rib
module reset_fill() {
    top = LEDGE_Z - LEDGE_T;
    rs = node_xy(NODE_RESET);
    rr = LEDGE_X - rs[0] + 1.5;                                 // the notch (tray())
    p = [for (q = NODE_ACCESS) if (q[1] > rs[1]) q][0];          // the hole behind it
    ya = rs[1] - rr - 0.5 - GUSSET_T;
    yb = p[1] + NODE_ACCESS_D / 2 + 1.5;                         // the hole's rear gusset (guide_left)
    difference() {
        translate([0, ya, top]) rotate([90, 0, 0]) mirror([0, 0, 1]) linear_extrude(yb - ya + EPS)
            polygon([[WALL - EPS, EPS], [LEDGE_X, EPS], [WALL - EPS, -(LEDGE_X - WALL)]]);
        translate([rs[0], rs[1], 0]) cylinder(r = rr, h = top + 1);
        translate([p[0], p[1], 0]) cylinder(d = NODE_ACCESS_D + 0.4, h = top + 1);
    }
}

module tray() {
    for (p = NODE_ACCESS) if (p[1] + NODE_ACCESS_D / 2 > JUMPER_Y[0] && p[1] - NODE_ACCESS_D / 2 < JUMPER_Y[1]) access_rib(p);
    reset_fill();
    if (LATCH == "left") latch_rib(LATCH_Y[0]);
    else translate([CARRIER_W, 0, 0]) mirror([1, 0, 0]) latch_rib(LATCH_Y[1]);
    difference() {
        union() {
            linear_extrude(CARRIER_BOTTOM) tray_bottom_2d();
            cube([CARRIER_W, CARRIER_FASCIA, CARRIER_WALL_H]);                       // fascia
            // raised to the ledges at both ends: they start on it
            for (x = [0, CARRIER_W - LEDGE_X]) translate([x, 0, CARRIER_WALL_H - EPS])
                cube([LEDGE_X, CARRIER_FASCIA, LEDGE_Z - LEDGE_T - CARRIER_WALL_H + 2 * EPS]);
            translate([0, CARRIER_D - WALL, 0]) cube([CARRIER_W, WALL, CARRIER_WALL_H]);   // rear wall
            both_sides(CARRIER_D, CARRIER_WALL_H, GROOVE_END);
            // the left one: no gusset under the detent tab, which bends down, nor over the node's C1 (its top
            // 1.5 under the ledge, inside a gusset's 45° slope)
            guide_left(latch_y("left"), concat([[node_xy(NODE_C1)[1] - NODE_C1[2] / 2 - 1, node_xy(NODE_C1)[1] + NODE_C1[2] / 2 + 1]],
                DRAWER_DETENT == "printed" ? [[DETENT_TAB_Y0 - DETENT_TAB[2] - 1, DETENT_TAB_Y0 + DETENT_TAB[1] + 1]] : []));
            translate([CARRIER_W, 0, 0]) mirror([1, 0, 0]) guide_left(latch_y("right"));
            // node PCB standoffs
            for (h = NODE_HOLES) translate(concat(node_xy(h), [0]))
                cylinder(d = BOSS_D, h = CARRIER_BOTTOM + CARRIER_STANDOFF);
            // camera-pod insert bosses (inserts go in from below)
            for (c = cam_inserts()) translate([c[0], c[1], 0]) cylinder(d = 7.5, h = CARRIER_BOTTOM + 4);
            // the row cable's two tie anchors, in front of the chain foot's reach (panels.scad › JUMPER_Y)
            for (t = JUMPER_TIES) translate([t[0], t[1], 0]) tie_anchor();
            // drag-chain anchor bosses (2 × M3 inserts, outside the fixed run) and the low rails
            for (b = ANCHOR_BOSSES) translate(concat(b, [0])) cylinder(d = 7.5, h = ANCHOR_Z0);
            for (r = CHAIN_RAILS) translate([r[0], r[1], 0]) cube([1.2, r[2] - r[1], CARRIER_BOTTOM + 3]);
            // the detent: magnet, its pad (the left ledge widened under the drawer's magnet, on a 45° gusset);
            // printed, the bump on the tab (carrier.scad › DETENT_TAB)
            if (DRAWER_DETENT == "magnet") translate([0, DETENT_LEDGE[1] - DETENT_PAD[1] / 2, LEDGE_Z - LEDGE_T]) {
                cube([DETENT_PAD[0], DETENT_PAD[1], LEDGE_T]);
                rotate([90, 0, 0]) mirror([0, 0, 1]) linear_extrude(DETENT_PAD[1])
                    polygon([[WALL - EPS, 0], [DETENT_PAD[0], 0], [WALL - EPS, -(DETENT_PAD[0] - WALL)]]);
            }
            else translate([DETENT_TAB_X, DETENT_TAB_Y - DETENT_BUMP[1] / 2, LEDGE_Z - EPS]) rotate([90, 0, 90])
                linear_extrude(DETENT_TAB[0]) polygon([[0, 0], [DETENT_BUMP[0], DETENT_BUMP[0]],
                    [DETENT_BUMP[1] - DETENT_BUMP[0], DETENT_BUMP[0]], [DETENT_BUMP[1], 0]]);
        }
        // the node's and the pods' M3 × 8 go deeper than the inserts: their holes run on through the floor
        // and through the bosses' tops
        for (h = NODE_HOLES) translate(concat(node_xy(h), [CARRIER_BOTTOM + CARRIER_STANDOFF]))
            insert_hole(INSERT_M3, runout = CARRIER_BOTTOM + CARRIER_STANDOFF - INSERT_M3[1] + 1);
        for (c = cam_inserts()) translate([c[0], c[1], 0]) mirror([0, 0, 1]) insert_hole(INSERT_M3, runout = CARRIER_BOTTOM + 4 - INSERT_M3[1] + 1);
        for (b = ANCHOR_BOSSES) translate(concat(b, [ANCHOR_Z0])) insert_hole(INSERT_M3);
        fascia_cutouts();
        latch_cuts(LEDGE_Z - LEDGE_T);
        // the visual language: R3 on the fascia's two outer vertical corners (with the ledges' front ends), a 0.5
        // chamfer on its bed edge, a 0.8 round on its top front edge between the raised ends
        for (m = [0, 1]) translate([m * CARRIER_W, 0, -EPS]) mirror([m, 0, 0])
            multmatrix([[0, 0, 1, 0], [0, 1, 0, 0], [1, 0, 0, 0], [0, 0, 0, 1]]) edge_round(LEDGE_Z + 1, r = VL_R[0]);
        edge_chamfer(CARRIER_W);
        translate([LEDGE_X, 0, CARRIER_WALL_H]) mirror([0, 0, 1]) edge_round(CARRIER_W - 2 * LEDGE_X);
        // bay label recess on the fascia, right of the controls (FASCIA_LABEL)
        if (FASCIA_LABEL) translate([CARRIER_W - 34, 0.6 - EPS, CARRIER_WALL_H / 2]) rotate([90, 0, 0])
            linear_extrude(0.7) square([52, 11], center = true);
        // row cable: through both side walls and their runners, under the ledge
        for (x = [-RUNNER_OUT - 1, CARRIER_W - WALL - EPS])
            translate([x, JUMPER_Y[0], JUMPER_Z0]) cube([WALL + RUNNER_OUT + 1 + 2 * EPS, JUMPER_Y[1] - JUMPER_Y[0], LEDGE_Z - LEDGE_T - JUMPER_Z0]);
        // rear service slot (row feed, the camera lead, airflow): open to the wall's top edge, so the leads drop in
        // from above and nothing bridges over it; its corners R1.5, in and out
        translate([0, CARRIER_D + 1, 0]) rotate([90, 0, 0]) linear_extrude(WALL + 2) {
            translate([20, CARRIER_BOTTOM + 2]) offset(r = VL_R[1]) offset(delta = -VL_R[1]) square([60, CARRIER_WALL_H]);
            for (s = [0, 1]) translate([s == 0 ? 20 - VL_R[1] : 80, CARRIER_WALL_H - VL_R[1]]) difference() {
                square([VL_R[1] + EPS, VL_R[1] + EPS]);
                translate([s == 0 ? 0 : VL_R[1], 0]) circle(r = VL_R[1], $fn = 32);
            }
        }
        // the node's RESET button sits under the left ledge's inner edge: a notch over its plunger lets a
        // pin reach it from above, drawer pulled out; the drawer still rests on 1.5 mm of ledge there.  Down
        // through the gusset behind it too (reset_fill)
        translate(concat(node_xy(NODE_RESET), [LEDGE_Z - LEDGE_T - (LEDGE_X - WALL) - 1]))
            cylinder(r = LEDGE_X - node_xy(NODE_RESET)[0] + 1.5, h = LEDGE_X - WALL + LEDGE_T + 2);
        // screwdriver access to the node's left screws (NODE_ACCESS)
        for (p = NODE_ACCESS) translate([p[0], p[1], 0]) {
            r = NODE_ACCESS_D / 2;
            translate([0, 0, LEDGE_Z - LEDGE_T - 1]) cylinder(d = NODE_ACCESS_D, h = GUIDE_TOP - LEDGE_Z + LEDGE_T + 2);
            translate([0, 0, LEDGE_Z - 0.6]) cylinder(d1 = NODE_ACCESS_D, d2 = NODE_ACCESS_D + 1.2 + 2 * EPS, h = 0.6 + EPS);
            translate([0, 0, LEDGE_Z + GUIDE_LIP_Z - EPS]) cylinder(d1 = NODE_ACCESS_D + 2, d2 = NODE_ACCESS_D, h = 1);
            if (p[1] - r < GUIDE_Y0 + 2)
                translate([-r, CARRIER_FASCIA - p[1], LEDGE_Z - LEDGE_T - 1]) cube([LEDGE_X + 1 - p[0] + r, p[1] - CARRIER_FASCIA, GUIDE_TOP - LEDGE_Z + LEDGE_T + 2]);
        }
        // closed-position detent: the magnet flush with the left ledge (the pad below gives it its depth), or the
        // tab's slits: either side and across its free front end, down to a skin under the ledge (DETENT_SKIN)
        if (DRAWER_DETENT == "magnet")
            translate([DETENT_LEDGE[0], DETENT_LEDGE[1], LEDGE_Z]) magnet_pocket(DRAWER_MAGNET[0], DRAWER_MAGNET[1]);
        else translate([0, 0, LEDGE_Z - LEDGE_T + DETENT_SKIN]) {
            s = DETENT_TAB[2];
            for (x = [DETENT_TAB_X - s, DETENT_TAB_X + DETENT_TAB[0]])
                translate([x, DETENT_TAB_Y0 - s, 0]) cube([s, DETENT_TAB[1] + s, LEDGE_T + 2]);
            translate([DETENT_TAB_X - s, DETENT_TAB_Y0 - s, 0]) cube([DETENT_TAB[0] + 2 * s, s, LEDGE_T + 2]);
        }
    }
}

// ------------------------------------------------------------------ plates: cap (ceiling) and floor
// A regular grid at the camera-pod pitch (CAM_MOUNT[2] = 30 mm), centred on the plate, with a
// boss and a through hole for an M3 heat-set insert at every rib crossing: the pod screws to
// any 30 mm square of crossings (centred on the bay by default), and the floor plate takes
// the PSU / hub brackets the same way.  No insert needed where nothing is mounted.
PLATE_WALL_H = RUNNER_Z[1] + 2;
GRID = CAM_MOUNT[2];
GRID_RIB = 6;
GRID_BORDER = 7;
function grid_lines(len) = [for (k = [-10 : 10]) let (v = len / 2 + GRID / 2 + k * GRID)
                            if (v > GRID_BORDER + GRID_RIB && v < len - GRID_BORDER - GRID_RIB) v];

module grid_windows_2d(d) {
    xs = concat([GRID_BORDER - GRID_RIB / 2], grid_lines(CARRIER_W), [CARRIER_W - GRID_BORDER + GRID_RIB / 2]);
    ys = concat([GRID_BORDER - GRID_RIB / 2], grid_lines(d), [d - GRID_BORDER + GRID_RIB / 2]);
    for (i = [0 : len(xs) - 2], j = [0 : len(ys) - 2])
        translate([xs[i] + GRID_RIB / 2, ys[j] + GRID_RIB / 2])
            offset(r = 3) offset(delta = -3) square([xs[i + 1] - xs[i] - GRID_RIB, ys[j + 1] - ys[j] - GRID_RIB]);
}

module tie_plate(d, runner_end) {
    pegs = [for (x = grid_lines(CARRIER_W), y = grid_lines(d)) [x, y]];
    difference() {
        union() {
            linear_extrude(CARRIER_BOTTOM) difference() {
                square([CARRIER_W, d]);
                grid_windows_2d(d);
            }
            both_sides(d, PLATE_WALL_H, runner_end);
            for (y = [0, d - WALL]) translate([0, y, 0]) cube([CARRIER_W, WALL, 8]);   // front / rear lips
            for (p = pegs) translate([p[0], p[1], 0]) cylinder(d = 7.5, h = CARRIER_BOTTOM + 4);
        }
        for (p = pegs) translate([p[0], p[1], -EPS]) cylinder(d = INSERT_M3[0], h = CARRIER_BOTTOM + 5);
        latch_cuts(PLATE_WALL_H + 1);
    }
}

if (PART == "tray") tray();
else if (PART == "cap_plate") tie_plate(CARRIER_D, GROOVE_END);
else if (PART == "floor_plate") tie_plate(FLOOR_D, FLOOR_D);
