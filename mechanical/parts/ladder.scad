// Ladder — the printed side wall between two bays of the panel frame (no aluminium).
//
//   openscad -D 'PART="row"' -D ROW=0 -o ladder_a.stl  parts/ladder.scad   (holds row A's trays)
//   openscad -D 'PART="base"'          -o ladder_base.stl parts/ladder.scad (floor -> row A)
//   openscad -D 'PART="cap"' -D ROW=2  -o ladder_cap.stl  parts/ladder.scad (on top of the last row)
//
// One ladder per column boundary and per row; trays on both sides share it.  A row ladder
// runs from the bottom plane of its row's trays to the bottom plane of the next row's: front
// post, rear post, a bottom band along the slope (grooves on both faces for the tray runners,
// latch windows, the row cable hole), a top band (slots for the next ladder's hooks) and a
// brace.  Stacking: the lower ladder's top edge carries a ridge, the upper one's bottom edge
// the matching notch and two snap hooks in its own plane; the hooks face opposite ways, which
// also locates the ladders along the slope.  Release a hook by pushing its barb through the
// window.  Print: flat as modelled (the profile is in XY), PETG, 3 walls, 15 % infill.
include <../lib/panels.scad>

PART = "row";       // row | base | cap
ROW = 0;            // row whose trays the ladder holds (A = 0); for "cap": the row above the last
MARKS = false;      // a row ladder's row letter and FRONT arrow, debossed on its top face

FLOOR_BAND = 22;                         // base ladder bottom band (frame Z)
FLOOR_Y0 = PF + 1;                       // floor plate front edge (frame Y)
FLOOR_D = PR - 2 - FLOOR_Y0;             // floor plate depth (its rear end = the groove end)
HOOK_DIR = [1, -1];                      // barb towards +y / -y (locates the ladders along y)
// the row cable's hole through a row ladder's bottom band (lib/panels.scad › JUMPER_Y): up to 0.4 over the trays'
// windows (their top is under the ledge, tray.scad), 6 mm of front post kept before it and a 6 mm lintel over it, so
// the front post and the brace stay tied to the band round it
JUMPER_Z1 = CARRIER_PLENUM - 2.5 + 0.4;
JUMPER_POST = 6;
JUMPER_LINTEL = 6;

// ------------------------------------------------------------------ snap hooks (2D, local: x = row y - hy)
module hook_local() {
    translate([-HOOK_W / 2, -HOOK_DROP]) square([HOOK_W, HOOK_DROP + 0.01]);
    polygon([[HOOK_W / 2 - 0.01, -(HOOK_NECK + 0.3)], [HOOK_W / 2 + HOOK_BARB, -(HOOK_NECK + 0.3)],
             [HOOK_W / 2 + HOOK_BARB, -(HOOK_DROP - 2.5)], [HOOK_W / 2 - 0.01, -HOOK_DROP]]);
}
module hook_relief_local()           // frees the beam root inside the ladder's own band, its ends round
    for (s = [-1, 1]) translate([s > 0 ? HOOK_W / 2 : -HOOK_W / 2 - 1, -0.5]) {
        square([1, HOOK_ROOT]);
        translate([0.5, HOOK_ROOT]) circle(r = HOOK_RELIEF_R, $fn = 24);
    }
// a print aid: for its first layers a hook stands alone on the bed, cut off from the band by its reliefs, its tip
// 9 mm past the band (a PETG cap lost one that way).  A 0.4 mm ear under the tip, overlapping only its last mm,
// holds it down; snap it off and trim the tip after printing.  -D HOOK_EARS=false: none (the web scene passes ears = false)
HOOK_EARS = true;
HOOK_EAR = [5, 0.4];                 // radius, thickness
module hook_ear_local() translate([0, -HOOK_DROP - HOOK_EAR[0] + 1]) circle(r = HOOK_EAR[0], $fn = 48);
module hook_ears3(k, ears) if (ears) linear_extrude(HOOK_EAR[1]) each_hook(k) hook_ear_local();
module hook_slot_local() {           // receiving slot in the lower ladder's top band
    translate([-HOOK_W / 2 - 1.2, -HOOK_NECK - 0.01]) square([HOOK_W + 1.4, HOOK_NECK + 1]);
    translate([-HOOK_W / 2 - 1.2, -(HOOK_DROP + 1)]) square([HOOK_W + 1.2 + HOOK_BARB + 1.0, HOOK_DROP + 1 - HOOK_NECK]);
}
module each_hook(k) for (i = [0 : len(HOOK_Y) - 1])
    in_row(k) translate([HOOK_Y[i], 0]) mirror([HOOK_DIR[i] < 0 ? 1 : 0, 0]) children();

