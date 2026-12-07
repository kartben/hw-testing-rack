// Panel frame (no aluminium): geometry shared by the ladders, trays and plates.
//
// The rack becomes a grid of printed parts:
//   * LADDERS: the side walls between bays, one per column boundary and per row, printed
//     flat.  A ladder is a frame (front post, rear post, a bottom band along the shelf slope
//     with the tray groove, a top band taking the next ladder's hooks, one brace).  Ladders
//     stack with a ridge/notch joint and in-plane snap hooks: no screws.
//   * TRAYS: the old carrier base + deck + drawer guides in one part.  Its two side walls
//     carry RUNNERS that slide into the ladders' grooves from the front; a flex arm in one
//     wall clicks a barb into a window of the groove (push it in through the window to pull the tray out).
//   * a BASE ladder (from the floor up to row A) with a floor plate, and a CAP strip on top
//     holding a cap plate (the top row's ceiling).
//
// Coordinates.  Frame: X right, Y back, Z up (as in config/rack.yaml).  Row k: origin at the
// front-bottom edge of its trays, y along the slope (back and up), z perpendicular to it.
// Ladder 2D profiles are drawn in the frame side plane: 2D x = frame Y, 2D y = frame Z; the
// part is that profile extruded PANEL_T along +z, which is also its print orientation.
include <carrier.scad>

TILT = FRAME_TILT;

PANEL_T = FRAME_PANEL_T;                 // ladder thickness (frame X), config/rack.yaml
PANEL_CLEAR = FRAME_PANEL_CLEAR;         // tray wall <-> ladder face, per side
PANEL_PITCH = BAY_PITCH;                 // 165.8: tray + ladder + 2 clearances (tools/rackcfg.py)

POST_W = 8;                             // front and rear posts (frame Y)
BAND_B = 18;                             // bottom band height (row z): the tray groove
BAND_T = 14;                             // top band height (row z): the next ladder's hooks
BRACE_W = 6;
WIN_R = 4;                               // window corner radius

PF = FRAME_ROW_Y0 - 6;                   // ladder front edge (frame Y), vertical
PR = FRAME_ROW_Y0 + CARRIER_D * cos(TILT);   // ladder rear edge

// tray runner <-> ladder groove (row z), grooves on both faces of the bottom band
RUNNER_Z = [8, 13];
GROOVE_Z = [RUNNER_Z[0] - 0.15, RUNNER_Z[1] + 0.15];
GROOVE_D = 2.4;                          // per face: leaves a 2.6 mm core
RUNNER_OUT = PANEL_CLEAR + GROOVE_D - 0.3;
RUNNER_Y0 = 4;
// the runner's underside slopes at 45° from its tip down to the wall (no overhang as printed); the grooves'
// lower lip takes the same chamfer on both faces, 0.15 off the slope (docs/printed-parts-fdm-review.md, item 1)
GROOVE_LIP = RUNNER_OUT - PANEL_CLEAR - (RUNNER_Z[0] - GROOVE_Z[0]) + 0.15 * sqrt(2);
// a groove on both faces of a ladder, local frame: x along it (from x0, `len` long), y = row z, z = thickness
module grooves_both(x0, len) for (f = [0, 1]) {
    translate([x0, GROOVE_Z[0], f == 0 ? -1 : PANEL_T - GROOVE_D]) cube([len, GROOVE_Z[1] - GROOVE_Z[0], GROOVE_D + 1]);
    translate([x0, 0, 0]) rotate([90, 0, 90]) linear_extrude(len) polygon(f == 0
        ? [[GROOVE_Z[0] + EPS, GROOVE_LIP + EPS], [GROOVE_Z[0] + EPS, -1], [GROOVE_Z[0] - GROOVE_LIP - 1, -1]]
        : [[GROOVE_Z[0] + EPS, PANEL_T - GROOVE_LIP - EPS], [GROOVE_Z[0] + EPS, PANEL_T + 1], [GROOVE_Z[0] - GROOVE_LIP - 1, PANEL_T + 1]]);
}
GROOVE_END = CARRIER_D - 2;              // closed rear end = the tray's insertion stop

// tray latch: flex arm in one side wall (tray.scad › LATCH); barb into a window through the groove core.  The arm is the wall
// from the bed up to the runner's top, so it prints on the bed: 0.9 % at the root for the barb's 1.2
LATCH_Y = [110, 70];                     // barb catch face (row y): left wall, right wall
LATCH_ARM = 32;
LATCH_SLOT = 1.0;                        // in front of the arm, and over it at the root
LATCH_FLOOR = 2.0;                       // the slit in the floor along the arm's inner face (1.2 of travel)
BARB = 1.2;
BARB_CHAMFER = 0.5;                      // 45° under the barb's tip: less of its first layer in the air, clear of the groove's floor
LATCH_WIN = 6;

