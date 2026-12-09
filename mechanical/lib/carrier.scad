// Geometry shared by the tray, drawer, plates, chain parts and the assembly.
// All positions are in CARRIER coordinates (origin = front-left-bottom of one
// bay's tray, X right, Y towards the back, Z up) unless stated otherwise.
include <common.scad>

WALL = CARRIER_WALL;
BOSS_D = 7.5;

// ---------------------------------------------------------------- bay node PCB
// KiCad coordinates on the node (y = 0 at the REAR edge) → carrier XY.
function node_xy(k) = [NODE_X0 + k[0], NODE_FRONT_Y + (NODE_SIZE[1] - k[1])];
NODE_REAR_Y = NODE_FRONT_Y + NODE_SIZE[1];
PWR_NOTCH_Y = node_xy([0, NODE_PWR_Y])[1];        // row cable (JST PH 6) between neighbouring nodes
NODE_RESET = [7.5, 21.5];                          // SW1 RESET, TS-1187A (KiCad, electronics/bay-node/design.py)
NODE_BOOT = [15.5, 21.5];                          // SW2 BOOT, beside it
NODE_C1 = [6, 58.4, 8.3, 10];                      // C1, the 100 µF bulk electrolytic (CP_Elec_8x10): KiCad centre, its
                                                   // base's side, its height over the board: the node's tallest part

// Opening for a USB-C plug's overmold.  The USB-IF reference overmold is at most 12.35 × 6.5 mm, its corners
// R 2 or rounder: this one clears it by 0.525 mm or more all round, flat with r 1.5 corners (the USB-C stadium
// of the same size left an R 2 overmold's corners 0.04).  A receptacle behind a wall's outer face needs it, not
// a shell-sized cut, or the overmold stops on the wall before the plug seats.  Width, height; corner radius.
USBC_PLUG_CUT = [13.4, 7.8];
USBC_PLUG_R = 1.5;
module usbc_plug_cut(h)         // centred on the plug axis, extruded along +Z
    hull() for (sx = [-1, 1], sy = [-1, 1])
        translate([sx * (USBC_PLUG_CUT[0] / 2 - USBC_PLUG_R), sy * (USBC_PLUG_CUT[1] / 2 - USBC_PLUG_R), 0]) cylinder(r = USBC_PLUG_R, h = h);

// front wall of the tray: PC/classic USB-C port, status LED window, SERVICE switch.  The node's
// USB-C receptacle (J3, GCT USB4105) has its face 0.275 mm proud of the PCB edge, i.e. 2.7 mm
// behind the fascia's outer face: the plug's overmold has to enter the fascia.
module fascia_cutouts() {
    // [kicad_x, width, height, z above PCB top]
    cuts = [
        [NODE_FRONT[0], 0, 0, 1.6, "usbc"],         // PC / classic USB-C (usbc_plug_cut)
        [NODE_FRONT[1], 3.2, 3.2, 0.7, "round"],   // status LED window
        [NODE_FRONT[2], 7.4, 3.0, 1.4, "rect"],    // SERVICE switch
    ];
    for (c = cuts) {
        x = NODE_X0 + c[0];
        z = NODE_PCB_TOP + c[3];
        translate([x, -EPS, z]) rotate([-90, 0, 0]) {
            if (c[4] == "usbc") usbc_plug_cut(CARRIER_FASCIA + 2);
            else if (c[4] == "round") cylinder(d = c[1], h = CARRIER_FASCIA + 2);
            else translate([-c[1] / 2, -c[2] / 2, 0]) cube([c[1], c[2], CARRIER_FASCIA + 2]);
        }
    }
}

