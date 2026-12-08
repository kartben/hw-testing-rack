// The drag chain for the drawer cable: a printed 7×7 mm chain lying flat in the plenum, and its two ends.
//
//   -D 'PART="anchor"'  fixed end: a block on the tray's two M3 insert bosses, the chain's first joint built in
//   -D 'PART="foot"'    moving end: a tongue in the drawer's groove, the chain's last joint built in
//   -D 'PART="link"'    one link (8 per drawer)
//   -D 'PART="bar"'     its removable bar (one per link): slide it out to lay the cable in
//
// The links' female ends point to the anchor.  The anchor ends in a male stub, the foot in a female socket,
// each with its last plates as two 13 mm tongues that flex as the pins snap in: pinch the anchor's tongues
// together and slide the first link's female end over them; push the last link's male end between the
// foot's tongues.  Do both at the bench, then fit the anchor and the foot.
// Print in PETG, no supports: the anchor and the foot standing on their front end, the link on its fixed bar.
include <../lib/carrier.scad>

PART = "foot";
// How a link closes on the U's outside (PART = "link"); the test links set it (tools/build.py):
//   "bar"    a bar that slides into two pockets from the outside (PART = "bar")
//   "hinge"  a bar printed in place on a film hinge, HINGE_T thick (2 or 3 layers), along the lower plate's outer
//            edge: lift its free end with a fingernail, lay the lead in, push it shut.  A tooth on the free end,
//            TOOTH deep into the channel: about 20° open, its corner overlaps the upper plate's face by 0.10 mm
//            (TOOTH 0.9, HINGE_T 0.4) to 0.17 mm (1.2, 0.6), and that snag is all that holds it shut
//   "slot"   a lip off each plate, SLOT_W apart: press the lead's wires (24 AWG, Ø 1.4) in through the slot, one by one
CLOSE = "bar";
HINGE_T = 0.4;
TOOTH = 0.9;
SLOT_W = 1.2;
MARKS = 0;                            // dots on the fixed bar, to tell the test links apart
TONGUE = [6, 10];                     // X × Y of the foot's tongue in the drawer's groove
TONGUE_H = 2.1;                       // the groove is 2.3 deep
PILOT = PT_PILOT;                     // a PT 2.3 × 8 thread-forming screw's pilot

// ------------------------------------------------------------------ joint
// Link frame: chain axis X, pins vertical (Z), a side plate of (outer − inner) / 2 at the bottom and at
// the top.  At a joint the plates overlap at half thickness: the pin on the inner half of one link snaps
// into the outer half of the next.
LINK_P = CHAIN_PITCH;
LINK_R = CHAIN_H / 2;                             // rounded plate ends around the pins
LINK_T = (CHAIN_W - CHAIN_INNER[1]) / 2;          // side plate
LINK_B = (CHAIN_H - CHAIN_INNER[0]) / 2;          // bar
LINK_C = 0.3;                                     // joint clearance
LINK_MID = [LINK_R + LINK_C, LINK_P - LINK_R - LINK_C];   // x span of the full-thickness middle
POCKET = 1;                                       // bar pocket depth in each plate
PIN_HOLE = 2.9;
module pin() translate([0, 0, 0.1]) cylinder(d1 = 2.2, d2 = 2.6, h = LINK_T / 2 - 0.1 + EPS);   // on a bottom plate, tip down

