// Front bar — a bar across the front of a row of bays that ties the ladders' front edges together, so they can't
// rock or spread there.  It complements the front clips (front_clip.scad), which tie each ladder to its plates.
//
//   openscad -o front_bar.stl parts/front_bar.scad
//
// One bar spans LADDERS ladders (the first rack, A1 + A2: 3).  It runs in front of their front edges, and a U behind
// it takes each ladder's front post (POST_W deep, PANEL_T thick): its arms lie along the ladder's faces, and a barb
// on each arm's tip snaps behind the post, into the ladder's window, pulling the bar against the front edge.  Push
// it on from the front, all three U's at once; to take it off, spread each U's arm tips.
// The same bar fits two places (where the window behind the front post is free, and nothing in the bays reaches
// the arms; checked on the 2-bay rack's model):
//   * low, on the base ladders: its bottom edge 40 mm up from the table, over the power box;
//   * high, on the row ladders: its top edge 20 mm under the cap plate.
// Bar frame: x across the rack, 0 on the first ladder's left face; y back, 0 on the ladders' front edges; z up.
// Print: as exported, flat on the bed (the bar is 343 mm long: diagonally on a 330 x 320 bed), PLA, no supports.
// The arms flex across the bar, in the layers' plane: 1.1 % strain at the snap.
include <../lib/panels.scad>

LADDERS = 3;
H = 16;                       // the bar's height
BAR_T = 5;                    // in front of the ladders
CLEAR = 0.05;                 // the arms' faces to the ladder's faces, per side
ARM_T = 1.8;
BARB = 0.45;                  // the barb's depth into the window
PULL = 0.05;                  // its catch face this much in front of the post's back face
LAND = 0.6;                   // the barb's flat, behind the catch face
RAMP = 2.0;                   // then its lead-in, to the arm's tip
RELIEF = 0.4;                 // round the U's inner corners: the ladder's sharp edges seat in them
FOOT = 0.3;                   // the first layer, set back from the faces that slide along a ladder
END_R = 1.5;                  // the bar's corners

ARM_L = POST_W - PULL + LAND + RAMP;
X0 = -CLEAR - ARM_T;
X1 = (LADDERS - 1) * PANEL_PITCH + PANEL_T + CLEAR + ARM_T;

module u_2d(x) {              // the U on the ladder whose left face is at x
    for (s = [0, 1]) {
        f = s == 0 ? x - CLEAR : x + PANEL_T + CLEAR;   // the arm's inner face
        d = s == 0 ? 1 : -1;                             // towards the ladder
        translate([s == 0 ? f - ARM_T : f, -EPS]) square([ARM_T, ARM_L + EPS]);
        polygon([[f - d * EPS, POST_W - PULL], [f + d * BARB, POST_W - PULL], [f + d * BARB, POST_W - PULL + LAND],
                 [f, ARM_L], [f - d * EPS, ARM_L]]);
    }
}

module profile_2d() difference() {
    union() {
        translate([X0, -BAR_T]) offset(r = END_R) offset(delta = -END_R) square([X1 - X0, BAR_T]);
        for (i = [0 : LADDERS - 1]) u_2d(i * PANEL_PITCH);
    }
    for (i = [0 : LADDERS - 1], x = [i * PANEL_PITCH - CLEAR, i * PANEL_PITCH + PANEL_T + CLEAR])
        translate([x, 0]) circle(r = RELIEF, $fn = 16);
}

// the first layer set back FOOT from the faces that slide along a ladder: the U's inside
module front_bar() {
    translate([0, 0, FOOT]) linear_extrude(H - FOOT) profile_2d();
    linear_extrude(FOOT + EPS) difference() {
        profile_2d();
        for (i = [0 : LADDERS - 1])
            translate([i * PANEL_PITCH - CLEAR - FOOT, -FOOT]) square([PANEL_T + 2 * (CLEAR + FOOT), ARM_L + 2 * FOOT]);
    }
}

front_bar();
