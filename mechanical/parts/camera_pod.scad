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
//                         board's two standoffs behind it
//   -D 'PART="screw"'     the printed 1/4"-20 screw (dark PETG): down through the plate from its ceiling
//                         face, its head flush in a counterbore, into the case's tripod thread
//   -D 'PART="diffuser"'  white PETG: a 1 mm floor DIFF_GAP under the LEDs on two posts, which clamp the
//                         board to its standoffs (2 × PT 2.6×14 through both), open round J2's housing
//   -D 'PART="mega"', "podpcb", "podpcb_parts"   the camera and the board, for the viewer and the renders
//
// Pod frame: origin at the insert square's centre (config/rack.yaml › bay.camera_mount) on the
// ceiling's underside, x and y as the carrier's, the pod below z = 0.  The lens axis is at
// bay.camera_lens; the inserts sit right of the node above and clear of its drag chain, on the cap
// plate's 30 mm grid, so one pod fits every row.  The board: config/rack.yaml › pcb.camera_pod,
// components (LEDs) down, its LED edge (KiCad y = 0) against the baffle, KiCad x = carrier x.
// The Mega's case (MEGA_CASE) is Arducam's drawing (the Mega datasheet, Physical Specifications): 34 × 34
// × 16.5 mm, a 1/4"-20 tripod mount centred on its back, so on the lens axis.  PLACEHOLDERS, to measure on
// the first one: the tripod socket's depth (TRIPOD_L, not on the drawing), the M12 holder and the XH.
// Print: the pod upside down (the ceiling face on the bed), the screw head down, the diffuser floor down;
// no supports.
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
TRIPOD_L = 4.5;                         // the screw's thread into it (PLACEHOLDER: the socket's depth)
SCREW_D = [6.1, 4.9];                   // the printed thread: crests and roots (nominal 6.35 and 4.98-5.26 inside)
SCREW_HEAD = [14, 1.6];                 // its head: Ø, thickness
SCREW_SLOT = [1.8, 1.0];                // a coin's or a flat screwdriver's slot across it: width, depth
// the head's counterbore in the ceiling face: Ø, depth (0.4 to spare: the floor's first layer over it may sag)
CBORE = [SCREW_HEAD[0] + 0.6, SCREW_HEAD[1] + 0.4];
SCREW_HOLE = 6.9;                       // the thread's hole through the plate's floor under it

POD_GAP = 2;                            // the plate → the pod board's bare back
LED_H = 0.8;                            // 2835 LEDs
DIFF_GAP = 7;                           // the LEDs' face → the diffuser (5–10 mm)
DIFF_T = 1;

CASE_Z = -PLATE_T - MEGA_CASE[2];       // the case's lens face
LENS_Z = CASE_Z - MEGA_HOLDER[1] - MEGA_OPTIC[1];   // the lens tip
FENCE = [MEGA_CASE[0] + 2 * FIT + 2 * SW, MEGA_CASE[1] + 2 * FIT + 2 * SW];
BOARD0 = [LENS[0] - (POD_LEDS[0] + POD_LEDS[len(POD_LEDS) - 1]) / 2,   // KiCad (0, 0): the LEDs centred on
          LENS[1] + FENCE[1] / 2 + 0.5];                                // the lens, the LED edge at the baffle
PCB_Z = -PLATE_T - POD_GAP;             // the board's back
FACE_Z = PCB_Z - POD_PCB_T;             // its component face (down)
DIFF_Z = FACE_Z - LED_H - DIFF_GAP;     // the diffuser floor's top face
BAFFLE_Z = DIFF_Z - DIFF_T - 2;         // the baffle's bottom, below the diffuser
DIFF = [29, POD_PCB_SIZE[1] - 2];       // the diffuser floor from the board's left edge and LED edge (stops short of J1)
J2_CUT = [POD_HEADER[0] - 9.5, POD_HEADER[1] - 5, 19, 12];   // J2's Dupont housing passes: x, y, w, d (KiCad)

function board(k) = BOARD0 + k;         // KiCad → pod frame (components down, x and y as the carrier's)

module plate_2d() hull() {
    square(2 * PAD, center = true);
    translate(LENS) square(FENCE, center = true);
    translate(BOARD0) square(POD_PCB_SIZE);
}

