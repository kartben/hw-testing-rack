// Camera pod — hangs from a bay's ceiling (the bottom of the tray above, or the cap plate) and looks
// straight down at the board: an Arducam Mega 3MP SPI camera in its case (B0434, the 145° LN018 lens) and
// the pod board right behind it (electronics/camera-pod: the PH-8 lead from the bay's own node J6, the
// Mega's 3.3 V and header, four white LEDs along the edge beside the camera), so nothing is soldered.
//
//   -D 'PART="pod"'       the printed pod (dark PETG, opaque): a plate screwed to the ceiling's four
//                         camera inserts on a diagonal (2 × M3×8 from below); under it the Mega's case,
//                         lens down at the lens spot, held square in a frame (front, left and rear walls,
//                         its XH side open) and up against the plate by one printed screw; the frame's
//                         rear wall carried down as the baffle between the LEDs and the lens, and the pod
//                         board's two standoffs behind it: cones, square to the board, widening up to the plate
//   -D 'PART="screw"'     the printed 1/4"-20 screw (dark PETG): down through the plate from its ceiling
//                         face, its head flush in a counterbore, into the case's tripod thread
//   -D 'PART="diffuser"'  clear PETG, matte (its outer face printed on the textured plate): a 1.5 mm window
//                         DIFF_GAP under the LEDs, parallel to the board, on two posts which clamp the board
//                         to its standoffs (2 × PT 2.6×14 through both), open round J2's housing
//   -D 'PART="mega"', "podpcb", "podpcb_parts"   the camera and the board, for the viewer and the renders
//
// Pod frame: origin at the insert square's centre (config/rack.yaml › bay.camera_mount) on the
// ceiling's underside, x and y as the carrier's, the pod below z = 0.  The lens axis is at
// bay.camera_lens; the inserts sit right of the node above and clear of its drag chain, on the cap
// plate's 30 mm grid, so one pod fits every row.  The board: config/rack.yaml › pcb.camera_pod,
// components (LEDs) down, its LED edge (KiCad y = 0) against the baffle, KiCad x = carrier x.  It hangs
// BOARD_DROP lower than flat under the plate and leans BOARD_TILT about its LED edge, its far edge down:
// the LEDs sit low enough to light under the Mega's case and aim at the side the case shades, the lens
// tip's plane (LENS_Z) still under everything that glows, so no LED light reaches the lens (its glass
// faces down, its 145° field stops 17.5° below the horizontal).
// The Mega's case (MEGA_CASE) is Arducam's drawing (the Mega datasheet, Physical Specifications): 34 × 34
// × 16.5 mm, a 1/4"-20 tripod mount centred on its back, so on the lens axis.  PLACEHOLDERS, to measure on
// the first one: the M12 holder and the XH.  The screw's length into the socket (TRIPOD_L, not on the
// drawing) is fitted on the first camera.
// Print: the pod upside down (the ceiling face on the bed), the screw head down, the diffuser's outer face
// down on the textured plate; no supports.
include <../lib/carrier.scad>

PART = "pod";
LENS = CAM_LENS - CAM_CENTER;           // the lens axis in the pod frame
PLATE_T = 3;
P = CAM_MOUNT[2] / 2;
PAD = P + 6;                            // the plate's half-width around the insert square

MEGA_CASE = [34, 34, 16.5];             // the case: x × y × height, its back against the plate
MEGA_HOLDER = [14, 6];                  // the M12 holder under the case: square, height (PLACEHOLDER)
MEGA_OPTIC = [14, 9.5];                 // the LN018 lens: Ø, length out of the holder (10 mm overall)
MEGA_XH = [15, 6, 7];                   // its white XH 6-pin on the case's right side: along y, out, height (PLACEHOLDER)
FIT = 0.3;                              // the frame's clearance round the case, per side
SW = 1.6;                               // the frame's walls
FENCE_H = 5;                            // their height under the plate: they hold the case square

TRIPOD_PITCH = 25.4 / 20;               // the case's tripod thread, 1/4"-20 UNC
TRIPOD_L = 4.5 - TRIPOD_PITCH / 2;      // the screw's thread into it: half a turn under 4.5, which bottomed out
SCREW_D = [6.1, 4.9];                   // the printed thread: crests and roots (nominal 6.35 and 4.98-5.26 inside)
SCREW_HEAD = [14, 1.6];                 // its head: Ø, thickness
SCREW_SLOT = [1.8, 1.0];                // a coin's or a flat screwdriver's slot across it: width, depth
// the head's counterbore in the ceiling face: Ø, depth (0.4 to spare: the floor's first layer over it may sag)
CBORE = [SCREW_HEAD[0] + 0.6, SCREW_HEAD[1] + 0.4];
SCREW_HOLE = 6.9;                       // the thread's hole through the plate's floor under it