// The ends' joint, origin on the pivot, the chain going +y, z up from the chain's underside: full plates
// and the U's outer wall from `y0` to the root, END_FREE behind the pivot, then two tongues of half a plate.
// `side`: the U's outside (−1: −x, the anchor; +1: +x, the foot); the tongues keep 0.4 off what stands there.
// "male": the tongues are the inner halves and carry the pins (the anchor); "female": the outer halves,
// with the pin holes and a lead-in on the tip (the foot).
END_FREE = 13;
module end_tongue_2d(side) union() {
    circle(r = LINK_R);
    translate([side < 0 ? -LINK_R + 0.4 : -LINK_R, -END_FREE - LINK_T / 2 - EPS])
        square([2 * LINK_R - 0.4, END_FREE + LINK_T / 2 + EPS]);
}
module end_plate(kind, side, y0) {          // the bottom one; the top one is its mirror
    f = kind == "female";
    // the full plate to the root, its other half tapering off at 45° into the tongue
    rotate([90, 0, 90]) translate([0, 0, -LINK_R]) linear_extrude(2 * LINK_R)
        polygon(f ? [[y0, 0], [-END_FREE, 0], [-END_FREE, LINK_T / 2], [-END_FREE - LINK_T / 2, LINK_T], [y0, LINK_T]]
                  : [[y0, 0], [-END_FREE - LINK_T / 2, 0], [-END_FREE, LINK_T / 2], [-END_FREE, LINK_T], [y0, LINK_T]]);
    difference() {
        translate([0, 0, f ? 0 : LINK_T / 2]) linear_extrude(LINK_T / 2) end_tongue_2d(side);
        if (f) {
            translate([0, 0, -EPS]) cylinder(d = PIN_HOLE, h = LINK_T / 2 + 2 * EPS);
            // the lead-in: the tip's inner edge at 45°, nearly through, where the link's pins ride on
            translate([0, 0, LINK_T / 2]) rotate_extrude(angle = 180)
                polygon([[LINK_R - 1.45, EPS], [LINK_R + 1, EPS], [LINK_R + 1, -2.45]]);
        }
    }
    if (!f) pin();
}
module end_joint(kind, side, y0) {
    end_plate(kind, side, y0);
    translate([0, 0, CHAIN_W]) mirror([0, 0, 1]) end_plate(kind, side, y0);
    translate([side < 0 ? -LINK_R : LINK_R - LINK_B, y0, 0]) cube([LINK_B, -END_FREE - y0, CHAIN_W]);
}
// a hole across the print's Z, its top cut at 45° and flat at d / 2
module tdrop(d, h) linear_extrude(h) intersection() {
    hull() { circle(d = d); translate([0, d / 2 * sqrt(2)]) circle(d = 0.01); }
    translate([-d, -d]) square([2 * d, 1.5 * d]);
}

// ------------------------------------------------------------------ anchor
// Anchor coordinates: origin on the fixed run's axis at y = CHAIN_FIXED[1], on top of the tray's insert
// bosses.  The block stands outside the fixed run, its inner face on the run's outer face, its underside
// 3 mm over the tray's floor, the bosses standing 2 mm up into two pockets in it; the M3 × 8 heads sit in
// counterbores with 3 mm under them.  Along its inner face a channel runs from its front end to the stub,
// whose pins are the chain's first pivot, CHAIN_END_LENGTH behind CHAIN_FIXED.  The lead goes in at the front.
ANCHOR_BASE = CARRIER_BOTTOM + 3;
module anchor() {
    o = [CHAIN_FIXED_RUN_X, CHAIN_FIXED[1], ANCHOR_Z0];
    top = CHAIN_Z + CHAIN_W / 2;
    pivot = [CHAIN_FIXED_RUN_X, CHAIN_FIXED[1] + CHAIN_END_LENGTH, CHAIN_Z - CHAIN_W / 2];
    difference() {
        union() {
            translate([ANCHOR_X1 - ANCHOR[0], ANCHOR_Y0, ANCHOR_BASE] - o) cube([ANCHOR[0], ANCHOR[1], top - ANCHOR_BASE]);
            translate(pivot - o) end_joint("male", -1, ANCHOR_Y0 - pivot[1]);
        }
        for (b = ANCHOR_BOSSES) translate(concat(b, [ANCHOR_Z0]) - o) {
            translate([0, 0, ANCHOR_BASE - ANCHOR_Z0 - EPS]) tdrop(7.5 + 0.4, ANCHOR_Z0 - ANCHOR_BASE + EPS);
            translate([0, 0, -EPS]) cylinder(d = M3_CLEAR, h = top - ANCHOR_Z0 + 2 * EPS);
            translate([0, 0, 3]) tdrop(M3_HEAD[0] + 0.4, top - ANCHOR_Z0);
        }
    }
}