// ---------------------------------------------------------------- drawer & guides
DRAWER_Y0 = 0;                                     // closed drawer front face
DRAWER_INNER_W = DRAWER_W - 2 * DRAWER_WALL;
DRAWER_PORT_WALL_Y = DRAWER_D - DRAWER_REAR_BAY;   // inner wall carrying the USB-C ports (drawer coords)
GUIDE_Y0 = DRAWER_FRONT_T + 1;
GUIDE_LIP_Z = DRAWER_FLANGE[1] + 0.4;              // lip underside above the ledge
GUIDE_LIP_T = 2.0;
GUIDE_WALL_T = DRAWER_X0 - DRAWER_FLANGE[0] - 0.5;  // solid wall of the C-channel (inner face 0.5 from the flange)
// The guide lips' screws (the drawer's end stop, a sled bay's locks): PT 2.3 × 8 pan head (or M2.3 × 8
// self-tapping), [shank, the largest head, pilot, the lip's clearance hole].  Its axis keeps a Ø4.5 head
// 0.35 mm off the drawer's (sled's, block's) wall, the shank 1.6 mm into the flange path; the guide wall
// is relieved round the shank (tray.scad).  SolidCraft, 2026-10-19: a PT 2.6's Ø5 head at the old x 6.3
// overlapped the wall by 0.8 mm.
LIP_SCREW = [2.3, 4.5, 1.9, 2.6];
STOP_PIN_X = DRAWER_X0 - LIP_SCREW[1] / 2 - 0.35;  // 5.4
FLANGE_Y = [DRAWER_D - 26, DRAWER_D - 6];          // rear flange segment (drawer coords)
// A bay holds a drawer, or a sled and a port block (config/rack.yaml › population › mount): the drawer
// cut 1 mm in front of its port wall.  The sled (its front) slides on the same ledges with no chain;
// the block (its rear bay, the DATA port) is locked by two PT 2.3 × 8 through the guide lips into the
// ledges, at BLOCK_LOCK_Y; a fixed bay's sled takes two more at SLED_LOCK_Y.
SPLIT = DRAWER_D - DRAWER_REAR_BAY - DRAWER_WALL - 1;   // a sled's rear edge (drawer coords)
SLED_FLANGE_Y = [SPLIT - 24, SPLIT - 4];
BLOCK_LOCK_Y = (FLANGE_Y[0] + FLANGE_Y[1]) / 2;
SLED_LOCK_Y = (SLED_FLANGE_Y[0] + SLED_FLANGE_Y[1]) / 2;
STOP_Y = FLANGE_Y[0] - DRAWER_TRAVEL - 4.5;        // stop pin position (carrier coords)
// The closed drawer's detent (config/rack.yaml › drawer.detent).  "printed": a spring tab cut in the tray's
// left ledge, free at its front end, a bump on it that drops into a notch under the drawer's left wall: 2.5 mm
// thick, 20 long, the bump 0.6 high (45° both ways): 0.56 % in the print plane, ≈ 3 N (docs/printed-parts-
// review.md, finding 14).  "magnet": two Ø6 × 3 magnets, one in a pad on the ledge, one under the drawer.
// "catch" and "notch": the seat below, on the drawer's front alone.
assert(DRAWER_DETENT == "printed" || DRAWER_DETENT == "magnet" || DRAWER_DETENT == "catch" || DRAWER_DETENT == "notch",
       "drawer.detent: printed, magnet, catch or notch");
DETENT_TAB = [2.5, 20, 0.8];                       // width (x), length (y), the slits round it
DETENT_SKIN = 0.25;                                // the slits stop this far above the ledge's underside: its first
                                                   // layer bridges the gap in one piece and the tab prints on it; cut
                                                   // the skin after printing (a knife down each slit)
DETENT_TAB_X = DRAWER_X0 - 0.7;                    // its left edge (carrier x): the bump under the drawer's left wall
DETENT_BUMP = [0.6, 3.0];                          // height, length at its base
DETENT_TAB_Y = 155;                                // the bump's centre (carrier y = drawer y when closed): under a
                                                   // sled's flange (its notch cuts it too), clear of the lock screws
