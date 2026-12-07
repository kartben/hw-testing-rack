// Front clip — ties the ladders' front edges to the floor and cap plates, so the rack can't spread at the front.
//
//   openscad -D 'PART="floor"' -D 'SIDE="middle"' -o clip_floor_middle.stl parts/front_clip.scad
//   openscad -D 'PART="cap"'   -D 'SIDE="left"'   -o clip_cap_left.stl     parts/front_clip.scad
//
// A plate's runners only push on the ladders' grooves: nothing stops two ladders from moving apart at the
// front, where no brace reaches.  The clip drops in from above at a ladder's front edge, onto the plates'
// front lips.  A bar crosses in front of the ladder.  Behind it, a leg goes over the lip and down behind it,
// into each plate beside that ladder, against the inside face of the plate's side wall.
//   * "middle", on a ladder between two bays: a leg into each plate.  It clamps the ladder between the
//     two plates' side walls.
//   * "left" / "right", on the rack's outer ladder: one leg into the plate, and an arm along the ladder's
//     outer face.  It clamps the ladder against the plate's side wall.
// With a clip on every ladder, the front edges are tied in a chain: ladder, plate, ladder, plate, ladder.
// "floor" sits on the floor plate (horizontal), "cap" on the cap plate (20° slope; its bar stays square to
// the ladder's vertical front edge).
//
// Clip frame: x across the rack, 0 on the ladder's mid-plane, + into the bay (the left clip's plate);
// y back and z up as the plate's own (tray.scad › tie_plate): its lip's front face at y = 0, its bottom z = 0.
// Print: as exported, its top face on the bed; no supports.  PETG.
// CHECK = true renders what the clip shares with the ladder and plates round it: only its clamping faces' PULL.
include <../lib/panels.scad>
use <ladder.scad>
use <tray.scad>

PART = "floor";     // floor | cap: the plate it sits on
SIDE = "middle";    // middle | left | right: the ladder it sits on
CHECK = false;
PREVIEW = false;    // the clip in place, with the ladder and plates round it
IN_PLACE = false;   // the clip alone, in the clip frame (the web viewer: tools/webscene.py)

assert(PART == "floor" || PART == "cap", "PART: floor or cap");
assert(SIDE == "middle" || SIDE == "left" || SIDE == "right", "SIDE: middle, left or right");

// the plates (tray.scad › tie_plate)
PLATE_WALL_H = RUNNER_Z[1] + 2;          // its side walls' height
LIP = [WALL, 8];                         // its front lip: thickness, height
FLOOR_Y0 = PF + 1;                       // ladder.scad
FLOOR_D = PR - 2 - FLOOR_Y0;

// the ladder's front edge in the clip frame: y = LF0 + z · LF_T (vertical in the rack, so it leans on the cap plate)
LF0 = PART == "floor" ? PF - FLOOR_Y0 : (PF - FRAME_ROW_Y0) / cos(TILT);
LF_T = PART == "floor" ? 0 : tan(TILT);

PULL = 0.05;                             // its faces this much inside the walls' and ladder's free positions
WALL_IN = PANEL_T / 2 + PANEL_CLEAR + WALL;   // a plate's side wall: its inside face (x)
LEG_X = WALL_IN - PULL;                  // a leg's face against it
ARM_X = PANEL_T / 2 - PULL;              // the arm's face against the ladder (x = -ARM_X)
BAR_T = 3;                               // the bar, in front of the ladder
BAR_GAP = 0.2;                           // to the ladder's front edge
LEG_W = 6;
LEG_T = 2.2;                             // a leg behind the lip (in front of the power box: 0.65)
LIP_FRONT = 0.5;                         // round the lip: in front, behind
LIP_BACK = 0.15;
ARM_T = 2.6;
ARM_L = 7;                               // along the ladder's face, from its front edge
Z_LO = 2;                                // the bar's and arm's bottom
Z_TOP = PLATE_WALL_H;                    // its top, flush with the side walls'
LEG_Z0 = CARRIER_BOTTOM + 0.5;           // a leg's bottom behind the lip: it rests on the lip, over the floor
LEAD = 1.0;                              // 45° lead-ins on the faces that slide down along a wall or the ladder
FOOT = 0.4;                              // and on their top edges, the first layer as printed

X_HI = LEG_X + LEG_W;
X_LO = SIDE == "middle" ? -X_HI : -ARM_X - ARM_T;

// y measured from the ladder's front edge
module from_edge() multmatrix([[1, 0, 0, 0], [0, 1, LF_T, LF0], [0, 0, 1, 0], [0, 0, 0, 1]]) children();