// ------------------------------------------------------------------ 2D features
module windows_2d(k0, d0, k1, d1, z0 = undef) {      // children: kept out of the window
    y0 = PF + POST_W;
    y1 = PR - POST_W;
    a = is_undef(z0) ? [y0, line_z(k0, d0, y0)] : [y0, z0];
    b = is_undef(z0) ? [y1, line_z(k0, d0, y1)] : [y1, z0];
    offset(r = WIN_R) offset(delta = -WIN_R) difference() {
        polygon([a, b, [y1, line_z(k1, d1, y1)], [y0, line_z(k1, d1, y0)]]);
        hull() {
            translate(a) circle(d = BRACE_W);
            translate([y1, line_z(k1, d1, y1)]) circle(d = BRACE_W);
        }
        children();
    }
}
module latch_windows_2d(k) for (ly = LATCH_Y)
    in_row(k) translate([ly - 0.2, GROOVE_Z[0]]) square([LATCH_WIN, GROOVE_Z[1] - GROOVE_Z[0]]);
module jumper_2d(k)
    offset(r = VL_R[1]) offset(delta = -VL_R[1]) intersection() {
        in_row(k) translate([JUMPER_Y[0], JUMPER_Z0 - 0.5]) square([JUMPER_Y[1] - JUMPER_Y[0], JUMPER_Z1 - JUMPER_Z0 + 0.5]);
        translate([PF + JUMPER_POST, -1000]) square([1000, 3000]);
    }
module jumper_lintel_2d(k)           // the band round the hole, kept out of the window above it
    in_row(k) translate([-100, -100]) square([JUMPER_Y[1] + JUMPER_LINTEL + 100, JUMPER_Z1 + JUMPER_LINTEL + 100]);

// ------------------------------------------------------------------ 3D features
module ridge3(k)                     // along line z = 0 of row k (a top edge), short of the rounded corners
    intersection() {
        translate([PF + VL_R[0], -1000, -1]) cube([PR - PF - 2 * VL_R[0], 3000, PANEL_T + 2]);
        difference() {
            in_row3(k) hull() {
                translate([-60, -0.01, (PANEL_T - RIDGE_W) / 2]) cube([CARRIER_D + 120, 0.02, RIDGE_W]);
                translate([-60, RIDGE - 0.01, (PANEL_T - RIDGE_W) / 2 + RIDGE]) cube([CARRIER_D + 120, 0.01, RIDGE_W - 2 * RIDGE]);
            }
            for (hy = HOOK_Y) in_row3(k) translate([hy - RIDGE_GAP / 2, -1, -1]) cube([RIDGE_GAP, RIDGE + 2, PANEL_T + 2]);
        }
    }
module notch3(k)                     // along line z = 0 of row k (a bottom edge)
    difference() {
        in_row3(k) hull() {
            translate([-60, -0.5, (PANEL_T - RIDGE_W) / 2 - 0.2]) cube([CARRIER_D + 120, 0.5, RIDGE_W + 0.4]);
            translate([-60, RIDGE + 0.2 - 0.01, PANEL_T / 2 - 0.5]) cube([CARRIER_D + 120, 0.01, 1.0]);
        }
        for (hy = HOOK_Y) in_row3(k) translate([hy - RIDGE_GAP / 2, -1, -1]) cube([RIDGE_GAP, RIDGE + 4, PANEL_T + 2]);
    }
module grooves3(k)                   // tray runner grooves on both faces, open at the front, their lower lip chamfered
    in_row3(k) grooves_both(-40, GROOVE_END + 40);