module pod() {
    s = FENCE;
    difference() {
        union() {
            translate([0, 0, -PLATE_T]) linear_extrude(PLATE_T) offset(r = 3) offset(delta = -3) plate_2d();
            translate([LENS[0], LENS[1], 0]) {
                // the frame: its front and left walls, the XH's side open; the rear wall down past the diffuser: the baffle
                translate([-s[0] / 2, -s[1] / 2, -PLATE_T - FENCE_H]) cube([s[0], SW, FENCE_H + EPS]);
                translate([-s[0] / 2, -s[1] / 2, -PLATE_T - FENCE_H]) cube([SW, s[1], FENCE_H + EPS]);
                translate([-s[0] / 2, s[1] / 2 - SW, BAFFLE_Z]) cube([s[0], SW, -PLATE_T - BAFFLE_Z + EPS]);
            }
            for (h = POD_PCB_HOLES) translate([board(h)[0], board(h)[1], PCB_Z]) cylinder(d = 6, h = POD_GAP + EPS);
        }
        // 2 × M3×8 on a diagonal up into the ceiling's inserts (run on past them: tray.scad), heads in
        // counterbores: two screws fix the pod.  No locating rib: the pod prints ceiling face down, so
        // nothing can stand proud of that face, and the two screws already set where it sits and its turn
        for (s = [-1, 1]) translate([s * P, s * P, -PLATE_T - EPS]) {
            cylinder(d = M3_CLEAR, h = PLATE_T + 2 * EPS);
            cylinder(d = 6.2, h = 1.6);
        }
        for (h = POD_PCB_HOLES) translate([board(h)[0], board(h)[1], PCB_Z - EPS]) cylinder(d = 2.1, h = POD_GAP + PLATE_T - 0.8);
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

// the diffuser: a 1 mm floor under the LED edge and the board's middle, on two posts at the board's holes
module diffuser() {
    post = FACE_Z - DIFF_Z;
    difference() {
        union() {
            translate([BOARD0[0], BOARD0[1] - 0.5, DIFF_Z - DIFF_T]) cube([DIFF[0], DIFF[1] + 0.5, DIFF_T]);
            for (h = POD_PCB_HOLES) translate([board(h)[0], board(h)[1], DIFF_Z - EPS]) cylinder(d = 5.5, h = post + EPS);
        }
        translate([board([J2_CUT[0], J2_CUT[1]])[0], board([J2_CUT[0], J2_CUT[1]])[1], DIFF_Z - DIFF_T - EPS])
            cube([J2_CUT[2], J2_CUT[3], DIFF_T + 2 * EPS]);
        for (h = POD_PCB_HOLES) translate([board(h)[0], board(h)[1], DIFF_Z - DIFF_T - EPS]) {
            cylinder(d = 2.9, h = post + DIFF_T + 2 * EPS);
            cylinder(d = 5.2, h = 1.0);
        }
    }
}

// the Mega stand-in: its case, the white XH on its right side, the M12 holder and the lens
module mega() translate([LENS[0], LENS[1], 0]) {
    translate([-MEGA_CASE[0] / 2, -MEGA_CASE[1] / 2, CASE_Z]) cube(MEGA_CASE);
    translate([MEGA_CASE[0] / 2, -MEGA_XH[0] / 2, CASE_Z + (MEGA_CASE[2] - MEGA_XH[2]) / 2]) cube([MEGA_XH[1], MEGA_XH[0], MEGA_XH[2]]);
    translate([-MEGA_HOLDER[0] / 2, -MEGA_HOLDER[0] / 2, CASE_Z - MEGA_HOLDER[1]]) cube([MEGA_HOLDER[0], MEGA_HOLDER[0], MEGA_HOLDER[1] + EPS]);
    translate([0, 0, LENS_Z]) cylinder(d = MEGA_OPTIC[0], h = MEGA_OPTIC[1] + EPS, $fn = 48);
}

// the pod board stand-in (config/rack.yaml › pcb.camera_pod): the board, then J1 and J2's housing (the viewer's
// site/camera.js draws the LEDs and their light)
module podpcb() translate([BOARD0[0], BOARD0[1], FACE_Z]) difference() {
    linear_extrude(POD_PCB_T) offset(r = 1.5) offset(delta = -1.5) square(POD_PCB_SIZE);
    for (h = POD_PCB_HOLES) translate([h[0], h[1], -1]) cylinder(d = 2.7, h = POD_PCB_T + 2);
}
module podpcb_parts() translate([BOARD0[0], BOARD0[1], FACE_Z]) {
    translate([31, POD_LEAD_Y - 10, -5.6]) cube([8.65, 20, 5.6]);                           // J1, S8B-PH-SM4-TB
    translate([POD_HEADER[0] - 7.62, POD_HEADER[1] - 2.5, -2.5]) cube([15.24, 5, 2.5]);     // J2's plastic
}
// the Mega cable's Dupont housing on J2 (with the board's KiCad model, the only stand-in left)
module podpcb_dupont() translate([BOARD0[0], BOARD0[1], FACE_Z])
    translate([POD_HEADER[0] - 7.62, POD_HEADER[1] - 1.27, -2.5 - 14]) cube([15.24, 2.54, 14]);

if (PART == "pod") rotate([180, 0, 0]) pod();
else if (PART == "screw") screw();
else if (PART == "diffuser") diffuser();
else if (PART == "podpcb") podpcb();
else if (PART == "podpcb_parts") { podpcb_parts(); podpcb_dupont(); }
else if (PART == "podpcb_dupont") podpcb_dupont();
else mega();