POD_GAP = 2;                            // the plate → the pod board's bare back, were it flat
BOARD_DROP = 7;                         // its LED edge that much lower: the LEDs 1.5 mm under the case's face
BOARD_TILT = 22;                        // and turned about that edge, its far edge down: the light leans to the lens side
STANDOFF_D = [7, 14];                   // a standoff cone's diameter: at the board, at the plate
LED_H = 0.8;                            // 2835 LEDs
DIFF_GAP = 3;                           // the LEDs' face → the window
DIFF_T = 1.5;

CASE_Z = -PLATE_T - MEGA_CASE[2];       // the case's lens face
LENS_Z = CASE_Z - MEGA_HOLDER[1] - MEGA_OPTIC[1];   // the lens tip
FENCE = [MEGA_CASE[0] + 2 * FIT + 2 * SW, MEGA_CASE[1] + 2 * FIT + 2 * SW];
BAFFLE_Y = LENS[1] + FENCE[1] / 2;      // the frame's rear wall, its face towards the board
BOARD0 = [LENS[0] - (POD_LEDS[0] + POD_LEDS[len(POD_LEDS) - 1]) / 2,   // KiCad (0, 0): the LEDs centred on
          BAFFLE_Y + 0.5];                                              // the lens, the LED edge at the baffle
FACE_Z = -PLATE_T - POD_GAP - POD_PCB_T - BOARD_DROP;   // the component face (down) at the LED edge
DIFF_Z = -LED_H - DIFF_GAP - DIFF_T;    // the window's outer face, in the board's frame
DIFF = [29, POD_PCB_SIZE[1] - 2];       // the window from the board's left edge and LED edge (stops short of J1)
J2_CUT = [POD_HEADER[0] - 9.5, POD_HEADER[1] - 5, 19, 12];   // J2's Dupont housing passes: x, y, w, d (KiCad)

// the board's frame: KiCad x and y on its component face, z out of its back (up, leaning); in the pod frame
module on_board() translate([BOARD0[0], BOARD0[1], FACE_Z]) rotate([-BOARD_TILT, 0, 0]) children();
function on_board(p) = [BOARD0[0] + p[0], BOARD0[1] + p[1] * cos(BOARD_TILT) + p[2] * sin(BOARD_TILT),
                        FACE_Z - p[1] * sin(BOARD_TILT) + p[2] * cos(BOARD_TILT)];
// where the window's outer face meets the baffle's plane (board frame y): the baffle stops there, as deep
// as the window, no deeper (deeper, it would cut the light that goes under the case)
DIFF_Y0 = (BAFFLE_Y + 0.2 - BOARD0[1] - DIFF_Z * sin(BOARD_TILT)) / cos(BOARD_TILT);
BAFFLE_Z = on_board([0, DIFF_Y0, DIFF_Z])[2];
// a standoff's axis, square to the board, where it meets the plate's underside
function standoff_top(h) = let(p = on_board([h[0], h[1], POD_PCB_T]), s = (-PLATE_T - p[2]) / cos(BOARD_TILT))
    [p[0], p[1] + s * sin(BOARD_TILT)];

module plate_2d() hull() {
    square(2 * PAD, center = true);
    translate(LENS) square(FENCE, center = true);
    translate(BOARD0) square(POD_PCB_SIZE);
    for (h = POD_PCB_HOLES) translate(standoff_top(h)) circle(d = STANDOFF_D[1] + 2);
}