// ------------------------------------------------------------------ foot
// Foot coordinates: origin on the moving run's axis, at the chain's mouth (y), on the drawer's underside
// (z = CARRIER_PLENUM in the tray).  The tongue sits LOCK behind the mouth in the drawer's groove, its lock
// screw going in from the drawer's rear bay.  A block under the drawer joins it to the channel along the
// moving run and to a fin outside it, 1 mm over the tray's rail; it keeps 0.8 mm over the socket's top
// tongue, which bends up as the pins go in.  The socket's holes are the chain's last pivot, CHAIN_END_LENGTH
// behind the mouth.  The lead leaves the mouth forwards and curls back, left of the block, into the rear
// bay's cable window.
LOCK = CHAIN_FOOT_Y - CHAIN_MOVING_Y;
FIN_X = [CHAIN_H / 2, CARRIER_W - (DRAWER_X0 + 4) - CHAIN_MOVING_X - 1];
FIN_Y = [0, LOCK + TONGUE[1] / 2];
FIN_Z0 = CARRIER_BOTTOM + 4 - CARRIER_PLENUM;           // 1 mm above the tray's chain rails
TOP_Z = CHAIN_Z + CHAIN_W / 2 - CARRIER_PLENUM;         // the chain's top
module foot() {
    pivot = [0, CHAIN_END_LENGTH, CHAIN_Z - CHAIN_W / 2 - CARRIER_PLENUM];
    root = CHAIN_END_LENGTH - END_FREE;
    difference() {
        union() {
            // the tongue, its +x edge chamfered and its front at 45°
            intersection() {
                translate([0, LOCK - TONGUE[1] / 2, 0]) rotate([90, 0, 0]) mirror([0, 0, 1]) linear_extrude(TONGUE[1])
                    polygon([[-TONGUE[0] / 2, 0], [TONGUE[0] / 2, 0], [TONGUE[0] / 2 - TONGUE_H, TONGUE_H], [-TONGUE[0] / 2, TONGUE_H]]);
                y = LOCK - TONGUE[1] / 2;
                rotate([90, 0, 90]) translate([0, 0, -TONGUE[0]]) linear_extrude(2 * TONGUE[0])
                    polygon([[y, -EPS], [y + TONGUE[1] + 1, -EPS], [y + TONGUE[1] + 1, TONGUE_H + 1], [y + TONGUE_H + 1, TONGUE_H + 1]]);
            }
            difference() {
                translate([-TONGUE[0] / 2, FIN_Y[0], TOP_Z - EPS]) cube([FIN_X[1] + TONGUE[0] / 2, FIN_Y[1] - FIN_Y[0], EPS - TOP_Z]);
                translate([-LINK_R - 1, root - 1, TOP_Z - 1]) cube([FIN_X[0] + LINK_R + 1, FIN_Y[1] - root + 2, 1.8]);
            }
            translate([FIN_X[0], FIN_Y[0], FIN_Z0]) cube([FIN_X[1] - FIN_X[0], FIN_Y[1] - FIN_Y[0], -FIN_Z0]);
            translate(pivot) end_joint("female", 1, -CHAIN_END_LENGTH);
        }
        // lock screw (PT 2.3 × 8, down from the drawer's rear bay)
        translate([0, LOCK, TONGUE_H - 7.5]) cylinder(d = PILOT, h = 8.5);
    }
}

