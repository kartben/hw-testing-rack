# Bring-up: the first boards

What to check when the v1.0 boards arrive, and in which order.  One short
checklist per board; each takes the board from the bag to working in the
rack.  The expected values are the design's: no board has been measured yet,
so the first one sets the reference for the second.

| Order | Board | Checklist | Needs |
|---|---|---|---|
| 1 | Power hub | [bring-up/power-hub.md](bring-up/power-hub.md) | a USB-C PD charger |
| 2 | Bay node | [bring-up/bay-node.md](bring-up/bay-node.md) | a bench supply, then the hub |
| 3 | Camera pod | [bring-up/camera-pod.md](bring-up/camera-pod.md) | a working node, an Arducam Mega |
| 4 | DATA ×6 | [bring-up/data-port-x6.md](bring-up/data-port-x6.md) | a bench supply; a working node (its firmware drives the board since 2026-11-11, tested in simulation only) |
| 5 | DATA ×4 | [bring-up/data-port-x4.md](bring-up/data-port-x4.md) | a working node |
| 6 | The rack bus | [bring-up/rack.md](bring-up/rack.md) | the hub and two nodes |

The order adds one unknown at a time: the hub needs nothing else, the node
runs from a bench supply before it meets the hub, and the three other boards
hang off a node that already works.

## Every board, the same five stages

1. **Look.**  Compare the board with its render in `electronics/<board>/docs/<board>-top.jpg`.
   Check the pin-1 mark of every IC, the stripe of the electrolytic capacitor, the LEDs and the
   diodes.  The order asked the fab about the rotation of the QFN and SOT-23-6 parts: look at
   those first, and stop if one is turned.
2. **Measure with no power.**  Ohmmeter between each supply pad and GND, on the labelled test
   pads of the bottom face.  A reading that starts low and climbs is a capacitor charging: fine.
   A steady reading under 10 Ω is a short: stop.  Write the readings down.
3. **First power, current limited.**  Bench supply with the limit the checklist gives, or the
   source it names.  Check each rail on its pad before plugging anything else in.
4. **Flash, then ask the firmware.**  The shell and the status page report what the board sees.
5. **Load it.**  The checks that need a load, a DUT or a second board.

Do the whole checklist on the first assembled board before powering the second.  The three
bare PCBs of each order are for comparing a doubtful reading with a board that has no parts.

## What you need

