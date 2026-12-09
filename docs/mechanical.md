# Mechanical design

Everything is parametric OpenSCAD driven by
[`config/rack.yaml`](../config/rack.yaml) → `mechanical/generated/config.scad`
(`python tools/build.py config`).  Printable STLs: `python tools/build.py stl`
(OpenSCAD from `PATH`, or the `openscad/openscad` Docker image).  Every part
prints **without supports**; the row ladders (203 × 241 mm) need a 256 × 256 mm
bed (Bambu X1/P1/A1, H2D …), everything else fits 250 × 210.

## Frame: the panel frame

Every part is printed: no aluminium, no screws in the structure except the rear
braces', and the grid grows in both directions.  Side walls ("ladders") stand
between the bays and are shared by both neighbours; trays slide into their
grooves; an X brace behind every bay and row keeps the grid square.

| Part | File | Notes |
|---|---|---|
| Ladder | `ladder.scad` (`PART="row"`, `ROW=k`) | side wall between two bays, one per row: front and rear posts, a bottom band with the tray grooves (both faces, their lower lip chamfered at 45° to match the runners' sloped underside, 0.15 mm a side kept), a top band, one brace; the row cable's hole through the bottom band at the front, 0.4 mm taller than the trays' windows, framed by 6 mm of front post and a 6 mm lintel; no marks (`-D MARKS=true` debosses its row letter and a FRONT arrow on its top face); stacks on the ladder below with a ridge/notch joint and two in-plane snap hooks (release through the window); print it with a brim ear on each hook's tip (Bambu Studio: brim type *Painted*), as a hook's first layers stand alone on the bed; 4 M3 square nuts (DIN 562) in pockets by the rear edge, open to one face, 2.2 mm of wall between nut and edge; a 0.4 × 0.4 mm rib in each pocket holds its nut (pushed past it) while the ladder stands |
| Base ladder / cap strip | `ladder.scad` (`"base"`, `"cap"`) | floor → row A (holds a floor plate); the strip on top holds the cap plate (a brim ear on each hook's tip, as a row ladder) |
| Floor / cap plate | `tray.scad` (`PART="floor_plate"`, `"cap_plate"`) | the tie between the base ladders and the top row's ceiling, latched like the tray, on one wall (`floor_plate_right.stl`, `cap_plate_right.stl` in the rack's right half): a regular 30 mm grid (the camera pod's pitch) with an M3-insert boss at every crossing: the top row's pods take the same square as under a tray (x 94/124, y 30/60), anything else any square |
| Front clip | `front_clip.scad` (`PART="floor"`, `"cap"`; `SIDE="middle"`, `"left"`, `"right"`) | ties each ladder's front edge to the floor and cap plates beside it, so the ladders can't move apart at the front: a bar in front of the ladder, and a leg down behind each plate's front lip, pressing on the inside of the plate's side wall (`middle`: a leg into the plates on both sides; `left` / `right`, on the rack's outer ladders: one leg, and an arm on the ladder's outer face).  Dropped in from above, no screws; 0.05 mm of squeeze on each clamping face.  `-D CHECK=true` renders its overlap with the parts round it (only that squeeze).  PETG, printed top face down, no supports |
| Front bar | `front_bar.scad` | a bar across the front edges of three ladders (two bays), low on the base ladders and high on the row ladders: a U round each ladder's front post, its arms' barbs snapped behind the post into the ladder's window, so the ladders can't rock or spread at the front.  Pushed on from the front, no screws; the barbs pull it 0.05 mm onto the front edges.  PLA, printed flat, along the bed's diagonal (343 mm), no supports |
| Rear brace | `brace.scad` (`ROW=k`, `-1` for the base) | an X behind each bay and level, screwed (4 × M3×8 pan head, Phillips) into the square nuts in the rear edges of its two ladders; left and right holes at different heights, so neighbouring braces share a ladder.  No slack: snug 3.1 mm holes, and each diagonal is 0.25 mm short, so the X is taut once the fourth screw is in |

The column pitch is 165.8 mm: a 158 mm tray, a 7.4 mm ladder and 0.2 mm of
clearance on each side (`frame.panel_thickness`, `frame.panel_clearance`).
Rows are stacked with `rows[].height` of vertical pitch and tilted by
`frame.tilt` (20°, a stadium: every board, LED and label faces you).  The
default 4 × 3 rack is 671 × 225 × 664 mm.

![Side view: the 20° stadium rows, bay B3 pulled out](img/side.jpg)

`python tools/panel_frame_fea.py` models the grid from the front (ladder
sections from the meshes, runner play as a dead band, tension-only braces with
pin slack).  Slack decides: a 4 × 4 sways ≈ 8 mm without braces, ≈ 2 mm with
braces on loose pins, and ≈ 0.16 mm under 2 N with taut braces, whatever the
runner play.  (`python tools/panel_proto.py` renders the parts and the
constants it reads.)

## Bay

![Bay B3's drawer pulled out, still wired through its drag chain](img/drawer.jpg)

| Part | File | Notes |
|---|---|---|
| Tray | `tray.scad` | the plenum under the drawer, its runners' underside at 45° (nothing overhangs as printed), the rear service slot open to the wall's top edge (the leads drop in from above): node standoffs, chain anchor and rails, the row cable's two tie anchors at the front right (it crosses there, in front of the chain foot's reach) and its window in both walls from the plugs forward to the fascia, two pairs of lock-screw holes through the guide lips (a sled bay's port block and sled; in a drawer bay the first pair locks the drawer shut for carrying), fascia with the PC port / LED / SERVICE switch (the PC port is the USB-C plug cut, 13.4 × 7.8 mm, flat with r 1.5 corners, 0.525 mm or more round a USB-IF maximum overmold: the node's receptacle sits 2.7 mm behind the fascia's face; no label recess: `tray_label.stl` is the same tray with one, 52 × 11 mm right of the controls), camera inserts underneath; a notch in the left ledge over the node's RESET button (drawer pulled out, press it with a pin), and a Ø6.4 hole through the left ledge and lip over each of the node's two left screws (screw and screwdriver go through, drawer out; countersunk so the drawer's flange can't catch); behind the front one, a rib on the floor carries the ledge's bridge over the row cable's window, which would otherwise start at the hole's rim, over air, and a 45° corbel off the rib carries the ledge round the hole (cut round the screw's path).  Round the RESET notch and the rear hole, the ledge sits on a 45° wedge instead, cut round the pin's and the screw's paths.  The lip screws' pilots stop 0.4 mm above the ledge's underside, so a bridge passes over them; the screw's tip pierces it.  The drawer rides on two side ledges under C-channel lips; runners on both walls slide into the ladder grooves from the front, and a flex arm in one wall clicks a barb into the groove's window.  It is the wall nearer the rack's side: the left one in the rack's left half (`tray.stl`), the right one in its right half (`tray_right.stl`; also `tray_label_right.stl`).  To remove the tray, push the barb in with a pen tip through the ladder's window, from the rack's side (or from the bay next to it, once that bay's tray is out).  The arm is the wall itself from the bed up to the runner, cut free by a slot in front, a slit in the floor and a window above, so it prints standing on the bed; a rib on the floor halfway along the window halves the ledge's bridge over it |
| Drawer | `drawer.scad` | 142 × 208 mm; its front is its own part (below), screwed on through a post at each side wall's front end (they hang off the walls, their undersides at 45°); plate pocket with two 180°-symmetric pins, 0.3 mm off the left wall and 3.2 off the right one, where the display's lead runs at floor level and through a notch at the port wall's foot into the rear bay; open floor under the plate; rear bay for either standing DATA board, so a bay converts by swapping the board: the port wall's six identical standing slots on one grid (`pcb.data_port_x6.usb`: the DATA ×6's ports, the DATA ×4 v2's in slots 2–5): the boards' USB-C stand with their slot upright since 2026-11-01, never mixed, so each slot is the USB-C plug cut stood on end, 7.8 mm wide, open upwards.  Each receptacle 8.5 mm above the drawer bottom and 1 mm behind the wall's back face, so a straight plug's overmold (its top 1.2 mm over the wall's) goes in until the plug seats.  Straight plugs; an angled plug fits only if its cable leaves upwards (sideways it meets the next port).  No port numbers: on both boards port 1 is the leftmost port seen from the DUT's side, then 2, 3… left to right (the DATA ×6's six ports, the DATA ×4 v2's four in slots 2–5).  Three Ø8 floor bosses (where the DATA ×4 v1's holes were; v1 not ordered), an M3 insert in each for the cradle.  The cable window at the rear right, up to 1 mm off the rear wall and the chain foot's boss: the board's lead comes up there, behind its cradle.  An AUX pigtail goes through a free slot.  The single DATA port board (electronics/data-port) is obsolete since 2026-11-01: its bosses and ledges are gone.  The foot groove; pin holes over the node's RESET and BOOT, as in every plate: press them with the drawer in |
| Drawer front | `drawer.scad` (`PART="front"`) | 41 mm tall, printed face down, the face that shows on the bed (Bambu Studio, H2D: 33 min, 14.0 g, no supports): finger pull on the left (with `-D FRONT_LABEL=true`, a recess for the bay label beside it), and the node's 1.9" touch display (Waveshare 31122) on the right, through a plain window 0.15 mm round its glass.  The module goes in from the front, its glass 0.3 mm behind the face, its four stand-offs onto a frame behind the front: a leg either side of the window and two bars at the holes' heights, which bridge between the legs as printed (a 0.2 mm skin over each hole, which the screw pierces).  4 × M2×5 from behind; a press on the glass goes straight into the frame.  Its depth to the stand-offs' ends (`drawer.display.seat`, 8.6 mm assumed) is to measure on arrival: off by some, the glass only stands out or sinks in by as much.  It is screwed on from inside the drawer: a PT 2.3×8 either side, along the drawer, through a post at the side wall's front end into the front's back (a boss on the left, the display frame's right leg on the right).  Each stops 0.3 mm short of its post, so the screws pull the whole front onto the walls' and the floor's front ends.  Without the display (node 1.0 has no connector for it), print `drawer_front_plain.stl`: no window or frame, the pull centred, the same two screws.  With `drawer.detent: catch` or `notch`, two teeth under it hold the drawer shut ([below](#drawer-motion)).  A drawer and a sled take the same front |
| Bay label | `label.scad` (`ID="B3"`, `PART="body"` / `"inlay"`) | 54.7 × 12 × 1 mm (100 before the display) for the drawer front's recess, the bay's ID in 7 mm capitals debossed 0.8 mm into the face that shows and filled flush by the H2D's second nozzle. That face prints on the bed (the text is mirrored in the source). `tools/build.py` makes two STLs per bay that register, `bay_label_<bay>` and `bay_label_<bay>_inlay`: in Bambu Studio load both at once and answer yes to loading them as one object with multiple parts, then give the inlay the light filament (the power box's labels work the same way). One colour only? Print the body and stick 12 mm tape over it |
| DATA board cradle | `x4_cradle.scad` | holds either standing DATA board, the DATA ×6 (every bay's) or the DATA ×4 v2 (where the DUT is wired; `docs/data-x4-v2-layout-options.md`, option B), both 100 × 70 mm with the same notches, at the back of the rear bay, its USB-C standing in the port wall's slots: a base on the three DATA ×4 bosses (3 × M3×8 into heat-set inserts in them, clear of the cable window), with a skirt under its edges down to the drawer floor, 1.2 mm behind the board, so it prints without supports, two uprights whose 1.9 mm slots take the board's ends (5.5 mm, no parts there), a latch finger at each upright's top that snaps over the board's top edge (press it back to lift the board out), and two T-heads through notches in the board's bottom edge, their bars 4.7 mm wide, 1.4 mm off the stakes of the USB-C left of each notch.  Plugging in pushes the board onto the base's front edge, right behind the receptacles (relieved round their shell stakes); unplugging pulls it onto the slots and the T-heads.  The board's PH 8 lead, on its rear face, goes over the base into the window.  In front of the board, a comb on the drawer floor holds each standing receptacle's body in a U (0.1 mm round the GCT USB4145's max body, its bottom flat with r 1 corners, open on top so the board still drops in, up to just over the bodies), 2.1 mm off the board's face (the parts under each receptacle).  Bambu Studio, H2D, PETG 0.20: 1 h 46, 18.9 g, no supports.  The same cradle fits a sled bay's port block |
| DATA board strip | `x4_cradle.scad` (`PART="strip"`) | closes the comb's U's over the receptacles: its underside 0.1 mm over the bodies, 5 × PT 2.3×8 into the comb between the ports (heads in slots across the strip), so a cable pulled any way bears on the cradle, not on the receptacles' joints (the design review, the user's pick 2026-10-26).  5 mm tall for stiffness between the screws.  Off before the board comes out.  No port numbers (port 1 is the leftmost seen from the DUT's side, see the drawer): one STL for both boards.  Prints with its flat underside on the bed, no supports: 7 min, 1.3 g |
| Rear bay cover (optional) | `covers.scad` (`PART="box4"`) | closes the drawer's rear bay from above once the bay works: `cover_box4`, a box over the standing DATA board in its cradle, either board (51 g, 1 h 42 on the H2D), a 0.8 mm skin in front of each DATA ×4 v2 port's VBUS LED and D1 (the LEDs glow through it; `cover_led_test`, a 36 × 10 mm strip with an open window, 0.8, 1.2 and closed, picks another thickness: `LED_SKIN`), vents over the board, and a notch along its front over the v2's four headers, so it lifts off with the DUT leads plugged.  A notch over each of the port wall's slots: a standing plug's overmold rises 1.2 mm over the walls' top (0.525 mm clear, SolidCraft).  It hooks over the port wall's front face (lips past the end slots, clear of the plugs) and clicks into two pockets in the rear wall's inner face: two tabs cut from the rear skirt, hinged on one side so they flex in the print plane (1.2 % for the 0.7 mm bump).  Lift it by its sides.  A hole over the chain foot's lock screw.  Printed top face down, no supports.  A sled bay's port block takes it too.  The flat `cover_lid1` over the single DATA port board is retired with that board (2026-11-01) |
| Standalone bays (optional) | `standalone.scad` (`PART="solo_base"`, `"solo_lid"`, `"quad_base"`, `"quad_shelf"`, `"quad_lid"`, `"desk_frame"`) | one bay on a desk, out of the rack, with the same boards ([standalone.md](standalone.md)): the Solo (the node and the single DATA port board, 106 × 95.5 × 31 mm), the Quad (the node on a shelf over the standing DATA ×4 v2, 107 × 95.5 × 94 mm), both fed by a USB-C PD trigger module at 20 V on a seat at the back, and a desk frame for the rack's honeycomb plate whose dock takes either box's front feet.  Bases upright, lids top face down, the shelf and the frame flat; no supports |
| Sled / port block | `drawer.scad` (`PART="sled"`, `"block"`) | a bay without a drag chain (`population` › `mount: sled` or `fixed`, same tray): the drawer cut 1 mm in front of its port wall.  The **sled** (its front and two flange segments at its rear; its floor ends open under the plate) slides on the same ledges, the stop screw limiting it (≈ 110 mm); unplug the DUT cable, then pull it.  The **port block** (the drawer's rear bay: port wall, DATA board, cable window) stays behind it, locked by 2 × PT 2.3×8 through the guide lips and its flanges into the ledges; its DATA lead comes straight from J7 (≈ 22 cm).  A **fixed** bay is a sled bay with 2 × PT 2.3×8 more through the sled's flanges.  The block's rear bay is the drawer's: either DATA board.  No chain, foot, anchor or magnets: ≈ €2–3.5 and the chain steps saved per bay; back to a drawer at any time |
| Drag chain | `chain_parts.scad` | 8 links per drawer, each with a bar that slides out to lay the lead in, and its two ends.  The anchor, a block outside the fixed run on two M3 inserts in the tray, ends in a male stub: pinch its tongues and slide the first link onto it.  The foot slides into the drawer's rear-open groove, locked by one PT 2.3×8 from inside the rear bay, and ends in a female socket: push the last link in.  PETG; the anchor and the foot print standing on their front end, the links on their fixed bar, no supports ([below](#drag-chain)) |
| Board plate and pegs | `board_plate.scad`, `pegs.scad` | one honeycomb plate for every board, 5 mm thick, and the clip-in pegs that hold the boards on it (stops, cams on their bases, pins, a cable bobbin), placed by `tools/plate_layout.py`: [below](#the-board-plate-and-its-pegs) |
| Slot bin (a dense bay's) | `slot_bin.scad` | the "porte-revues", in the plate's place in a dense bay (`population` › `plate: slots`, row C): a 2.4 mm floor in the plate's footprint (its pins into it, the RESET/BOOT pin holes, the display lead's notch, 1.4 mm recesses under the ports' plugs: 1.3 under a standing overmold), a front stop at drawer y 17 (behind the display and the front's screws, 12 mm high) and seven 1.2 mm walls 40 mm high to y 105, their feet rounded (r 1.5) on the lanes' sides, and their corners over the stop's top (r 3, in the stop's thickness): six lanes of 21.0 mm, lane k (from the left) for the DATA ×6's port k.  Its boards stand on edge, USB to the port wall, on the edge nearer their USB; the tilt slides them to the stop, a thin one leans on a wall.  Any board up to 19.8 mm thick overall (`boards.yaml` › `on_edge`), 86.5 long, 82 tall (2.7 under the cap plate in a 120 mm row); behind the walls a cable zone where each straight 15 cm cable reaches its port.  No Dupont in these bays: a board that needs wires goes to a plate bay.  It goes in like the plate, front first under the front's posts, its rear 1 to 3 cm up; its floor needs no bevel.  PETG, printed as it stands, no supports.  Checked in SolidCraft with the drawer, its front and display, the cradle, the DATA ×6, six USB-IF maximum overmolds and the largest board in every lane |

![One bay pulled apart: tray with the node and the drag chain, drawer, board plate, board, camera pod](img/exploded.jpg)

### Drawer motion

The drawer slides 140 mm along the slope on the tray's two ledges (PETG on
PETG); its rear flange segments run under the lips, so it cannot tip at full
stroke.  A pair of 6 × 3 mm magnets holds it closed against the slope, up to
≈ 3 N along the slide: one in the drawer, from below, and one in the tray's
left ledge, on a pad.
The pockets are a slip fit (Ø + 0.25 mm): **glue the magnets**, a drop of CA
gel in each.  The other magnet pulls each one out through its pocket's mouth,
and the drawer's boss leaves a 0.9 mm wall around its pocket, too thin to
press-fit into.  **Check the polarity first**: stack the pair, mark both outer
faces, and glue the marked faces into the pockets, so the two bare faces
attract.
Pulled out, the drawer rests on a PT 2.3 stop screw through the left lip, the
flange still under the lips.  Want smoother?  Print the trays in a POM-like
"igus" filament.

`drawer.detent: printed` needs no parts: a spring tab cut in the tray's left
ledge (2.5 × 20 mm, free at its front end) carries a 0.6 mm bump that drops
into a notch under the drawer's left wall, ≈ 3 N (the tab bends in the print
plane, 0.56 %).  Its three slits stop 0.25 mm short of the ledge's underside,
so the tab prints on that skin: cut it after printing, a knife down each slit.
It prints poorly: the tab sags.

`drawer.detent: catch` or `notch` needs no parts either: two teeth under the
drawer's front drop behind the tray's fascia as the drawer closes.  The
drawer's own weight keeps them there, so a loaded drawer holds better.

| Detent | To open | The teeth |
|---|---|---|
| `catch` | pull the front (a few N) | face at 55°, 1.2 mm under the fascia's top |
| `notch` | lift the front 1.3 mm, then pull | face upright, 1.3 mm under the fascia's top |

The teeth stand 4.3 mm under the front: a drawer taken out of its tray rests
on them.  To try them on a drawer you already have, print
`drawer_front_plain_catch.stl` or `drawer_front_plain_notch.stl` (plate
`drawer_fronts_seat_test`) and screw it on in place of its front.

### Drag chain

The chain is printed in PETG: 7 × 7 mm inside, 13.5 × 10.2 mm outside, a
16 mm pitch, 8 links per drawer.  Each link has a bar that slides out, so
the DATA lead can be laid in (its PH plugs, 12 mm wide, do not pass
through).  The anchor and the foot carry the chain's two end joints: the
anchor ends in a male stub, the foot in a female socket.  Their last plates
are two 13 mm tongues that flex as the pins snap in.

The chain lies flat in the plenum, its side plates horizontal.  The runs are
36 mm apart (2 × R), 13.5 mm tall from 3 mm above the tray floor, under the
drawer with 6.5 mm to spare; low rails keep them straight.  Each end is
rigid for 26 mm behind its mouth (`end_length`), so it must stay in a
straight run over the whole stroke: the moving end with the drawer closed,
the fixed end with it open.  That sets the moving end's mouth 26 mm in front
of the bend (157 mm from the drawer front), and the U still clears the
tray's rear wall by 1.9 mm.  `lib/carrier.scad` asserts all three, so a
change to `config/rack.yaml › chain` that does not fit stops the build
instead of printing parts that clash.

### The board plate and its pegs

![Four small boards on one honeycomb plate (B3), and an UNO R4 against the drawer's wall (B4)](img/plate-pegs.jpg)

One plate for every board: 134.5 × 159.4 mm (the drawer's inside, 3.2 mm off its right wall for the
display's lead, which drops into a 4 mm notch in the plate's front-right corner; the same notch, turned
180°, at its rear left), 5 mm thick,
a honeycomb of 177 hexagonal holes, 10 mm apart in rows along X (7.2 mm across
flats), odd rows numbered on both rims (row 1 at the front) so that a layout
reads "row 7, 4th hole" (`config/rack.yaml` › `plate_grid`).  It goes in front first, tilted, under
the posts that take the front's screws: its top edge is bevelled 2.5 × 45° under the left one (at the
front left, and turned 180° at the rear right).  Clip-in pegs hold
the boards on it, anywhere: no more plate per board.  Its rear edge has a recess
under each of the port wall's six slots, 7.8 mm wide, 3.5 mm deep (a 1.5 mm floor),
from 22 mm in front of the receptacles' mouths to the edge (`drawer.port_recess`):
a standing USB-C plug's overmold comes down 2.7 mm below the plate's top there,
and clears the recess by 0.65 mm at its sides and 0.8 mm under it (USB-IF maximum,
FreeCAD and SolidCraft, 2026-11-01).  No hole near a recess, and a per-board
plate's cable hooks keep out of the plugs' way.

**The clip stays inside the plate.**  A hole widens by 0.4 mm per side over
its bottom 1.4 mm, with a 45° ledge between the two; a peg's hexagonal plug
(0.1 mm clearance per side) has three spring skins, openGrid-style: each a
cantilever along one flat, freed by a slot, so that it bends in the print
plane and not across the layers.  Their 0.3 mm nubs go 0.2 mm past the waist
on the way in and snap under the ledge; there they rest unloaded, so a peg
does not loosen however often it moves.  Nothing comes out under the plate:
the drawer's floor, its magnet and the drag chain never see a peg.  The hex
keeps a peg from turning.

**The pegs** (`pegs.scad`; heights are the boards' standoffs, `boards.yaml` ›
`standoff`, one STL per height in use):

| Peg | STL | What it does |
|---|---|---|
| Stop | `peg_stop_h<H>` | an eccentric post: its ledge carries the PCB's edge, its neck (Ø 4.6) touches the edge, a 45° lip above it holds the edge down.  The post sits 3.55 mm off the plug's axis, so the 6 turns of the hex are 6 places in each hole: the layout gives the turn (the arrow on the flange points to the post).  The stops place a board |
| Cam on its base | `peg_base_h<H>` + `peg_cam` | the base's split pin carries a cam with a spiral band (3 mm of travel), undercut 20°: turned clockwise it pushes the board onto its stops and presses the PCB's top edge down; turned on, it falls open.  Self-locking: the spiral rises less than friction holds.  The cams clamp a board |
| Pin | `peg_pin_d<hole>_h<H>` | an eccentric pin through one of the board's mounting holes (Ø hole − 0.3), on a pad as wide as the hole's copper ring: for a board whose long edges are lined with headers (the Pico 2), with cams on the other edges |
| Bobbin | `peg_bobbin` | the DUT cable's spare length loops round it, under its 45° cap |

**Where they go: `tools/plate_layout.py`.**  A board is held the way a fixture
holds a part: per axis a datum edge (stops, or the drawer's wall) and a cam
edge opposite, whichever way round fits; `boards.yaml` › `pegs` › `keepout`
lists the edge spans no peg may touch (a header or a connector at the edge,
pins under it), and the debug USB's plug is kept clear by itself.  The tool
starts from the board's usual place (centred, its USB towards the port wall;
a converted bay's `at`) and moves it by a few mm until its stops touch it
exactly and its cams reach it within their travel; nothing may touch another
board, another peg, a plug's way or a keep-out.  A board up to 6.4 mm high
may lean on the drawer's side wall instead of stops (the UNO R4, whose
straight cable needs the room on its right), any board on the front panel.
The display's frame and screws (over the plate's front-right corner) and the
front's joints (its front corners) hang over the plate: a peg's flange passes
under them, nothing else does, and no board goes there.

```bash
python tools/plate_layout.py B3          # the pegs of a bay: row, hole, turn, edge
```

The viewer shows every peg in its hole, turned as the layout says (cams in
orange); the BOM counts them.  To mount a board: clip the stops and the cam
bases in, cams open; put the board in, against the stops; turn each cam
clockwise until it bites.  To take it out, turn the cams on until they fall
open.

**Not every board yet.**  The ESP32-S3/C6-DevKitC (headers along both long
edges, both USB on a short one, no holes) and the i.MX EVKs (wider than the
plate leaves room for pegs) get no layout: a bay with one of them says
`plate: boards` and keeps the former plates below.  The GIGA R1 + display
stack (B2) does too, the shield hiding the GIGA's edges.

**The former plates** (`board_plate.scad` with `BOARD=` or a converted bay's
`BAY=`, `population` › `plate: boards`): the board's own plate, heat-set
inserts or, for hole-less or unverified boards, corner fences and support pads.

**Printing.**  The plate flat, 2–3 walls, no support (its holes' ledges are 45°);
≈ 75 g of PETG (its 2.8 mm webs print solid).  The pegs upright, flange down; the cams
flange down.  Every overhang is 45° or less but the pegs' 1 mm flange rims.

**Checked in SolidCraft** (STEP from the SCAD through `tools/notice/csg2part.py`):
B3's four boards, B4's UNO R4 and A1's NUCLEO-64 on the real plate with every
peg of their layouts, and the PCBs with their mounting holes.
* No interference anywhere.
* Every stop, cam and pin touches its PCB (0.000 mm).
* Every plug sits in its hole, its flange on the plate.

## Cameras

`camera_pod.scad`: three printed parts under the ceiling (the bottom of the tray
above, or the cap plate) for an Arducam Mega 3MP SPI camera in its case (B0434,
the 145° LN018 M12 lens) and the pod board right behind it
([electronics/camera-pod](../electronics/camera-pod/): the PH-8 lead's J1, the
Mega's header J2, four white LEDs along the edge beside the camera: nothing to
solder).

* The **pod** (dark PETG, opaque) takes 2 × M3×8 on a diagonal into the camera
  inserts (`bay.camera_mount`: a 30 mm square right of the node above, clear
  of its drag chain, on the cap plate's grid, so one pod fits every row).  It
  reaches 45 mm left to the lens spot (`bay.camera_lens`, bay (64, 84) below).
  There the Mega's case sits lens down in a 5 mm frame (front, left and rear
  walls, its XH side open), which holds it square.  The lens tip is ≈ 35 mm
  under the ceiling (Z ≈ 120, well over the DUT cables' ≤ 105 mm arches).  The
  frame's rear wall goes on down as the baffle between the LEDs and the lens.
  The pod board hangs behind it on two cone-shaped standoffs (7 mm at the
  board, 14 mm at the plate), components down, its LED edge against it
  (`pcb.camera_pod`): the LEDs just under the case's face, the board tilted
  22° (its far edge down) so the light leans past the case into the side it
  shades.  Everything that glows stays above the lens tip, out of the lens's
  view.  About 600 lux on the DUT, 72 mm under the lens (an estimate).
* The **screw** (dark PETG) holds the case up against the plate: a printed
  1/4"-20 screw down through the plate from its ceiling face, 3.9 mm into the
  case's tripod thread (centred on its back, so on the lens axis).  Its slotted
  head sits flush in a counterbore: turn it with a coin, the pod off the
  ceiling.
* The **window** (`camera_diffuser`, clear PETG) is 1.5 mm thick, 3 mm under
  the LEDs and parallel to the board, on two posts that clamp the board to its
  standoffs (2 × PT 2.6×14 through both), open round J2's Dupont housing.  Its
  outer face, printed on the textured plate, is matte: it softens the LEDs'
  glare on screens and glossy boards.

The Mega's case follows Arducam's drawing (34 × 34 × 16.5 mm).  The drawing
does not give the M12 holder or the XH (`MEGA_*`): measure them on the first
camera before printing.  The camera runs
from the bay's **own** node (J6, JST-PH 8), its lead through the tray's rear
slot and up under the ceiling ([cabling.md](cabling.md)).  Print the pod upside
down, the screw head down at 0.12 mm layers, the window's outer face down; no
supports.

## Power box

The base cell under A1 is otherwise dead space: 154 mm between the floor
plate's walls, ≈ 196 mm deep, ≈ 70 mm high at the front, rising with the 20°
slope.  `power_box.scad` puts the power hub there, in a box against the
cell's left side; the rack's supply is a USB-C PD charger outside the rack.
Placement and sizes: `config/rack.yaml` › `power_box`; the charger, the
negotiation and the budget: [power.md](power.md).

![The power box under A1](img/power-box.jpg)

*Lid off, labels inlaid in white.  Left: from the rear, the charger's USB-C cable (PD IN) and the row outputs' windows (A–D).  Right: from the front, the status LEDs (ON / FAULT per row, PD, CTL) and the console USB-C.*

| Part | File | Notes |
|---|---|---|
| Base | `power_box.scad` (`PART="base"`) | 84 × 108 × 33 mm (148 mm deep until the hub went to 76 × 100, 2026-10-20), against the cell's left side. Under the floor are sockets that drop over the floor plate's insert bosses beneath it: it locates without screws, and an M3 through each socket screws it down if wanted. Lift it over the plate's front lip to put it in. **Left wall:** windows for the hub's four 6-pin JST PH row outputs, each with its row letter (A–D) above it, reached from the rack's left side through the base ladder's window. **Front wall:** holes for the hub's ON / FAULT LEDs per row (A–D under them), the PD LED (PD over it) and the controller's LED and console USB-C (CTL under them). **Rear wall:** the USB-C PD input (PD IN) and vents. Both USB-C openings take the plug's overmold (12.4 × 7 mm), as the receptacles sit 3.3 / 4.1 mm behind the walls' outer faces. Labels are engraved 0.8 mm deep, 5.25 mm capitals with 1.1 mm strokes. Inside: four standoffs (Ø8) with M3 inserts for the hub; nothing overhangs the hub, which drops straight in |
| Lid | `power_box.scad` (`PART="lid"`) | printed top face down. A rim locates it inside the walls, and 4 × M3×8 go into the M3×12 male-female hex spacers that hold the hub down (their tops are flush with the walls). Vents over the PD input and the buck. Two pin holes (RST and BOOT debossed 0.4 mm beside them, 3 mm capitals, one colour) with guide tubes down to 1 mm above the hub's buttons: recover the controller with the box closed |
| Label inlays (optional) | `power_box.scad` (`PART="labels"`) | exactly the walls' engravings' volume: load it with the base as one object (two parts) and give it the second nozzle's filament. White letters flush in a black box read at a glance; engraved in one colour, the labels only show under grazing light |

Both print without supports (PETG, 3 walls).  Print the base at 0.12–0.16 mm layers: its
labels stand on vertical walls, where the layer height sets their vertical definition (a 5.25 mm
capital is 33–44 layers instead of 26 at 0.2 mm).  VRACK reaches the first node
of each row through one 6-pin JST PH feed ([cabling.md](cabling.md#row-power)); 6-pin
jumpers carry it, and the CAN bus, from node to node through the windows in
the tray walls and the shared ladder.

## Not designed yet

* Double-width bays for i.MX-class EVKs (the aluminium frame had them): a
  324 mm tray and drawer, no ladder in between.
* Rows taller than 165 mm: a 185 mm row makes a 261 mm ladder (an H2D-class bed).

## Checks

An interference check of one assembled bay (exact solids from the OpenSCAD
sources, SolidCraft's `inspect.interference`) finds no overlaps; it caught the
drawer's magnet boss hitting the tray's guide lip in the last 10 mm before the
fix.  Contacts between the ladders, plates, trays and braces are the designed
bearing faces.

## Printing

| | |
|---|---|
| Material | PETG |
| Layer | 0.2 mm, 3 walls, 15 % gyroid (braces: 100 %, they are mostly perimeter) |
| Slicer | Bambu Studio, H2D, 0.20 mm Standard with three changes (`docs/printed-parts-fdm-review.md`, item 2): elephant-foot compensation 0.15 mm (`elefant_foot_compensation`), X-Y hole compensation 0.1 mm (`xy_hole_compensation`: the inserts' Ø4.0 holes and the bed-side screw holes come out true), `max_bridge_length` 30 mm (PETG bridges the lips' and windows' spans; at 10 the slicer asks for supports nothing needs).  Supports off, everywhere; the auto brim stays on (it only triggers on the DATA ×4 cradle) |
| Plates | Bambu Studio projects for the first rack (A1 + A2) on a Bambu Lab H3C, in `mechanical/plates/`: see [print plates](print-plates.md) |
| Inserts | Ruthex-type M3 × 5.7 (Ø4.0 holes), M2.5, M2 |
| Filament | see the BOM.  Sliced (Bambu Studio, H2D, 0.20 mm Standard, PETG): a bay on its own ≈ 487 g, each bay added beside it ≈ 382 g, each extra cell in a large grid ≈ 217 g (tray 100 g, drawer 49 g and its front 14 g, ladder 44 g, brace 8 g) |

Orientation is baked into the exported STLs (`mechanical/stl/`).