// ------------------------------------------------------------------ link
// Lying as in the rack.  One bar belongs to the link; the other slides into two pockets from the outside
// (PART = "bar").  No bend stops: in the plenum the two runs and the rails hold the U.
module link_plate_2d(half) {      // "outer": female end + middle, "inner": middle + male end
    hull() {
        translate([LINK_MID[0], -LINK_R]) square([LINK_MID[1] - LINK_MID[0], 2 * LINK_R]);
        translate([half == "outer" ? 0 : LINK_P, 0]) circle(r = LINK_R);
    }
}
module link_plate() {             // bottom plate, z = 0 .. LINK_T
    difference() {
        union() {
            linear_extrude(LINK_T / 2) link_plate_2d("outer");
            translate([0, 0, LINK_T / 2]) linear_extrude(LINK_T / 2) link_plate_2d("inner");
            translate([LINK_P, 0, 0]) pin();
        }
        translate([0, 0, -EPS]) cylinder(d = PIN_HOLE, h = LINK_T / 2 + 2 * EPS);                 // the previous link's pin
        if (CLOSE == "bar")
            translate([LINK_MID[0] - EPS, LINK_R - LINK_B - 0.15, LINK_T - POCKET]) cube([LINK_MID[1] - LINK_MID[0] + 2 * EPS, LINK_B + 0.15 + EPS, POCKET + EPS]);
    }
}
// The hinged bar and the lips run from the middle over the male end, where the inner faces are this link's own
// plates; the U's outside opens as the chain bends, so they keep clear of the next link.
CLOSE_X = [LINK_MID[0], LINK_P - 1];
HINGE_SLOT = 0.6;                     // between the bar's root and the lower plate, over the hinge
HINGE_GAP = 0.3;                      // between its free end and the upper plate
NAIL = 1;                             // the free end's outer corner, at 45°: a fingernail goes in there
// Profiles across the outer side, (y, z): y outwards, z from the lower plate's underside
module hinge_bar_2d() {
    y0 = LINK_R - LINK_B;
    zA = LINK_T;
    zE = CHAIN_W - LINK_T - HINGE_GAP;
    translate([LINK_R - HINGE_T, zA - EPS]) square([HINGE_T, HINGE_SLOT + 2 * EPS]);
    polygon([[y0, zA + HINGE_SLOT], [LINK_R, zA + HINGE_SLOT], [LINK_R, zE - NAIL], [LINK_R - NAIL, zE],
             [y0 - TOOTH, zE], [y0 - TOOTH, zE - 0.8], [y0, zE - 0.8]]);
}
module slot_lips_2d() {
    y0 = LINK_R - LINK_B;
    zs = (CHAIN_W - SLOT_W) / 2;      // the lower lip's edge
    for (m = [0, 1]) translate([0, m * CHAIN_W]) scale([1, 1 - 2 * m])
        polygon([[y0, LINK_T - EPS], [LINK_R, LINK_T - EPS], [LINK_R, zs - 0.5], [LINK_R - 0.5, zs], [y0, zs]]);
}
module link() {
    difference() {
        union() {
            link_plate();
            translate([0, 0, CHAIN_W]) mirror([0, 0, 1]) link_plate();
            translate([LINK_MID[0], -LINK_R, LINK_T - EPS]) cube([LINK_MID[1] - LINK_MID[0], LINK_B, CHAIN_W - 2 * LINK_T + 2 * EPS]);
            if (CLOSE != "bar")
                translate([CLOSE_X[0], 0, 0]) rotate([90, 0, 90]) linear_extrude(CLOSE_X[1] - CLOSE_X[0])
                    if (CLOSE == "hinge") hinge_bar_2d(); else slot_lips_2d();
        }
        // the marks: dots in the fixed bar's outer face
        if (MARKS > 0) for (k = [0 : MARKS - 1]) translate([(LINK_MID[0] + LINK_MID[1]) / 2, -LINK_R - EPS, CHAIN_W / 2 + (k - (MARKS - 1) / 2) * 2.4])
            rotate([-90, 0, 0]) cylinder(d = 1.4, h = 0.5);
    }
}
module bar() cube([LINK_MID[1] - LINK_MID[0] - 0.2, CHAIN_INNER[1] + 2 * POCKET - 0.1, LINK_B]);

if (PART == "foot") rotate([90, 0, 0]) foot();
else if (PART == "anchor") rotate([90, 0, 0]) anchor();
else if (PART == "bar") bar();
else if (CLOSE == "bar") rotate([90, 0, 0]) link();       // on its fixed bar
else rotate([-90, 0, 0]) link();                          // on its outer side: the hinged bar or the lips flat on the bed