DETENT_TAB_Y0 = DETENT_TAB_Y - DETENT_BUMP[1] / 2 - 1.2;   // the tab's free (front) end
// The seat (drawer.detent: catch or notch): two teeth under the drawer's front drop behind the tray's fascia, whose
// top is SEAT_DROP under the ledges (the slot over it is open across the bay, between the ledges).  As the drawer
// closes, a 30° ramp behind each tooth lifts the front over the fascia, and it falls in behind.  The drawer's weight,
// down the tilted shelf, then holds the teeth against the fascia's rear top edge: no parts, and the heavier the
// drawer, the firmer it holds.  "catch": the teeth's face at SEAT_FACE, on the edge with the drawer closed; a pull of
// a few N lifts the front out.  "notch": upright for SEAT_BAND under the fascia's top, SEAT_GAP behind it, then
// back at 45° to its tip; lift the front by SEAT_BAND, then pull.  The front prints face down, so a face upright in
// the drawer is a ceiling as printed: the notch keeps only its band upright (a SEAT_BAND step out), its face above
// the fascia's top runs from the front's bottom edge down to the band (≈ 50° as printed), and below the band it
// goes back at 45° to the tip.
SEAT_DROP = CARRIER_PLENUM - CARRIER_WALL_H;       // the fascia's top under the drawer's bottom (3.0)
SEAT_TEETH = [[6, 16], [DRAWER_W - 16, DRAWER_W - 6]];   // drawer x: inside the ledges (DRAWER_X0 + 4, carrier x)
SEAT_DEPTH = [1.2, 1.3];                           // catch, notch: their tips under the fascia's top
SEAT_GAP = [0, SEAT_DROP - CARRIER_FASCIA];        // catch, notch: off the fascia's rear top edge, the drawer closed
SEAT_FACE = [55, 45];                              // catch: its face; notch: under its band (from the floor's plane;
                                                   // the overhang from upright, as printed)
SEAT_BAND = 0.6;                                   // the notch: its upright face, under the fascia's top
SEAT_RAMP = 30;
SEAT_TIP = 0.4;                                    // the flat at the tip
// The optional covers' detent (parts/covers.scad): two side-hinged tabs on the covers' rear skirt, their bumps in
// two pockets in the drawer's rear wall, inner face (drawer.scad); the tabs' centres (x) and the bump's reach
COVER_TABS = [30, 112];
COVER_BUMP = 0.7;

// port wall: six slots on one grid (the user, 2026-11-01), the DATA ×6's ports (config/rack.yaml ›
// pcb.data_port_x6); the DATA ×4 v2's four sit on the middle four, so one drawer and one cradle take either
// board.  The receptacles stand with their slot upright (2026-11-01), all six alike, and so does the USB-C
// plug cut, carried up through the wall's top: a straight plug's overmold (12.35 tall, 1.2 over the wall's top)
// goes in until the plug seats.  An angled plug fits only if its cable leaves upwards: sideways it meets the
// next port.
DATA_PORTS = [for (u = DATA_X6_USB) DATA_X6_X0 + u];   // drawer x of the six slots
DATA_PORT_ROT = DATA_X6_USB_ROT;                   // each one's receptacle: 90 standing (drawer.scad asserts it)
PORT_Z = DRAWER_BOTTOM + 8.5;                      // the USB-C mouth's centre (tools/webscene.py mirrors it)
// the DATA ×4 bosses' top, where v1's 1.6 mm board sat (its USB4105's mouth 1.63 over it): the cradle's base
DATA_PCB_Z = PORT_Z - 1.63 - 1.6;
DATA_PCB_Y0 = DRAWER_PORT_WALL_Y;                  // the port wall's back face
DATA_WIN_Y = DATA_PCB_Y0 + 18;                     // the rear bay's cable window: its front edge

