# Print plates

`mechanical/plates/` holds one Bambu Studio project per print plate for the
first rack: A1 (DATA ×4 and the camera) and A2 (DATA ×6 and the slot bin)
side by side in one row.  They are laid out for a Bambu Lab H3C (330 × 320 mm
bed, Textured PEI plate).

To print one, open it in Bambu Studio, pick the filament's AMS slot in the
send window, and print.  Each project carries its process, its filament and
colour, a brim on the pegs, and a brim ear on each ladder hook's tip: peel
them off after printing.

Process: 0.20 mm Standard (0.16 mm for the power box, 0.12 mm for the camera
screw), with 3 walls, gyroid infill, X-Y hole compensation 0.1 mm, thick
bridges at 90 % flow and 25 mm/s, and sparse infill at 8000 mm/s².

| Plate | Parts | Filament | Copies | Time | g |
|---|---|---|---|---|---|
| `ladders_base_petg` | `ladder_base` ×2 | PETG black | 1 | 2 h 53 | 89.7 |
| `ladder_base_petg` | `ladder_base` | PETG black | 1 | 1 h 27 | 44.9 |
| `ladder_a_cap_petg` | `ladder_a`, `ladder_cap` | PETG black | 3 | 2 h 11 | 67.8 |
| `ladder_cap_petg` | `ladder_cap` | PETG black | spare | 0 h 38 | 18.1 |
| `braces_petg` | `brace_a`, `brace_base` | PETG black | 2 | 0 h 33 | 16.8 |
| `cradles_petg` | `x4_cradle` ×2, `x4_strip` ×2 | PETG black | 1 | 2 h 28 | 41.6 |
| `pod_petg` | `camera_pod`, `camera_screw` | PETG black | 1 | 0 h 48 | 16.9 |
| `pegs_petg` | `peg_cam` ×4, `peg_stop_h6` ×4, `peg_base_h6` ×2, `peg_base_h9` ×2, `peg_pin_d21_h9` ×2 | PETG black | 1 | 0 h 32 | 7.4 |
| `diffuser_petg_clear` | `camera_diffuser` | PETG clear | 1 | 0 h 05 | 1.1 |
| `clips_petg` | `clip_floor_left`, `clip_floor_middle`, `clip_floor_right`, `clip_cap_left`, `clip_cap_middle`, `clip_cap_right` | PETG black | 1 | 0 h 22 | 9.4 |
| `front_bars` | `front_bar` ×2 | PLA black | 1 | 1 h 10 | 48.0 |
| `covers_petg` | `cover_box4` ×2 | PETG black | 1 | 2 h 09 | 106.0 |
| `chain_petg` | `chain_anchor` ×2, `chain_foot` ×2, `chain_link` ×16, `chain_bar` ×16 | PETG black | 1 | 1 h 40 | 34.2 |
| `chain_test_petg` | `chain_anchor`, `chain_foot`, `chain_link` ×2, `chain_bar` ×2 | PETG black | test | 0 h 43 | 9.8 |
| `chain_closure_test_petg` | `chain_link_hinge_soft`, `chain_link_hinge_firm` | PETG black | test | 0 h 12 | 2.7 |
| `chain_slot_test_petg` | `chain_link_slot_1`, `chain_link_slot_1_2`, `chain_link_slot_1_4` | PETG black | test | 0 h 14 | 3.9 |
| `slot_bin_petg` | `slot_bin` | PETG black | 1 | 2 h 01 | 81.4 |
| `slot_bin_test_petg` | `slot_bin_test` ×3 | PETG black | test | 0 h 33 | 8.6 |
| `tray` | `tray` | PLA black | 1 | 3 h 30 | 121.2 |
| `tray_right` | `tray_right` | PLA black | 1 | 3 h 30 | 120.9 |
| `drawer` | `drawer` | PLA black | 1 | 1 h 24 | 54.3 |
| `drawer_fronts` | `drawer`, `drawer_front_plain` ×2 | PLA black | 1 | 2 h 24 | 87.6 |
| `drawer_fronts_seat_test` | `drawer_front_plain_catch`, `drawer_front_plain_notch` | PLA grey | test | 1 h 03 | 34.3 |
| `plate` | `plate` | PLA black | 1 | 2 h 13 | 57.8 |
| `floor_plate` | `floor_plate` | PLA black | 1 | 1 h 47 | 59.0 |
| `floor_plate_right` | `floor_plate_right` | PLA black | 1 | 1 h 47 | 59.0 |
| `cap_plate` | `cap_plate` | PLA black | 1 | 1 h 49 | 60.7 |
| `cap_plate_right_petg` | `cap_plate_right` | PETG black | 1 | 1 h 53 | 58.4 |
| `power_box` | `power_box_base`, `bay_label_a1`, `bay_label_a2` | PLA black + white | 1 | 2 h 15 | 64.4 |
| `power_box_lid` | `power_box_lid` | PLA black | 1 | 0 h 39 | 21.2 |
| **All** | | | | **46 h 37** | **1482** |

Times and weights are Bambu Studio's estimates.  "All" counts each plate as
many times as its copies.  Print `chain_test_petg` before `chain_petg`: one
short chain, to check that the links snap together, onto the anchor and into
the foot.  `chain_closure_test_petg` tries a bar on a printed hinge, soft (one
dot on the inner bar) and firm (two dots): lift its free end with a
fingernail, lay a wire in, push it shut; it should hold shut.
`chain_slot_test_petg` tries a slot between two lips for the lead's 24 AWG
wires (Ø 1.4 mm), 1 mm (one dot), 1.2 mm (two dots) and 1.4 mm (three
dots): press one wire at a time through the slot; it should go in and stay
in when the chain bends.
`slot_bin_test_petg` prints three pieces of the slot bin's wall, to break:
hold a piece's floor down at both ends, tie a string through the hole and
pull it square to the wall with a luggage scale until the wall breaks at its
foot.  The bin's walls break, pushed sideways at their top, at about 0.65
times that force at a rear corner and 1.5 times half-way along
(`slot_bin.scad` › `test_piece`).
`drawer_fronts_seat_test` prints two plain drawer fronts with teeth under
them, to hold the drawer shut: `catch` (pull to open) and `notch` (lift, then
pull).  Screw one onto a drawer in place of its front, load the drawer and
close it ([mechanical.md](mechanical.md#drawer-motion)).

After changing a part, rebuild its STL (`python tools/build.py stl`), then
the plates: `python tools/plates.py`.  `--slice` also updates the times and
weights (`mechanical/plates/plates.json`), and `--table` prints this table.