// a 45° prism along y over an edge of a face at x0 (facing -x: dir = 1; facing +x: dir = -1), at height z
module edge_cut(x0, dir, z, size, up) translate([0, 40, 0]) rotate([90, 0, 0]) linear_extrude(80)
    polygon(up ? [[x0 - dir * EPS, z + EPS], [x0 + dir * size, z + EPS], [x0 - dir * EPS, z - size]]
               : [[x0 - dir * EPS, z - EPS], [x0 + dir * size, z - EPS], [x0 - dir * EPS, z + size]]);

module leg() difference() {
    intersection() {
        translate([LEG_X, -30, Z_LO]) cube([LEG_W, 30 + LIP[0] + LIP_BACK + LEG_T, Z_TOP - Z_LO]);
        from_edge() translate([LEG_X - 1, -BAR_GAP - BAR_T, -10]) cube([LEG_W + 2, 60, 40]);
    }
    translate([LEG_X - 1, -LIP_FRONT, -1]) cube([LEG_W + 2, LIP_FRONT + LIP[0] + LIP_BACK, LIP[1] + 0.2 + 1]);   // the lip
    translate([LEG_X - 1, -LIP_FRONT, -1]) cube([LEG_W + 2, 60, LEG_Z0 + 1]);                                  // the floor
    // the wall's top edge slides down its face, behind the lip and over it
    intersection() {
        edge_cut(LEG_X, 1, LEG_Z0, LEAD, false);
        translate([0, -LIP_FRONT, 0]) cube([20, 30, 20]);
    }
    intersection() {
        edge_cut(LEG_X, 1, LIP[1] + 0.2, LEAD, false);
        translate([0, -LIP_FRONT, 0]) cube([20, LIP_FRONT + LIP[0] + LIP_BACK, 20]);
    }
    edge_cut(LEG_X, 1, Z_TOP, FOOT, true);
}

module clip() {
    union() {
        from_edge() translate([X_LO, -BAR_GAP - BAR_T, Z_LO]) cube([X_HI - X_LO, BAR_T, Z_TOP - Z_LO]);
        leg();
        if (SIDE == "middle") mirror([1, 0, 0]) leg();
        else from_edge() difference() {   // the arm along the ladder's outer face
            translate([X_LO, -BAR_GAP - BAR_T, Z_LO]) cube([ARM_T, BAR_GAP + BAR_T + ARM_L, Z_TOP - Z_LO]);
            edge_cut(-ARM_X, -1, Z_LO, LEAD, false);
            edge_cut(-ARM_X, -1, Z_TOP, FOOT, true);
        }
    }
}

// ------------------------------------------------------------------ what it sits in, for CHECK
// the ladder module's frame (x = rack Y, y = rack Z, z = across) -> the clip frame
module ladder_here() {
    to_clip = [[0, 0, 1, -PANEL_T / 2], [1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 0, 1]];
    if (PART == "floor") multmatrix(to_clip) translate([-FLOOR_Y0, 0, 0]) ladder_base();
    else multmatrix(to_clip) rotate([0, 0, -TILT]) translate([-FRAME_ROW_Y0, -row_z(1), 0]) ladder_cap(1);
}
module plate_here() translate([PANEL_T / 2 + PANEL_CLEAR, 0, 0])
    if (PART == "floor") tie_plate(FLOOR_D, FLOOR_D); else tie_plate(CARRIER_D, GROOVE_END);
module context() intersection() {
    translate([-40, -20, -5]) cube([80, 40, 40]);
    union() {
        ladder_here();
        plate_here();
        if (SIDE == "middle") mirror([1, 0, 0]) plate_here();
        // the power box in the base cell, against its left side (power_box.scad), 0.4 forward on its sockets
        if (PART == "floor" && SIDE == "left")
            translate([PANEL_T / 2 + PANEL_CLEAR + PBOX_X, FRAME_ROW_Y0 - FLOOR_Y0 - 0.4, BOSS_Z0]) cube(PBOX_SIZE);
    }
}
BOSS_Z0 = CARRIER_BOTTOM + 4 - 3.2;      // power_box.scad › BOX_Z0

module oriented() mirror([SIDE == "right" ? 1 : 0, 0, 0]) children();

if (CHECK) intersection() { clip(); context(); }
else if (PREVIEW) oriented() { color("orange") clip(); color("silver") context(); }
else if (IN_PLACE) oriented() clip();
else oriented() translate([0, 0, Z_TOP]) mirror([0, 0, 1]) clip();   // top face on the bed