module brace_holes3(zs)                // the brace screws' holes in the rear edge and their square nuts' pockets
    for (z = zs) {
        translate([PR + 1, z, PANEL_T / 2]) rotate([0, -90, 0]) cylinder(d = M3_CLEAR, h = BRACE_NUT_SET + BRACE_NUT[1] + 6, $fn = 20);
        a = BRACE_NUT[0] / 2 + BRACE_NUT_CLEAR;                  // the pocket's half-width round the screw's axis
        difference() {
            translate([PR - BRACE_NUT_SET - BRACE_NUT[1] - 2 * BRACE_NUT_CLEAR, z - a, PANEL_T / 2 - a])
                cube([BRACE_NUT[1] + 2 * BRACE_NUT_CLEAR, 2 * a, PANEL_T]);
            // the rib that holds the nut: along the pocket's depth, on its lower wall (z − a)
            translate([PR - BRACE_NUT_SET - BRACE_NUT[1] / 2 - BRACE_NUT_CLEAR - NUT_RIB[0] / 2, z - a - EPS, PANEL_T / 2 - a - 1])
                cube([NUT_RIB[0], NUT_RIB[1] + EPS, PANEL_T + 2]);
        }
    }

// the marks on a row ladder's top face (as printed): its row letter on the front post, and FRONT with an arrow
// in the top band, near the front (lib/common.scad › the visual language)
module row_marks3(k) translate([0, 0, PANEL_T]) {
    translate([PF + POST_W / 2, line_z(k, BAND_B + 30, PF + POST_W / 2)]) deboss(chr(65 + k), cap = 6);
    in_row3(k + 1) translate([10, -BAND_T / 2]) {
        translate([0, -2.5, -VL_DEPTH]) linear_extrude(VL_DEPTH + EPS) polygon([[0, 2.5], [5, 0], [5, 5]]);
        translate([7, 0]) deboss("FRONT", cap = 4.5, halign = "left");
    }
}

// ------------------------------------------------------------------ parts
module ladder_row(k, ears = HOOK_EARS) {
    difference() {
        union() {
            linear_extrude(PANEL_T) difference() {
                union() {
                    offset(r = VL_R[0]) offset(delta = -VL_R[0]) band_quad(k, 0, k + 1, 0);   // R3 corners
                    each_hook(k) hook_local();
                }
                windows_2d(k, BAND_B, k + 1, -BAND_T) jumper_lintel_2d(k);
                each_hook(k) hook_relief_local();
                each_hook(k + 1) hook_slot_local();
                latch_windows_2d(k);
                jumper_2d(k);
            }
            ridge3(k + 1);
            hook_ears3(k, ears);
        }
        grooves3(k);
        notch3(k);
        brace_holes3(brace_z(k));
        if (MARKS) row_marks3(k);
    }
}

module ladder_base() {
    difference() {
        union() {
            linear_extrude(PANEL_T) difference() {
                offset(r = VL_R[0]) offset(delta = -VL_R[0])
                    polygon([[PF, 0], [PR, 0], [PR, line_z(0, 0, PR)], [PF, line_z(0, 0, PF)]]);
                windows_2d(0, 0, 0, -BAND_T, z0 = FLOOR_BAND);
                each_hook(0) hook_slot_local();
                for (ly = LATCH_Y) translate([FLOOR_Y0 + ly - 0.2, GROOVE_Z[0]]) square([LATCH_WIN, GROOVE_Z[1] - GROOVE_Z[0]]);
            }
            ridge3(0);
        }
        // floor plate grooves (horizontal), open at the front, their lower lip chamfered
        grooves_both(PF - 1, FLOOR_Y0 + FLOOR_D - PF + 1);
        brace_holes3(brace_z(-1));
    }
}

module ladder_cap(k, ears = HOOK_EARS) {
    difference() {
        union() {
            linear_extrude(PANEL_T) difference() {
                union() {
                    offset(r = VL_R[0]) offset(delta = -VL_R[0]) band_quad(k, 0, k, BAND_B);   // R3, as the rows
                    each_hook(k) hook_local();
                }
                each_hook(k) hook_relief_local();
                latch_windows_2d(k);
            }
            hook_ears3(k, ears);
        }
        grooves3(k);
        notch3(k);
    }
}

if (PART == "row") ladder_row(ROW);
else if (PART == "base") ladder_base();
else if (PART == "cap") ladder_cap(ROW);