module pod() {
    s = FENCE;
    difference() {
        union() {
            translate([0, 0, -PLATE_T]) linear_extrude(PLATE_T) offset(r = 3) offset(delta = -3) plate_2d();
            translate([LENS[0], LENS[1], 0]) {
                // the frame: its front and left walls, the XH's side open; the rear wall down to the window: the baffle
                translate([-s[0] / 2, -s[1] / 2, -PLATE_T - FENCE_H]) cube([s[0], SW, FENCE_H + EPS]);
                translate([-s[0] / 2, -s[1] / 2, -PLATE_T - FENCE_H]) cube([SW, s[1], FENCE_H + EPS]);
                translate([-s[0] / 2, s[1] / 2 - SW, BAFFLE_Z]) cube([s[0], SW, -PLATE_T - BAFFLE_Z + EPS]);
            }
            // the board's two standoffs: cones on its screws' axes, square to the board, widening up into the plate
            for (h = POD_PCB_HOLES) hull() {
                on_board() translate([h[0], h[1], POD_PCB_T - EPS]) cylinder(d = STANDOFF_D[0], h = EPS);
                translate([standoff_top(h)[0], standoff_top(h)[1], -PLATE_T - EPS]) cylinder(d = STANDOFF_D[1], h = 1);
            }
        }
        // 2 × M3×8 on a diagonal up into the ceiling's inserts (run on past them: tray.scad), heads in
        // counterbores: two screws fix the pod.  No locating rib: the pod prints ceiling face down, so
        // nothing can stand proud of that face, and the two screws already set where it sits and its turn
        for (s = [-1, 1]) translate([s * P, s * P, -PLATE_T - EPS]) {
            cylinder(d = M3_CLEAR, h = PLATE_T + 2 * EPS);
            cylinder(d = 6.2, h = 1.6);
        }
        // the PT 2.6 pilots, 10 mm up each standoff (the screw takes ≈ 8 past the window and the board)
        for (h = POD_PCB_HOLES) on_board() translate([h[0], h[1], POD_PCB_T - EPS]) cylinder(d = 2.1, h = 10);
        // the screw: its head's counterbore in the ceiling face, the hole on through the floor.  The pod prints
        // with that face on the bed, so the floor bridges the counterbore: a slot, then a square, then the round
        // hole, one 0.2 mm layer each, give every layer a bridge held at both ends
        translate([LENS[0], LENS[1], 0]) {
            translate([0, 0, -CBORE[1]]) cylinder(d = CBORE[0], h = CBORE[1] + EPS, $fn = 64);
            intersection() {
                translate([0, 0, -CBORE[1] - 0.2]) cylinder(d = CBORE[0], h = 0.2 + EPS, $fn = 64);
                translate([-CBORE[0] / 2, -SCREW_HOLE / 2, -CBORE[1] - 0.2]) cube([CBORE[0], SCREW_HOLE, 0.2 + EPS]);
            }
            translate([-SCREW_HOLE / 2, -SCREW_HOLE / 2, -CBORE[1] - 0.4]) cube([SCREW_HOLE, SCREW_HOLE, 0.2 + EPS]);
            translate([0, 0, -PLATE_T - EPS]) cylinder(d = SCREW_HOLE, h = PLATE_T, $fn = 48);
        }
    }
}

// the screw's thread, single start, right-handed: its section across the axis has at angle a the radius
// the 60° profile has a / 360 of a pitch along it (crest, flank, root, flank), turned with the height
function thread_r(u) = let(R = SCREW_D[0] / 2, r = SCREW_D[1] / 2, d = R - r,
                           f = d * tan(30) / TRIPOD_PITCH,          // a flank, in pitches
                           c = (1 - 2 * f) * 0.3)                   // the crest's flat (the root gets the rest)
    u < c ? R : u < c + f ? R - d * (u - c) / f : u < 1 - f ? r : r + d * (u - 1 + f) / f;
module thread(h) {
    n = 72;
    linear_extrude(h, twist = -360 * h / TRIPOD_PITCH, slices = ceil(36 * h / TRIPOD_PITCH), convexity = 4)
        polygon([for (i = [0 : n - 1]) let(a = 360 * i / n, r = thread_r(i / n)) [r * cos(a), r * sin(a)]]);
}

// the screw as it prints: its head on the bed, the slot down; through the floor under the counterbore, then
// TRIPOD_L into the case, the tip chamfered to start
module screw() {
    h = SCREW_HEAD[1] + (PLATE_T - CBORE[1]) + TRIPOD_L;
    difference() {
        union() {
            cylinder(d = SCREW_HEAD[0], h = SCREW_HEAD[1], $fn = 64);
            intersection() {
                translate([0, 0, SCREW_HEAD[1] - EPS]) thread(h - SCREW_HEAD[1] + EPS);
                union() {
                    cylinder(d = SCREW_D[0] + 1, h = h - 0.8, $fn = 48);
                    translate([0, 0, h - 0.8 - EPS]) cylinder(d1 = SCREW_D[0] + 0.02, d2 = SCREW_D[0] - 1.6, h = 0.8 + EPS, $fn = 48);
                }
            }
        }
        translate([-SCREW_HEAD[0] / 2 - 1, -SCREW_SLOT[0] / 2, -EPS]) cube([SCREW_HEAD[0] + 2, SCREW_SLOT[0], SCREW_SLOT[1] + EPS]);
    }
}