// ladder-to-ladder snap hooks, in the ladder plane, hanging from a ladder's bottom edge
HOOK_Y = [45, 165];                      // row y
HOOK_W = 2.6;                            // beam width (flex direction)
HOOK_DROP = 9;                           // below the joint
HOOK_RELIEF_R = 0.6;                     // the reliefs' round ends (the beam's root)
// free length inside the ladder's own band: 2.2 % in the print plane.  The reliefs' round ends stop 1.35 under the
// grooves, so the three perimeters round them (1.32 wide) stand on the lip: over the bed-side groove they print over
// air, and the groove ceiling's bridge, anchored on them, hangs into the runner's path
HOOK_ROOT = 6.4;
assert(HOOK_ROOT - 0.5 + HOOK_RELIEF_R <= GROOVE_Z[0] - 1.35, "the hook reliefs' perimeters reach over the grooves");
HOOK_BARB = 1.0;
HOOK_NECK = 4;                           // neck of the receiving slot
RIDGE = 2;                               // joint ridge height
RIDGE_W = PANEL_T - 2.4;                 // ridge base width (45° sides)
RIDGE_GAP = HOOK_W + 6;                  // no ridge / notch around a hook

// rear diagonal braces: an X per bay and per row, screwed behind the rear posts of its two
// ladders (M3 × 8 into square nuts).  Four nuts per rear post; a brace uses the 1st and 3rd on its left ladder and
// the 2nd and 4th on its right one, so the two bays sharing a ladder never meet.
BRACE_T = 3;
XBRACE_W = 8;
BRACE_PRELOAD = 0.25;                    // each diagonal is this much shorter than its holes' spacing: taut X
BRACE_SCREW_HOLE = 3.1;                  // in the brace: an M3 screw threads in snugly, no slack
// each nut a DIN 562 M3 square nut in a pocket open to the ladder's top face (as printed), BRACE_NUT_SET behind
// the rear edge, through a plain M3 hole: the screw pulls it onto that in-plane wall.  A 0.1 mm rib in the pocket
// holds the nut in while the ladder stands, until its screw is in (docs/printed-parts-review.md › Fasteners)
BRACE_NUT = [5.5, 1.8];                  // across flats, thickness
BRACE_NUT_CLEAR = 0.2;                   // round it in its pocket
BRACE_NUT_SET = 2.2;                     // the pocket's wall to the rear edge
NUT_RIB = [0.4, 0.4];                    // the rib that holds the nut: width, reach into the pocket (one line;
                                         // 0.2 past the clearance, docs/printed-parts-fdm-review.md, item 4)
function brace_z(k) = k < 0
    ? let (top = line_z(0, 0, PR)) [30, 48, top - 44, top - 26]
    : let (b = line_z(k, 0, PR), h = ROW_HEIGHTS[min(k, len(ROW_HEIGHTS) - 1)]) [b + 28, b + 46, b + h - 47, b + h - 29];

// row cable between neighbouring nodes (6-pin JST PH, PHR-6 plug housing about 14 x 4.5 mm,
// docs/can.md): passes through the tray walls and the ladder.  The window runs from J1/J2's plug
// (JUMPER_W round PWR_NOTCH_Y: the left neighbour's J1 plug sits in it) forward to the fascia: a drawer
// pulled out brings its chain foot to y 12 at the right, so the cable crosses the tray's right side in
// front of it, at y ≤ 9, held by two tie anchors (tray.scad › JUMPER_TIES), and turns back up to J1
// inside the ladder.  SolidCraft, 2026-10-19: the foot and the chain's end landed on it at y 12-26.
JUMPER_W = 17;
JUMPER_Y = [CARRIER_FASCIA + 1, PWR_NOTCH_Y + JUMPER_W / 2 + 1];
JUMPER_Z0 = CARRIER_BOTTOM + CARRIER_STANDOFF;

ROW_Z0 = FRAME_BASE_H;                   // frame Z of row A's front-bottom edge
function row_z(k) = k <= 0 ? ROW_Z0 : row_z(k - 1) + ROW_HEIGHTS[min(k - 1, len(ROW_HEIGHTS) - 1)];

// frame side-plane point of row k's (y, z)
function side_pt(k, y, z) = [FRAME_ROW_Y0 + y * cos(TILT) - z * sin(TILT), row_z(k) + y * sin(TILT) + z * cos(TILT)];
// frame Z, at frame Y = Y, of the line z = d of row k
function line_z(k, d, Y) = row_z(k) + d / cos(TILT) + (Y - FRAME_ROW_Y0) * tan(TILT);
// row y of the point of the line z = d of row k at frame Y = Y
function line_y(k, d, Y) = (Y - FRAME_ROW_Y0 + d * sin(TILT)) / cos(TILT);

// quadrilateral between line (k0, d0) and line (k1, d1), from frame Y = y0 to y1
module band_quad(k0, d0, k1, d1, y0 = PF, y1 = PR)
    polygon([[y0, line_z(k0, d0, y0)], [y1, line_z(k0, d0, y1)], [y1, line_z(k1, d1, y1)], [y0, line_z(k1, d1, y0)]]);

// 2D children drawn in row-k coordinates (x = row y, y = row z) -> frame side plane
module in_row(k) translate([FRAME_ROW_Y0, row_z(k)]) rotate(TILT) children();

// 3D children in row-k coordinates (x = row y, y = row z, z = across the ladder)
module in_row3(k) translate([FRAME_ROW_Y0, row_z(k), 0]) rotate([0, 0, TILT]) children();

// vertical strip of the ladder (frame Y between PF and PR), 2D and 3D
module ladder_strip() translate([PF, -1000]) square([PR - PF, 3000]);
module ladder_strip3() translate([PF, -1000, -1]) cube([PR - PF, 3000, PANEL_T + 2]);