- a multimeter with a continuity beeper, a magnifier;
- a bench supply, 0–30 V, with a current limit;
- a USB-C PD charger of 65 W or more, and USB-C cables;
- the leads: a row lead (JST PH 6), a DATA lead and a camera lead (JST PH 8, both "Same direction");
- a 3.3 V USB-UART adapter with probe clips (for the node's shell before it is on Wi-Fi);
- a Linux machine with the firmware workspace ([firmware/README.md › Building](../firmware/README.md#building));
- a USB device to plug into the DATA ports (a memory stick, a dev board), and a 47 Ω 10 W resistor as a row load.

## Firmware to build before the boards arrive

```bash
west build --sysbuild -b power_hub/esp32s3/procpu -d build-hub hw-testing-rack/firmware/power-hub
west build --sysbuild -b bay_node/esp32s3/procpu  -d build-bay hw-testing-rack/firmware/bay-node -- -DEXTRA_CONF_FILE=wifi.conf
```

`wifi.conf` (from `firmware/bay-node/wifi.conf.example`) puts the node on Wi-Fi at its first
boot, so its page and its telnet shell answer without the UART pads.

## One irreversible step

Each ESP32-S3 module gets one eFuse burnt (`DIS_USB_OTG_DOWNLOAD_MODE`,
[firmware.md › Programming](firmware.md#programming)).  It cannot be undone.  Do it last,
on a board that passed everything else, and only on boards that will go into the rack.

## What the bench finds

v1.0 is frozen ([electronics.md › Revisions at the fab](electronics.md#revisions-at-the-fab)).
A fault found here is written in the table below and fixed in the next revision of that
board.  A bodge on a v1.0 board is noted here too, with the board it was done on.

| Date | Board (which one of the two) | Step | Found | Done on the board | For the next revision |
|---|---|---|---|---|---|
| 2026-12-03 | Bay node (MAC …54:64) | 4 | Status LED colours wrong, bright white in a colour test.  Zephyr's WS2812 driver sent a 0 bit 400 ns high; this WS2812B-2020-V6 wants 220–380 ns.  At 300 ns every colour is right.  +3V3 was 3.298 V: the supply is not the cause | nothing | nothing on the board.  Firmware: `zephyr/patches.yml` carries the 300 ns fix (zephyrproject-rtos/zephyr#128194) |
| 2026-12-03 | Bay node (MAC …54:64) | 4 | SERVICE on with the firmware running: the LED turns yellow but no USB port appears, at boot or after sliding SERVICE off and on.  The ROM loader (BOOT + RESET) and firmware without the USB host do appear | nothing | nothing on the board.  Firmware: `usb_host_release_phy()` does not give the PHY back to the USB-Serial-JTAG (open) |
| 2026-12-03 | Bay node (MAC …54:64) | 4 | No Wi-Fi with the node firmware (`0.0.0.0` at the hub), with `wifi.conf` right; `wifi cred auto_connect` by hand connects at −54 dBm.  The firmware skipped the connection when no network was stored, and Zephyr never stores the `wifi.conf` one.  Fixed: the node joins at boot | nothing | nothing on the board.  Firmware: fixed in `firmware/common/lib/net.c` |
| 2026-12-03 | DATA ×4 (first) | 5 | U11 (an RP2350**B**, revision **A4**) ran no RAM image built with pico-sdk 2.0.0: gusmanb's analyzer, a USB hello and a GPIO25 LED image all left BOOTSEL and stopped, whoever loaded them (the node, UF2 drag-and-drop, `picotool load -x`); +1V1, RUN and BOOT stayed as in BOOTSEL.  Built with pico-sdk 2.2.0, the hello runs and the analyzer enumerates (1209:3020) | nothing | nothing on the board.  Firmware: the analyzer built with pico-sdk 2.2.0 ([firmware.md › Open items](firmware.md#open-items)) |
| 2026-12-03 | DATA ×4 (first) | 4 | With an M5StickC Plus (it has a battery) on port 3, the node switched the DATA lead off and then refused to switch it on again: SCL or SDA held low; once, the board came back with its hub but none of the devices behind it.  With the M5Stick unplugged it switches on, and U11 takes the analyzer from the node in 58 ms.  Likely back-feed through port 3 keeping part of the board up (the X2 check of [electronics.md › Bring-up measurements](electronics.md#bring-up-measurements)) | nothing | to measure: +5V and +3V3 with the lead off and a powered board on a port |
| 2026-12-03 | DATA ×4 (first) | 4 | The port LEDs (D101…D401, green) are far too bright.  Each takes ≈ 2.4 mA through its 1k from the port's 5 V, and this LED (KT-0805G) gives 430 mcd at 5 mA.  They hang on the port's switch: firmware cannot dim them.  Until then the cover box (`cover_box4`) keeps a 0.8 mm skin over each LED instead of an open window | nothing | R114, R214, R314, R414: 10k (≈ 0.24 mA), tried on one port first.  DATA ×6: the same LED and 1k (R114…R614) |
| 2026-12-03 | Bay node (MAC …cd:0c) | 5 | An FRDM-MCXN947 on DATA ×4 port 1: its MCU-Link (CMSIS-DAP V3.172) attaches over USB/IP to a Linux client and its console reads, but pyOCD loses step at connect.  At full speed the MCU-Link takes each 64-byte USB packet as a whole command, yet announces 512-byte packets: a 128-byte write holding two commands gets two answers, and a command of exactly 64 bytes runs with no zero-length packet.  The node passes the packets as they are.  With pyOCD's commands capped at 64 bytes, blinky (30 KB) flashes in 18 s, 22 s with the connection; 2.5 s with the probe plugged straight into a Mac | nothing | nothing on the board or in the node firmware: the tools must keep to 64-byte DAP packets with this probe at full speed |
| 2026-12-03 | DATA ×4 (first) | 5 | First capture on hardware: an FRDM-MCXN947's D9 (blinky toggling every 10 ms) on port 1's P1, routed to bus A with `bayctl wire B1 A=1:P1`.  `bayctl capture B1 --ch A --rate 1M --duration 100ms --trigger A:fall` reads 11.2 and 11.3 ms half-periods (44.4 Hz, 50 %).  The 20 % before the trigger is not real: a flat low 17.6 ms long, where the line toggles every 11.2 ms.  The analyzer was armed 2.4 ms before the fall, and the PWM decoder reads that stretch as a 73 Hz period | nothing | nothing on the board.  Firmware or tools: samples from before the analyzer was armed stay in the pre-trigger part (open) |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | A NUCLEO-H563ZI on DATA ×4 port 1: its STLINK-V3 (0483:374e) attaches over USB/IP but no tool can use it.  At full speed it gives a stub configuration, one interface ("ST-Link FS") with no endpoints; ST answers commands on the high-speed interface only.  Every STLINK-V3 does this, so most current Nucleo and Discovery boards | nothing | nothing on the board: USB/IP is full speed (the ESP32-S3).  An STLINK-V3 board is flashed in classic mode, or through its MCU's own USB (DFU) |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | Classic mode at high speed: a Mac on B1's PC port sees the DATA ×4's hub (USB2517) and the NUCLEO-H563ZI's STLINK-V3 at 480 Mb/s, the analyzer at 12 Mb/s.  probe-rs 0.24 flashes Zephyr's blinky (21 KB) in 0.31 s, 0.35 s with the connection; the first time, from the board's factory demo, 3.7 s.  That blinky then waits for the 8 MHz clock from the STLINK-V3 (HSE bypass), which does not come, even after power-cycling the port; built on the HSI it runs and prints on the ST-LINK's console | nothing | nothing on the board.  Check the MCO setting of that STLINK-V3 (STM32CubeProgrammer, "MCO Output") before using the board in CI |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | The USB/IP client's share of the latency.  The FRDM-MCXN947's blinky (30 KB) flashed over USB/IP with the same script (image to RAM, one program call, 64-byte DAP packets), from two clients on the same Wi-Fi: a Mac through Docker Desktop's VM, and a Linux PC with no VM (zephyrbox).  With DAP commands sent one at a time: 14.3 s from the Mac, 12.9 s from Linux.  With commands queued (async): 9.8–10.0 s and 8.0–8.3 s.  The gain is in the RAM load, the phase with the most round trips (3.8 s → 2.4 s); the connection stays at 3 s on both | nothing | nothing on the board.  CI: run the USB/IP client on Linux, not in a VM; a wired client still to measure |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | `bayctl import lab` refused by the node: "400 bad JSON" for B1.1's target.  bayctl sent `null` for the fields the lab entry left unset (runner, probe id), and the node's JSON parser refuses `null` in any field (`board`, `runner`, `pin` tried); the node simulator accepted it | nothing | nothing on the board.  bayctl now leaves unset fields out; the simulator refuses `null` as the node does |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | The rack's twister path from a Linux CI host (zephyrbox) to a XIAO ESP32-S3 on DATA ×4 port 1, over USB/IP.  `bayctl prepare` attaches it in 2.5 s.  esptool's reset into the ROM loader and its hard reset keep the device attached (no re-enumeration).  141 KB written in 1.1 s (1.0 Mbit/s), `west flash` 4 s, a whole test 7 s.  bayctl was in the way three times: twister refused the whole map (one entry without `runner` or `id`, here a port whose target has no runner); `BAYCTL_USBIP` still went through `sudo`; and twister read the console while esptool flashed through the same port ("Invalid head of packet") | nothing | nothing on the board.  bayctl: `runner` and `id` in every entry, `BAYCTL_USBIP` run as given, `flash_before: true` for esp32 boards |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | The XIAO ESP32-S3's console (its USB-Serial-JTAG) over USB/IP came slowly and lost bytes: 2.2 KB in 2.4 s, in bursts of exactly 16 bytes.  Every run lost a bootloader line, and 2 of 6 twister runs stopped after "SUMMARY START" until the timeout, the device still attached.  Zephyr's driver on the ESP32 sends each console byte in a packet of its own, and drops its output once the host has not read for 50 ms.  The node read the port only while one of the client's reads was waiting, and Linux keeps 16: 16 bytes per Wi-Fi round trip, and output lost whenever a round trip took over 50 ms.  The node now reads this port ahead, as it does the serial converters, on its CDC data interface only (not the JTAG one): the whole 2.26 KB in 0.3 s, nothing lost in 11 runs; twister 5/5 lazy, 4/4 eager, 4.5 s a test | nothing | nothing on the board.  Node firmware: fixed (`src/usb_host.c`, and the USB/IP read-ahead chosen per interface in `zephyr/patches.yml`) |
| 2026-12-04 | Bay node (MAC …cd:0c) | 5 | The DATA ×4's VREFs, read by the co-processor's ADC (`firmware/coproc`): an MCXN947's 3.3 V on port 1 reads 3.10 V, unwired ports 0.49–0.56 V (pins held open, under 0.65 V).  A node reboot or reflash leaves the co-processor running its old image: only a power cycle restarts it.  After a power cycle from the power hub (`bayctl hub node B1 power-cycle`) the node saw the USB2517 but no device behind it (neither the XIAO nor the co-processor, still none after a port's power cycle) until a node reboot.  That command cycles DATA_VIN only; the node keeps running.  When the hub left, the node's USB host started the old hub's interrupt transfer again on the empty port, where it never ended.  The hub came back at the same address and found that endpoint busy for good, so it never reported a port change | nothing | nothing on the board.  Node firmware: it restarts the co-processor by its RUN now (`bayctl coproc restart`, and after a new image), loaded in 58 ms.  The hub's devices: fixed, the USB host starts no transfer while its port is empty (`zephyr/patches.yml`, DWC2).  5 power cycles from the hub in a row, the XIAO and the co-processor back each time; `bayctl prepare B1.1` attaches in 2.8 s |
| 2026-12-04 | DATA ×6 (first) | 4 | First run on hardware, on node B1 (…cd:0c) in place of the DATA ×4, the bench-supply stage skipped.  Taken for a DATA ×6 at the first probe: six ports, its USB2517, port 1 on hub port 6 and port n on n − 1, every port on, 71 mA at 19.9 V with nothing plugged in.  Ports 1–3 read 5.10 V, 4–6 5.05 V (its two bucks).  Ports 5 and 6 could not be switched from the page or bayctl (404): the node defined `/api/ports/<n>/power`, `/reset`, `/boot` and `/board` for ports 1–4 only | nothing | nothing on the board.  Node firmware: those resources for six ports (`web.c`, `BOARDS_MAX`) |
| 2026-12-03 | Power hub (first) | rack | A node plugged into a row that is on trips that row's eFuse for a moment (2 to 4 FLT events); the node then starts.  `hub row A cycle` with one node on the row: no FLT.  With two nodes: 2 FLT events about 1 s after the row comes on, on row A and on row B; both nodes restart, take A1 and A2 and are on Wi-Fi within 25 s | nothing | what two starting nodes draw in their first second (C1, the buck, Wi-Fi, DATA_VIN at boot) against the row's 1.6 A limit: to measure on the row's IMON with a scope |

More to measure on the first boards, once they work: [electronics.md › Bring-up measurements](electronics.md#bring-up-measurements)
and [assembly.md › Bring-up](assembly.md#7-bring-up).