// the diffuser, in the board's frame: a clear window under the LED edge and the board's middle, parallel to
// the board, on two posts at its holes; its end at the baffle cut square to the carrier, 0.2 mm off it
module diffuser_local() {
    post = LED_H + DIFF_GAP;
    intersection() {
        difference() {
            union() {
                translate([0, -4, DIFF_Z]) cube([DIFF[0], DIFF[1] + 4, DIFF_T]);
                for (h = POD_PCB_HOLES) translate([h[0], h[1], -post - EPS]) cylinder(d = 5.5, h = post + EPS);
            }
            translate([J2_CUT[0], J2_CUT[1], DIFF_Z - EPS]) cube([J2_CUT[2], J2_CUT[3], DIFF_T + 2 * EPS]);
            for (h = POD_PCB_HOLES) translate([h[0], h[1], DIFF_Z - EPS]) {
                cylinder(d = 2.9, h = DIFF_T + post + 2 * EPS);
                cylinder(d = 5.2, h = 1.0);
            }
        }
        rotate([BOARD_TILT, 0, 0]) translate([-50, BAFFLE_Y + 0.2 - BOARD0[1], -50]) cube(100);
    }
}
module diffuser() on_board() diffuser_local();          // in place

// the Mega stand-in: its case, the white XH on its right side, the M12 holder and the lens
module mega() translate([LENS[0], LENS[1], 0]) {
    translate([-MEGA_CASE[0] / 2, -MEGA_CASE[1] / 2, CASE_Z]) cube(MEGA_CASE);
    translate([MEGA_CASE[0] / 2, -MEGA_XH[0] / 2, CASE_Z + (MEGA_CASE[2] - MEGA_XH[2]) / 2]) cube([MEGA_XH[1], MEGA_XH[0], MEGA_XH[2]]);
    translate([-MEGA_HOLDER[0] / 2, -MEGA_HOLDER[0] / 2, CASE_Z - MEGA_HOLDER[1]]) cube([MEGA_HOLDER[0], MEGA_HOLDER[0], MEGA_HOLDER[1] + EPS]);
    translate([0, 0, LENS_Z]) cylinder(d = MEGA_OPTIC[0], h = MEGA_OPTIC[1] + EPS, $fn = 48);
}

// the pod board stand-in (config/rack.yaml › pcb.camera_pod): the board, then J1 and J2's housing (the viewer's
// site/camera.js draws the LEDs and their light)
module podpcb() on_board() difference() {
    linear_extrude(POD_PCB_T) offset(r = 1.5) offset(delta = -1.5) square(POD_PCB_SIZE);
    for (h = POD_PCB_HOLES) translate([h[0], h[1], -1]) cylinder(d = 2.7, h = POD_PCB_T + 2);
}
module podpcb_parts() on_board() {
    translate([31, POD_LEAD_Y - 10, -5.6]) cube([8.65, 20, 5.6]);                           // J1, S8B-PH-SM4-TB
    translate([POD_HEADER[0] - 7.62, POD_HEADER[1] - 2.5, -2.5]) cube([15.24, 5, 2.5]);     // J2's plastic
}
// the Mega cable's Dupont housing on J2 (with the board's KiCad model, the only stand-in left)
module podpcb_dupont() on_board()
    translate([POD_HEADER[0] - 7.62, POD_HEADER[1] - 1.27, -2.5 - 14]) cube([15.24, 2.54, 14]);

if (PART == "pod") rotate([180, 0, 0]) pod();
else if (PART == "screw") screw();
else if (PART == "diffuser") translate([0, 0, -DIFF_Z]) diffuser_local();     // its outer face on the bed
else if (PART == "podpcb") podpcb();
else if (PART == "podpcb_parts") { podpcb_parts(); podpcb_dupont(); }
else if (PART == "podpcb_dupont") podpcb_dupont();
else mega();