// board plate (drops into the drawer between front panel and port wall), DRAWER_PLATE_GAP off the left and right
// walls: the display's lead runs in the right gap (rackcfg.py › plate_origin, plate_size mirror these)
PLATE_W = DRAWER_INNER_W - DRAWER_PLATE_GAP[0] - DRAWER_PLATE_GAP[1];
PLATE_D = DRAWER_PORT_WALL_Y - DRAWER_WALL - DRAWER_FRONT_T - 0.6;   // up to the port wall's front face
PLATE_X0 = DRAWER_WALL + DRAWER_PLATE_GAP[0];      // drawer coords
PLATE_Y0 = DRAWER_FRONT_T + 0.3;
function plate_pins() = [[10, 10], [PLATE_W - 10, PLATE_D - 10]];   // 180°-symmetric locating pins
PLATE_SLOTS_X = [12, PLATE_W - 12];                // the finger slots' centres
// the front's joint (parts/drawer.scad › joint_posts): a post hanging off each side wall over the plate's front corners
JOINT_Y = DRAWER_FRONT_T + 7.4;                    // the posts' front faces
JOINT_T = 3;                                       // the posts, thick
JOINT_W = 5.2;                                     // a post, in from its wall's inner face
// the plate tilts in front first under those posts.  Where it passes under one, its top stays PLATE_POST_DROP under
// the post's 45° underside: the left post (0.3 over the plate's top at its edge) bevels that edge 2.5 × 45°, from
// its front to 0.5 behind the post; the right one (3.2 over it) cuts nothing, nor do they cut the slot bin's 2.4 mm
// floor.  A few mm bevelled off with a knife let the first printed plate in (2026-12-06)
PLATE_POST_DROP = 2.8;
PLATE_POST_Y1 = JOINT_Y + JOINT_T - PLATE_Y0 + 0.5;   // the bevels' rear end, plate y
// the bevels, cut from a part on the drawer floor in the plate's place (plate coords), turned 180° too if `turn`
// (the plate drops in either way; the bin does not turn round)
module plate_post_bevels(turn) for (t = turn ? [0, 1] : [0])
    translate([PLATE_W / 2, PLATE_D / 2]) rotate(180 * t) translate([-PLATE_W / 2, -PLATE_D / 2])
        for (s = [0, 1]) translate([s == 0 ? DRAWER_WALL - PLATE_X0 : DRAWER_W - DRAWER_WALL - PLATE_X0, 0, 0])
            mirror([s, 0, 0]) translate([0, PLATE_POST_Y1, 0]) rotate([90, 0, 0]) linear_extrude(PLATE_POST_Y1 + 1)
                // x from the wall's inner face: the post's underside rises at 45° from PLATE_T there
                polygon([[-1, PLATE_T - PLATE_POST_DROP - 1], [JOINT_W, PLATE_T + JOINT_W - PLATE_POST_DROP],
                         [JOINT_W, PLATE_T + 20], [-1, PLATE_T + 20]]);
PLATE_CORNER_R = 3;                                // every outer corner of its outline
// the plate's (and the slot bin's) outline: the display lead's notch (front right, PLATE_NOTCH), turned 180° too if
// `turn`, every outer corner rounded PLATE_CORNER_R (shrunk, grown back round); the notch's inner corner stays square
module plate_outline(turn) {
    offset(r = PLATE_CORNER_R) offset(delta = -PLATE_CORNER_R) difference() {
        square([PLATE_W, PLATE_D]);
        if (HAS_DISPLAY) for (t = turn ? [0, 1] : [0])
            translate([PLATE_W / 2, PLATE_D / 2]) rotate(180 * t) translate([-PLATE_W / 2, -PLATE_D / 2])
                translate([PLATE_NOTCH[0], -1]) square([PLATE_W, PLATE_NOTCH[1] + 1]);
    }
}

// the front display (config/rack.yaml › drawer.display; none: DISPLAY_GLASS = []), drawer coords
HAS_DISPLAY = len(DISPLAY_GLASS) == 2;
DISPLAY_CLEAR = 0.15;                              // round the glass in its window
// the window through the front: x0, z0, x1, z1
DISPLAY_WIN = HAS_DISPLAY ? [DISPLAY_AT[0] - DISPLAY_CLEAR, DISPLAY_AT[1] - DISPLAY_CLEAR,
    DISPLAY_AT[0] + DISPLAY_GLASS[0] + DISPLAY_CLEAR, DISPLAY_AT[1] + DISPLAY_GLASS[1] + DISPLAY_CLEAR] : [];
