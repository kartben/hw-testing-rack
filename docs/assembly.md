# Assembly

Order of work for the default build: 12 bays, 4 columns × 3 rows (row C on top: dense bays, a slotted bin in
each drawer instead of the board plate).  Quantities:
[`bom/README.md`](../bom/README.md).  An illustrated, IKEA-style notice (one bay,
then adding the next one) is drawn from the same models by
[`tools/notice/`](../tools/notice/README.md).

## 1. Print and prepare

`python tools/build.py stl` → `mechanical/stl/` (or grab the STL bundle from
the latest CI run).

* Per column boundary: `ladder_base`, one ladder per row (`ladder_a`,
  `ladder_b`, `ladder_c`: their heights differ) and a `ladder_cap`.
* Per column: `floor_plate`, `cap_plate`, one brace per level (`brace_base`,
  `brace_a` …).
* Front clips, one per ladder over the floor plates and one over the cap
  plates: `clip_floor_left` and `clip_cap_left` on the rack's left ladder,
  `_right` on its right ladder, `_middle` on each ladder between two bays.
* Front bars across two bays (three ladders): `front_bar` ×2, one low on the
  base ladders and one high on the row ladders.
* Per bay: `tray`, `drawer` and `drawer_front`, `chain_foot`, `chain_anchor`, the board `plate`
  and the pegs its boards need (`python tools/plate_layout.py <bay>`), its label
  (`bay_label_<bay>` and `bay_label_<bay>_inlay`, one object in two colours:
  [mechanical.md](mechanical.md), Bay label).

Heat-set inserts (M3 × 5.7) while the parts are on the bench: 4 in each
tray's node standoffs and 2 in its chain anchor, 4 under the ceiling of every
bay (the tray above, or the cap plate: a camera pod's mount, so a pod can go
in any bay later).

With `drawer.detent: magnet`, the detent magnets, two per drawer bay: one in
the tray's left ledge, one under the drawer.  Stack the pair, mark both outer
faces, glue each magnet marked face first into its pocket with a drop of CA
gel, and let it set.

## 2. The first bay

Each tray, floor plate and cap plate latches on one wall, the one nearer the
rack's side.  In the rack's left half use `tray.stl`, `floor_plate.stl` and
`cap_plate.stl`, in its right half the `_right` ones.

1. Two **base ladders** upright; the **floor plate** slides in from the front,
   into their bottom grooves, until its latch clicks.
2. **Base brace** at the back: first push an M3 square nut (DIN 562) into each
   pocket by the ladders' rear edges, from the face it opens to (a small rib
   holds it while the ladder stands; the pockets are behind the trays, so they
   stay reachable from the back at every level), then 4 × M3×8 pan head
   through the brace into the nuts (the 1st and 3rd on the left ladder, the
   2nd and 4th on the right one).
   Each diagonal is 0.25 mm short: the X is taut once the fourth screw is in.
3. **Row ladders** onto the base ladders: ridge into notch, the two snap hooks
   click.  (Release a hook by pushing its barb through the window.)
4. **Tray** from the front: its runners slide into the ladder grooves until
   the barb clicks into the groove window.
5. **Row brace**: 4 × M3×8, as in step 2.
6. More rows: steps 3–5 again.
7. **Cap strips** on the top ladders; the **cap plate** slides into their grooves
   until its latch clicks.
8. **Front clips**: one on each ladder's front edge, over the floor plate
   (`clip_floor_left`, `clip_floor_right`) and over the cap plate
   (`clip_cap_left`, `clip_cap_right`).  Drop each one in from above: its bar
   goes in front of the ladder, its leg down behind the plate's front lip,
   against the plate's side wall, and its arm along the ladder's outer face.
   They stop the ladders from moving apart at the front.
9. **Front bars**: push one onto the base ladders' front edges, its bottom
   edge 40 mm up from the table, over the power box; and one onto the row
   ladders, its top edge 20 mm under the cap plate.  Each of its U's takes a
   ladder's front post, and the barbs on the U's arms click into the window
   behind the post.  They stop the ladders from rocking.  To take a bar off,
   spread the tips of each U's arms.

## 3. The next bay

It shares the middle ladder: one more ladder per level.  Base ladder on the
right and floor plate; base brace into the free nuts of the shared ladder
(its 1st and 3rd); then row ladders, trays and braces; cap strip and cap plate.
Move the `_right` clips to the new right ladder, and put `_middle` clips on
the shared ladder: each one's legs go into both bays' plates.

