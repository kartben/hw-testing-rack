// Drawer cover (optional): the rear bay closed from above, printed once a bay is validated
// (docs/printed-parts-review.md, finding 17; the drawer-covers study).
//
//   -D 'PART="box4"'   a box over the standing DATA board in its cradle (either board: the DATA ×4 v2's four
//                      headers' Dupont blocks under a notch in the front, so it lifts off with the DUT leads
//                      plugged; a thin skin in front of each v2 port's LED and D1: they show as a soft glow),
//                      vents over the board
//   -D 'PART="led_test"'   a small strip to pick LED_SKIN: four Ø3.5 windows, left to right open, 0.8, 1.2 and
//                      closed (1.6).  Hold it 12 mm in front of a lit port LED, as the cover's front wall is
//
// It hooks over the port wall's front face (lips past the end slots, clear of the plugs' overmolds) and clicks
// into two pockets in the rear wall's inner face with two side-hinged tabs: each a strip of the rear skirt, free
// at one end, run up through a slot in the top to the bed, so it bends in the print plane (1.2 % for its 0.7 mm
// bump).  Lift it by its sides: the bumps let go both ways.  The flat lid over the single DATA port board
// (cover_lid1) is retired with that board (2026-11-01): every bay's board stands.  A standing plug's overmold
// rises 1.2 over the walls' top: a notch over each slot clears it.
// Drawer coordinates (parts/drawer.scad).  Print: top face down, PETG, no supports.
include <../lib/carrier.scad>

PART = "box4";
T = 1.6;                                   // walls
Z0 = DRAWER_WALL_H;                        // the drawer walls' top
PW = DRAWER_PORT_WALL_Y;                   // the port wall's back face; its front face PW − DRAWER_WALL
X0 = 0.3;  X1 = DRAWER_W - 0.3;            // inside the drawer's outline
YF = PW - DRAWER_WALL - 0.1 - T;           // the front lip / the box's front wall: just in front of the port wall
YB = DRAWER_D - 0.3;
PORT_XS = DATA_PORTS;                      // the port wall's slots (lib/carrier.scad), the plugs standing
UHW = USBC_PLUG_CUT[1] / 2 + 1.2;          // the lips stay this far from each slot's axis (the plugs' overmolds)
LIP = 3;                                   // their drop
LIP_SEGS = [[DRAWER_WALL + 0.1, PORT_XS[0] - UHW], [PORT_XS[len(PORT_XS) - 1] + UHW, DRAWER_W - DRAWER_WALL - 0.1]];
// over each slot, through the cover's front (from in front of it to behind the port wall's back face): the
// plug cut's width, up to its top (a standing overmold's top 0.5 under it)
module plug_notches() for (x = PORT_XS)
    translate([x - USBC_PLUG_CUT[1] / 2, YF - 1, Z0 - LIP - 1])
        cube([USBC_PLUG_CUT[1], PW + 1.5 - (YF - 1), PORT_Z + USBC_PLUG_CUT[0] / 2 - (Z0 - LIP - 1)]);
FOOT = [128, 172];                         // the chain foot's lock screw, reached from above

// the detent: COVER_TABS (lib/carrier.scad) — a tab 14 long, the hinge post 2, the skirt's inner face 0.1 off
// the rear wall, the bump 0.7 at the free end, 2.4 tall, low on the skirt
SKIRT = [DRAWER_D - DRAWER_WALL - 0.1 - 1.5, DRAWER_D - DRAWER_WALL - 0.1];   // its y
SKIRT_Z0 = 6;                              // its bottom
SLOT = 0.6;

// the box (box4): over the standing DATA ×4 v2 (config/rack.yaml › pcb.data_port_x4_v2)
TOP4 = 72.5 + 2.4 + 2 + T;                 // the board's top, its cradle's hooks (0.8), 2 mm clear, the top
V2H = DATA_V2_X0;                          // board x → drawer x
// the 2 × 6 headers' left ends (pcb.data_port_x4_v2.header: layout B keeps them while its USB-C move onto the
// drawer's slots), their z round 28.5
HDR_X = [for (x = DATA_V2_HDR_X) V2H + x - 7.62];
HDR_Z = [28.5 - 2.54, 28.5 + 2.54];
SLOT_M = 0.6;                              // round a Dupont block
LEDS = concat([for (x = DATA_V2_HDR_X) [V2H + x - 5.2, 35.5]], [[59.4, 70.1]]);   // VBUS per port (by its header), and D1
// the LEDs are far too bright through an open window (1k from 5 V: ≈ 2.4 mA, docs/bring-up.md): the front wall
// keeps a skin over each, recessed from inside.  0.8 = two 0.4 lines printed upright (one alone can leave a hole)
LED_D = 3.5;
LED_SKIN = 0.8;
LED_TEST = [0, 0.8, 1.2, T];               // led_test's skins, left to right (0 open, T closed)