// the plane its stand-offs seat on, drawer y (DISPLAY_FIT: recess, seat, holes, screw)
DISPLAY_SEAT_Y = HAS_DISPLAY ? DISPLAY_FIT[0] + DISPLAY_FIT[1] : 0;
// its four holes, drawer xz: DISPLAY_FIT[2] in from the edges of its PCB, centred behind the glass
function display_holes() = let (m = (DISPLAY_GLASS - DISPLAY_PCB) / 2 + [1, 1] * DISPLAY_FIT[2])
    [for (i = [0, 1], j = [0, 1]) [DISPLAY_AT[0] + (i ? DISPLAY_GLASS[0] - m[0] : m[0]),
                                   DISPLAY_AT[1] + (j ? DISPLAY_GLASS[1] - m[1] : m[1])]];
// the drawer front's label recess (parts/drawer.scad) and so the bay label (parts/label.scad, 16 mm shorter): 8 mm
// of front either side, left of the display's frame when there is one
LABEL_RECESS_W = HAS_DISPLAY ? DISPLAY_WIN[0] - DISPLAY_FRAME[0] + DRAWER_X0 - 1 - 16 : DRAWER_W - 26;
// its SH 12 header (bottom edge, its plug 1 mm under the glass's bottom), drawer x from, to
function display_sh_x() = [for (s = [DISPLAY_SH[1], DISPLAY_SH[0]]) DISPLAY_AT[0] + DISPLAY_GLASS[0] - s];
// the plate's notch for the display's lead: its front-right corner from 1 mm left of the header, 4 deep (the
// front row's holes keep their 1.8 margin), and the same turned 180° at its rear left (rackcfg.py › plate_notch_x)
PLATE_NOTCH = HAS_DISPLAY ? [display_sh_x()[0] - 1 - PLATE_X0, 4] : [];

// ---------------------------------------------------------------- drag chain
CHAIN_W = CHAIN_OUTER[0];                          // vertical extent when lying flat
CHAIN_H = CHAIN_OUTER[1];                          // horizontal extent (X) of one run
CHAIN_Z = CARRIER_BOTTOM + CHAIN_W / 2 + 0.6;      // centre line height in the plenum
CHAIN_FIXED_RUN_X = CHAIN_FIXED[0];
// The chain's fixed end is the anchor, a block outside the fixed run that sits on two M3 insert
// bosses; its moving end is the foot.  Both carry the chain's end joint (parts/chain_parts.scad).
ANCHOR = [8, 30];                                  // block X × Y
ANCHOR_X1 = CHAIN_FIXED_RUN_X - CHAIN_H / 2;       // its inner face = the fixed run's outer face
ANCHOR_Y0 = CHAIN_FIXED[1] - 6;
ANCHOR_Z0 = CARRIER_BOTTOM + 5;                    // top of the insert bosses: their 5.7 mm pockets leave 1.8 of floor
ANCHOR_BOSSES = [for (y = [ANCHOR_Y0 + 4, ANCHOR_Y0 + ANCHOR[1] - 4]) [ANCHOR_X1 - ANCHOR[0] / 2, y]];
// the rigid ends stay in straight runs over the whole stroke, and the U clears the rear wall
assert(CHAIN_BEND_Y - CHAIN_MOVING_Y >= CHAIN_END_LENGTH, "chain: the foot's end reaches the bend (drawer closed)");
assert(CHAIN_BEND_Y - DRAWER_TRAVEL / 2 - CHAIN_FIXED[1] >= CHAIN_END_LENGTH, "chain: the anchor's end reaches the bend (drawer open)");
assert(CHAIN_BEND_Y + CHAIN_R + CHAIN_H / 2 <= CARRIER_D - CARRIER_WALL - 1, "chain: the U bend reaches the tray's rear wall");
DECK_SLOT = [CHAIN_MOVING_X, CHAIN_FOOT_Y - DRAWER_TRAVEL - 7, CHAIN_FOOT_Y + 7];  // x, y0, y1
FOOT_HOLE = [CHAIN_MOVING_X - DRAWER_X0, CHAIN_FOOT_Y];                           // drawer coords

// ---------------------------------------------------------------- camera pod
CAM_CENTER = [CAM_MOUNT[0], CAM_MOUNT[1]];
function cam_inserts() = [for (x = [-1, 1], y = [-1, 1]) CAM_CENTER + [x, y] * CAM_MOUNT[2] / 2];