## 4. Inside each bay

Fit each bay's tray at the bench, out of the frame (steps 1, 2, 4 and 5), then
slide it into its place and do step 3.  Once the tray is in, no screwdriver
reaches the guide lips' screws (the stop screw, a sled bay's locks): they sit
5 mm from the side ladder and 2.6 mm from the drawer's wall.  To convert a bay
later, take its tray out first.

1. **Node** onto the tray standoffs (4 × M3×8).  Its two left screws sit under
   the left guide: feed each one through the guide's hole above it on a
   magnetic PH bit (shaft Ø ≤ 5 mm) and drive it there, the drawer still out.
2. **Drag chain**: at the bench, snap the 8 printed links together, each
   one's pins into the next one's holes, all facing the same way.  Pinch the
   `chain_anchor`'s two tongues together and slide the first link over
   them, its holes onto their pins; push the last link's pins into the
   `chain_foot`'s socket.
   Check the DATA lead with a meter first: pin n to pin 9−n on all 8 ("Same
   direction"; a 1:1 lead swaps the signals and leaves the DATA board
   unpowered, the camera's PH 8 lead the same).  Slide the links' bars out,
   lay the lead in ([cabling.md](cabling.md)) and slide them back.
   Anchor onto the tray: 2 × M3×8 into its inserts; plug the lead into the
   node's DATA header (J7, on its right edge).
3. **Row power (VRACK)**: JST PH jumper (24 AWG leads, red housing into J1, rung first:
   [cabling.md](cabling.md#row-power)) to the neighbouring node, through the windows in
   both tray walls and the shared ladder; along the tray's front, tied to the
   two anchors at its front right (a cable tie through each one's tunnel),
   clear of the chain foot's reach ([cabling.md](cabling.md)); the row feed
   goes into the row's first bay.
4. **Drawer**: its front first.  Plug the display's SH lead, feed the lead
   through the window from the front, then the module, a little raised so the
   plug clears the window's bottom edge, its stand-offs onto the frame's bars:
   4 × M2×5 from behind (each pierces the skin over its hole).  The front
   against the drawer's walls, a PT 2.3×8 either side from inside the drawer,
   through the post at the wall's front end into the front (before the plate);
   the lead down into the right gap, along the right wall and through the
   port wall's foot into the rear bay.  With `drawer.detent: printed` instead
   of the magnets, free the tray's detent tab: a knife down each of the three
   slits round it, through the skin at their bottom.  The rear bay takes either standing DATA
   board, the DATA ×6 or the DATA ×4 v2, in the printed `x4_cradle`: an M3 heat-set insert
   into each of the drawer's three Ø8 DATA ×4 bosses, the cradle onto them
   (3 × M3×8), the DATA lead up through the cable window at the rear right
   and into the board's rear PH, then
   the board slid down into the cradle's slots, receptacles towards the wall,
   until both latches click (the receptacles drop into the comb's U's).
   Then the strip on the comb, over the U's, and its 5 PT 2.3×8
   from above (a screwdriver with a shaft of 60 mm or more, between the
   port wall and the board).  To take it out, unscrew and lift the strip,
   unplug the lead from its PH
   first (the plug stands above the drawer's 16 mm rear wall; left plugged,
   the lead needs ≈ 75 mm of slack), then press both latches back and lift
   the board.  To convert a bay, swap the board; the drawer stays.  Slide the drawer
   in from the front onto the tray's ledges (its rear flange under the guide
   lips), engage the foot in the rear groove and lock it with the M2.5 from
   inside the rear bay (PT 2.3×8); then the stop screw (PT 2.3×8) through the left guide lip.
5. **Plate + board + short cable**; the bay's printed label (or 12 mm tape) in
   the front recess.
6. Optional, once the bay is validated: print its rear bay's cover
   (`cover_box4`, over the standing DATA board)
   and press it on: lips over the port wall's front face first, then the rear
   edge down until both tabs click.

A **sled or fixed bay** (`mount: sled` / `fixed`) skips steps 2 and 4: no chain,
anchor (nor its two inserts), foot or magnets.  The DATA board goes into the
`drawer_block` as into a drawer's rear bay; the DATA lead (the same 50 cm PH 8)
runs from J7 back along the plenum and up through the block's window into its
PH, its slack coiled in the plenum.  Slide the
block in onto the ledges to the rear (its flanges under the guide lips) and lock
it: 2 × PT 2.3×8 down through the guide lips and its flanges into the ledges,
at the holes level with them.  Then the `drawer_sled`, and the stop screw; for a
fixed bay, 2 × PT 2.3×8 more through the lips into the sled's flanges.

To take a tray out: push its barb in through the ladder's window with a pen
tip, from the rack's side, and slide the tray forwards.  A left-latched tray's
barb clicks into a second window 40 mm further on: push it again.  A tray with
a bay on its latch side: take that bay's tray out first, then reach the window
from the empty bay.

## 5. Power

The power box ([mechanical.md](mechanical.md#power-box)):

1. Heat-set the 4 inserts in the hub standoffs, from above (the box is open: the iron reaches
   each standoff, 13.6 mm down, ≥ 4.7 mm from the walls).
2. Lower the hub straight in, its USB-C PD input towards the rear wall, and screw the 4 M3×12
   male-female hex spacers through its holes into the inserts (by hand or with pliers: the row
   connector next to the front-left hole leaves no room for a 5.5 mm socket).
3. Lid on: its rim inside the walls, 4 × M3×8 into the spacers.
4. Lift the box over the floor plate's front lip under A1 and let its sockets
   drop over the bosses.  Lift its left front corner over the front clip's
   leg too, or put the clip on after the box.
5. The charger's 5 A e-marked USB-C cable into the rear port, out of the back
   through the base brace, to a dedicated single-port USB PD charger (100 W at
   20 V by default, [power.md](power.md#the-charger)).

On first power-up, check the front **PD** LED: breathing = contract in place,
steady = the charger can't give what was asked, flicker = a fault.  Rows stay
off until the controller's firmware turns them on; with it running, check that
every row's ON LED lights.  Then plug the row feeds through the left base
ladder's window, run them up the left side and into each row's first node.

## 6. Cameras (optional)

At the bench:

1. The pod board on its two standoffs behind the frame, LEDs down, against
   the baffle, and the clear window under it, matte face out (2 × PT 2.6×14
   up through its posts and the board).
2. The Mega's case up into the frame, lens down, its XH to the open side.
   The printed screw down through the plate from the ceiling side into its
   tripod thread; tighten it with a coin until the case sits flat against the
   plate.

At the rack, the bay's drawer pulled out (a closed drawer and its DUT cable
leave no room for the hand):

3. The pod under the ceiling, 2 × M3×8 into the front-left and rear-right
   camera inserts (the tray above, or the cap plate: its front-right square).
4. The XH → Dupont cable onto J2 by name and into the Mega's side.  Only now:
   the XH plug sits right under the front-left screw.
5. The lead ([cabling.md](cabling.md)) into the bay's own node (J6), back
   through the plenum and the tray's rear slot, straight up behind the tray,
   forwards under the ceiling (a cable tie every ~5 cm) and into the board's
   J1.

To change the camera: unplug the XH and J1, take the pod down (2 × M3), and
turn the screw out.

## 7. Bring-up

The first boards, one checklist each, in order: [bring-up.md](bring-up.md).

Per node: SERVICE on → laptop on the PC port → flash → SERVICE off.  Then
`usbip list -r bay-<id>.local`.  See [firmware.md](firmware.md).  With a
camera: focus its lens on the plate from the bay page's live view, then
lock the nut ([firmware/README.md › Camera](../firmware/README.md#camera)).

**First boards: measure** (from the PCBA review, [pcba-review.md](pcba-review.md)):
- JLC's placement preview, before paying: the side LEDs and U1 (CH224A) on the hub, SW3's pegs in
  their holes on the node (drills shown).
- Hub, on two or three PD chargers (a 140 W EPR one, a 100 W, a 65 W): it negotiates at plug-in with
  the hub's 150 µF on VBUS (C8 left off if one refuses); the CH224A's VHV pin (rated 32 V) at plug-in,
  through the 9 V → 28 V step and when a loaded row is cut (stay at 20 V if it passes 31 V); the AP2112K's temperature through a long Wi-Fi transfer in the closed box; the In2
  VRACK band's temperature at the full 5 A (a thermal camera on the board's bottom); a row shorted
  at the end of its lead: OUT not below −0.3 V (D4x), the other rows unaffected.
- Node: F1's margin in a warm rack, camera and light on; the +3V3 load step (the AP2114H, stable on
  ceramics); the I²C rise time with a DATA ×4 on the lead (under 300 ns at 400 kHz).