// one detent: the skirt's strip between the hinge post and the free end, the bump on its back near the free end
module bump(xc) translate([xc + 3, SKIRT[1], SKIRT_Z0 + 1]) rotate([90, 0, 90]) linear_extrude(5)
    polygon([[-EPS, 0], [COVER_BUMP, COVER_BUMP], [COVER_BUMP, COVER_BUMP + 1], [-EPS, 2 * COVER_BUMP + 1]]);
module tab(xc, top) {
    translate([xc - 8, SKIRT[0], SKIRT_Z0]) cube([16, SKIRT[1] - SKIRT[0], top - SKIRT_Z0]);
    bump(xc);
}
// what frees it: a slit at its free end through the skirt and the top over it, and the top round its other sides
module tab_cuts(xc, top, plate_z0) {
    translate([xc + 8, SKIRT[0] - 1, SKIRT_Z0 - 1]) cube([SLOT, SKIRT[1] - SKIRT[0] + 2, top + 2]);
    translate([xc - 6, SKIRT[0] - SLOT, plate_z0 - EPS]) difference() {
        cube([14 + SLOT, SKIRT[1] - SKIRT[0] + 2 * SLOT, top - plate_z0 + 1]);
        translate([0, SLOT, -1]) cube([14, SKIRT[1] - SKIRT[0], top + 2]);
    }
}

module lips() for (s = LIP_SEGS) translate([s[0], YF, Z0 - LIP]) cube([s[1] - s[0], T, LIP + EPS]);

module box4() difference() {
    union() {
        // the shell: front wall in front of the port wall, sides on the drawer's side walls, the rear skirt inside
        // the rear wall, the top
        difference() {
            translate([X0, YF, Z0]) cube([X1 - X0, SKIRT[1] - YF, TOP4 - Z0]);
            translate([X0 + T, YF + T, Z0 - EPS]) cube([X1 - X0 - 2 * T, SKIRT[0] - YF - T, TOP4 - T - Z0 + EPS]);
        }
        // (the skirt between the drawer's side walls, 0.1 off them)
        translate([DRAWER_WALL + 0.1, SKIRT[0], SKIRT_Z0])
            cube([DRAWER_W - 2 * DRAWER_WALL - 0.2, SKIRT[1] - SKIRT[0], Z0 - SKIRT_Z0 + EPS]);
        for (x = COVER_TABS) bump(x);
        // on the rear wall's top, a ledge (45° under it, as printed)
        translate([X0, SKIRT[1] - EPS, Z0]) rotate([90, 0, 90]) linear_extrude(X1 - X0)
            polygon([[0, 0], [YB - SKIRT[1] + EPS, 0], [YB - SKIRT[1] + EPS, T], [0, T + YB - SKIRT[1]]]);
        lips();
        // on the port wall's top between the U's, a ledge (45° under it)
        for (s = LIP_SEGS) translate([s[0], YF + T - EPS, Z0]) rotate([90, 0, 90]) linear_extrude(s[1] - s[0])
            polygon([[0, 0], [PW - (YF + T), 0], [PW - (YF + T), T], [0, T + PW - (YF + T)]]);
    }
    for (x = COVER_TABS) {
        tab_cuts(x, TOP4, TOP4 - T);
        translate([x - 6, SKIRT[1] - EPS, Z0 - 1]) cube([14 + SLOT, YB - SKIRT[1] + 1, 2 * T + 4]);   // the ledge off the tab
    }
    // the headers' Dupont blocks: one notch open at the bottom, so the box lifts off with the DUT leads plugged
    translate([HDR_X[0] - SLOT_M, YF - EPS, Z0 - LIP - 1]) cube([HDR_X[3] - HDR_X[0] + 15.24 + 2 * SLOT_M, T + 2 * EPS, HDR_Z[1] + SLOT_M - (Z0 - LIP - 1)]);
    for (l = LEDS) translate([l[0], YF + LED_SKIN, l[1]]) rotate([-90, 0, 0]) cylinder(d = LED_D, h = T - LED_SKIN + EPS);
    plug_notches();
    for (x = [20 : 10 : 100]) translate([x - 1.25, 175, TOP4 - T - 1]) cube([2.5, 25, T + 2]);   // vents over the board
    translate([FOOT[0], FOOT[1], TOP4 - T - 1]) cylinder(d = 7, h = T + 2);
}

// flat, its front face (the skins) on the bed
module led_test() difference() {
    cube([8 * len(LED_TEST) + 4, 10, T]);
    for (i = [0 : len(LED_TEST) - 1]) if (LED_TEST[i] < T)
        translate([6 + 8 * i, 5, LED_TEST[i] > 0 ? LED_TEST[i] : -EPS]) cylinder(d = LED_D, h = T + 1);
}

if (PART == "box4") rotate([180, 0, 0]) box4();
else if (PART == "box4_in_place") box4();
else if (PART == "led_test") led_test();
