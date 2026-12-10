# Rack bus protocol

The messages the power hub (the rack controller) and the bay nodes exchange on
the rack's CAN bus.  The wiring, the star topology and the POS token's
circuit are the hardware contract in [can.md](can.md); this page is the
firmware contract on top of it.  Both firmwares use one header for it,
[`firmware/common/include/hwtr/rack_proto.h`](../firmware/common/include/hwtr/rack_proto.h).

> **Status: protocol version 1**, implemented in
> [`firmware/common/lib`](../firmware/common/lib/) (`rack_proto.c`, the hub's
> `rack_hub.c`, the node's `rack_node.c`) and tested on a simulated rack
> on native_sim ([`firmware/common/tests/rack_bus`](../firmware/common/tests/rack_bus/)):
> enumeration, a node rebooting, a late node, a node busy while it is
> enumerated, a dead node, a lost node, a lost HELLO, a retried command, a
> row switched off, board memory messages.

## Basics

| | |
|---|---|
| Bus | classic CAN 2.0A (11-bit identifiers), 250 kbit/s, 8-byte frames (the ESP32-S3's TWAI has no CAN FD) |
| Node id | `row × 16 + position`: rows A–D are 0–3, positions 1–15 from the hub outwards.  C3 → `0x23`.  `0x00` is the hub |
| Identifier | `function << 7 \| node id`, as CANopen does: a function's frames from every node share a range, lower ranges win arbitration |
| Byte order | little-endian; voltages in mV, currents in mA (`0xFFFF`: no reading) |
| Version | every frame that announces a node carries the protocol version (1); a hub ignores the STATUS frames of a node that speaks a newer major version and shows it as "incompatible" |

## Frames

| Identifier | Function | From → to | When |
|---|---|---|---|
| `0x000` | **BCAST**: rack-wide command | hub → all | on event |
| `0x080 + id` | **ALERT**: DUT fault | node → hub | on event |
| `0x100 + id` | **CMD**: command to one node | hub → node | on request |
| `0x180 + id` | **REPLY**: answer to a CMD | node → hub | after each CMD |
| `0x200` | **RACK**: the hub's state (contract, rows) | hub → all | every 1 s |
| `0x280 + id` | **STATUS**: node state, the heartbeat | node → hub | every 1 s |
| `0x300 + id` | **INFO**: IPv4, firmware version | node → hub | every 10 s and on change |
| `0x380 + id` | **GRANT**: the bay's power grant on its DATA lead | hub → node | every 1 s |
| `0x600 + id` | **MEM_UP**: a piece of a board memory message | node → hub | when a board record changes or moves |
| `0x680 + id` | **MEM_DOWN**: a piece of a board memory message | hub → node | in answer |
| `0x700`–`0x77F` | **ENUM_REQ**: a node without an address (low 7 bits from its MAC) | node → hub | enumeration |
| `0x780 + id` | **HELLO**: address taken | node → hub | enumeration |
| `0x7F0` | **ENUM_ASSIGN**: here is your address | hub → node | enumeration |

### BCAST `0x000`

| Byte | |
|---|---|
| 0 | opcode: `0x01` ADDR_RESET (every node forgets its address and lowers POS_OUT), `0x02` ENUM_POLL (a node with POS_IN high and no address sends ENUM_REQ now) |

### ENUM_REQ `0x700 + h`, ENUM_ASSIGN `0x7F0`, HELLO `0x780 + id`

`h` = `(MAC[3] ^ MAC[4] ^ MAC[5] ^ (MAC[2] >> 1)) & 0x7F`.  Only one node at
a time should be asking, but two nodes that reboot together in two rows
would otherwise send the same identifier with different data: CAN cannot
arbitrate that (endless bit errors).  With identifiers from the MAC the
lower one wins and the other retries.

| Byte | ENUM_REQ | ENUM_ASSIGN | HELLO |
|---|---|---|---|
| 0–5 | the node's MAC | the MAC it is for | the node's MAC |
| 6 | protocol version | node id | protocol version |
| 7 | why: 0 POS rose, 1 at boot, 2 poll, 3 retry | protocol version | 0 |

### STATUS `0x280 + id` (every second: the heartbeat)

| Byte | |
|---|---|
| 0 | flags: bit 0 DUT powered, 1 DUT fault (current limit or latched off), 2 SERVICE, 3 classic mode, 4 USB device enumerated, 5 USB/IP client attached, 6 network up, 7 a console client is connected |
| 1 | counter, +1 per STATUS (a reset shows as a jump) |
| 2–3 | DUT bus voltage, mV |
| 4–5 | DUT current, mA |
| 6 | flags: bit 0 the bay is reserved (access lease), 1 the bay has a camera, 2 someone is watching it (a stream or a snapshot under way); bits 3–4 the DATA board on the bay's lead: 0 none, 1 DATA ×4, 2 DATA ×6, 3 something that is neither; older nodes send 0, a hub ignores bits it does not know |
| 7 | DATA ports waiting for power: wanted on, kept off by the bay's grant (older nodes: 0) |

Node v1.0: bytes 2–5 read the DATA lead's supply, DATA_VIN (20–28 V), after the eFuse.

### INFO `0x300 + id`

| Byte | |
|---|---|
| 0–3 | IPv4 address, network order (0.0.0.0 without one) |
| 4 | protocol version |
| 5–7 | firmware version: major, minor, patch |

### ALERT `0x080 + id`

| Byte | |
|---|---|
| 0 | code: `0x01` DUT in current limit, `0x02` DUT switched off by a fault |
| 1–2 | DUT current, mA |

### CMD `0x100 + id` and REPLY `0x180 + id`

| Byte | CMD | REPLY |
|---|---|---|
| 0 | opcode | opcode |
| 1 | sequence number | the same |
| 2… | arguments | result: 0 done, 1 unknown opcode, 2 refused, 3 failed |
| 3–4 | | errno, when it failed |

| Opcode | | Arguments |
|---|---|---|
| `0x01` | DUT power | byte 2: 0 off, 1 on, 2 cycle; bytes 3–4: off time of a cycle, ms (0: the node's default) |
| `0x02` | DUT reset pulse | bytes 2–3: ms (0: default) |
| `0x03` | DUT into its bootloader | |
| `0x04` | identify: blink the node's LED | byte 2: seconds (0: stop) |
| `0x05` | reboot the node | |
| `0x06` | send INFO now | |

A node answers every CMD it receives, within 100 ms; the hub retries twice
without an answer, with the same sequence number (a node does not repeat an
action for a repeated sequence number).

### RACK `0x200` (every second, from the hub)

| Byte | |
|---|---|
| 0 | flags: bit 0 PD contract in place, 1 EPR, 2 rows shed for power |
| 1–2 | contract voltage, mV |
| 3–4 | contract current, mA |
| 5 | rows on (bit 0 = A) |
| 6 | rows in fault |
| 7 | counter |

### GRANT `0x380 + id` (every second, from the hub, after RACK)

| Byte | |
|---|---|
| 0–1 | power the bay may draw on its DATA lead (DATA_VIN), mW |
| 2 | what sets it: bit 0 the row's eFuse, bit 1 the charger's contract |
| 3 | 0 |

The hub sends one to each node with an address on a powered row: the
smaller of an equal share of the row's eFuse (`CONFIG_HUB_ROW_LIMIT_MA`,
1.6 A) and of the rows' budget among the bays of the powered rows, both
less the budget margin, at the contract's voltage, less what the node
draws itself (`CONFIG_HUB_NODE_OWN_MW`, plus `CONFIG_HUB_CAMERA_OWN_MW`
when its STATUS says it has a camera).  100 W at 20 V with 12 bays, four a
row: 1.6 A × 90 % × 20 V / 4 = 7.2 W, less 1.8 W, 5.4 W.

The node switches its DATA ports on only within the grant and sheds the
last one switched on when the bay goes over it; without a GRANT for 3 s
(no hub, or an older one) it keeps to its own limit.

### MEM_UP `0x600 + id`, MEM_DOWN `0x680 + id` (board memory)

The hub keeps every bay's board records (target, runner, probe, console,
name, icon), by the board's USB vendor ID and serial number, so a board's
record follows it to another bay.  A message is up to 256 bytes, sent in
pieces of 7: byte 0 is the piece's index, with bit 7 set on the last one.

| Message | | |
|---|---|---|
| PUT `0x01` | node → hub | here is a record this node holds; flags: bit 0 the user just set it, bit 1 its board is plugged in here (also sent when the board is plugged in or out) |
| GET `0x02` | node → hub | a board without a record on this node: has the rack one? |
| FORGET `0x03` | node → hub | its target was cleared |
| RECORD `0x81` | hub → node | the rack's record for a board this node asked about, or holds an older copy of |
| DROP `0x82` | hub → node | another bay holds this board's record now |

A message is its type, its flags, the vendor ID (2 bytes) and the serial
number with its NUL; PUT and RECORD add the product ID (2 bytes), the
console map flag (1 byte), then the target, runner, probe, console, name
and icon, each with its NUL.

A board's record is held by one bay at a time.  The hub keeps the last one
set, and hands it to the bay where the board is plugged in; the bay that
held it before gets a DROP.  A node that gets an address sends a PUT for
each record it holds (5 s later, then one every 20 ms), so the hub learns
them after it restarts.  When a board is plugged in or out, its node sends
a PUT with bit 1 set or clear: the hub notes when each board was last
plugged in.  The hub keeps 64 boards (`CONFIG_HUB_MEM_BOARDS`)
in flash; the one set or moved longest ago goes first.

## Enumeration

The POS token runs along each row (can.md › Addressing): a node sees POS_IN
high only once every node before it has an address, so only one node at a
time can be asking.

```
hub                                   node A1                  node A2
 │ rows off, POS low                   │                        │
 │ row A on (eFuse), wait 2 s          │ boots, POS_OUT low     │ boots, POS_OUT low
 │ POS_A high ───────────────────────► │ POS_IN high            │
 │ ◄──────────── ENUM_REQ (MAC, why 0) │                        │
 │ ENUM_ASSIGN (MAC, 0x01) ──────────► │                        │
 │ ◄─────────── HELLO 0x781 (MAC)      │ POS_OUT high ────────► │ POS_IN high
 │ ◄────────────────────────────────────────── ENUM_REQ (MAC)   │
 │ ENUM_ASSIGN (MAC, 0x02) ───────────────────────────────────► │
 │ ◄─────────────────────────────────────────── HELLO 0x782     │ POS_OUT high
 │ 200 ms, no ENUM_REQ: row A has 2 nodes; next row
```

**Node.**  It holds POS_OUT low from reset until it has an address.  It
sends ENUM_REQ when POS_IN rises (debounced, 2 ms), at boot when POS_IN is
already high, and on ENUM_POLL, but only while POS_IN is high and it has no
address; it repeats it every second until it is answered.  On an
ENUM_ASSIGN for its MAC it takes the id, sends HELLO from it, then raises
POS_OUT.  It keeps the address until ADDR_RESET or a reboot (not in flash:
the position is the truth).

**Hub.**  Rows are enumerated one after the other, with every POS low but
the row's own; POS goes up on every enumerated row at the end.  It waits
2 s after turning a row on (the nodes' boot), then 200 ms per position for
an ENUM_REQ, then sends ENUM_POLL and waits 200 ms more before it declares
the row done, and 50 ms for the HELLO after an ENUM_ASSIGN (three tries).
POS stays low on rows that are off: no current into an unpowered node.

**Re-enumeration.**  An ENUM_REQ outside an enumeration means a node
rebooted, or one was plugged in: the hub then lowers every POS, sends
ADDR_RESET and enumerates every powered row again.  Ids depend on positions
only, so every node gets its id back; the whole rack takes well under a
second.  The same happens when a row is turned on.  If the node that asked
got no address (busy when its turn came, it missed the poll), the hub
enumerates again 1 s later, up to three times.

## Errors and timing

| Case | What happens |
|---|---|
| A node stops sending STATUS for 3.5 s | the hub marks it lost (power cut, crash, cable); it comes back through ENUM_REQ |
| No HELLO after three ENUM_ASSIGNs | the hub marks the position failed and stops that row: the nodes after it cannot get POS (as with a dead node, can.md) |
| A node without CAN firmware | it never asks and holds POS_OUT low: the row stops there |
| Two frames with the same identifier | per-node ranges have one owner each; two ENUM_REQs differ by their MAC-derived identifier (a 1-in-128 clash only if two nodes ask at the very same moment, and they retry with a MAC-derived jitter) |
| The node that asked gets no address | the hub enumerates again 1 s later, up to three times: a node busy at boot (flash work) can miss its turn and the poll |
| A STATUS from an address the hub did not give | the hub rebooted while the nodes kept theirs: it enumerates again |
| Bus off | the TWAI recovers by itself (128 × 11 recessive bits); both sides count it |
| CMD without REPLY | two retries 100 ms apart, then "no answer" to whoever asked |

Bus load: 16 nodes × (STATUS and GRANT every second + INFO every 10 s)
plus the RACK frame is ≈ 35 frames per second, about 2 % of the bus at
250 kbit/s.  Board memory messages come in short bursts: up to 37 frames
for a full record, once a record changes or its board is plugged in or
out, and for every record a node holds when it joins.
