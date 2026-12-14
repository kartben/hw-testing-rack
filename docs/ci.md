# Using the rack from CI

Every bay node exposes its DUT over the lab network (see
[`firmware/README.md`](../firmware/README.md)):

| What | How |
|---|---|
| DUT power, RESET, BOOT, data path | HTTP/JSON API, port 80: `/api/power`, `/api/reset`, `/api/boot`, `/api/mode`, `/api/status` |
| The DUT's USB device (debug probe + its virtual COM port) | USB/IP, TCP 3240: `usbip attach -r bay-<id>.local -b 1-1` |
| The DUT's UART on the AUX connector | RFC 2217 on TCP 4001 (baud set by the client), raw TCP on 4000, and the web page's console |
| Telemetry | Prometheus, `/metrics` |
| Who may use the bay | access rules per node, a reservation (lease) per CI job: [Access control](#access-control) |

[`tools/bayctl.py`](../tools/bayctl.py) wraps all of it for a CI host, and
writes the configuration of three test frameworks: a **Zephyr twister**
hardware map, **labgrid** environments (on the CI host, or a coordinator
with a dashboard) and a **PDUDaemon** (LAVA) configuration.  It needs
Python 3.10+ and PyYAML; `attach`/`detach` need the Linux `usbip` tool.

## Where the data comes from

The rack itself says what it holds; bayctl reads it at each run:

1. **The power hub** lists the nodes on its rack bus by position and address
   (`GET /api/status`).  bayctl finds the hub at `BAYCTL_HUB` (`host` or
   `host:port`), else `hub:` in `config/lab.yaml`, else `rack.<domain>`
   (`rack.local`).  A hub given an id is `rack-<id>.local`: name it in
   `config/lab.yaml`.  `BAYCTL_HUB=none` skips it.  The lookup gives up within a
   few seconds: with no hub, bayctl warns and goes on with the lab file alone.
2. **Each node** gives its slots (`GET /api/boards`): a one-board bay has one,
   named like the bay (`A1`), a DATA ×4 bay one per port (`B3.1` to `B3.4`, the
   node's port *n*).  A slot carries its **board target**, set on the node's
   page (or by `bayctl target`, or `bayctl import lab`, below) and kept in the node's flash: the
   Zephyr target (the `identifier` twister uses), the west runner, the probe
   id, the console (`usb`, `usb:NN`, `aux` or `none`) and whether it goes in
   the map.  It also carries the USB device in the slot now, its descriptor
   strings and its serial ports, and the device the target was saved for: a
   different board in the slot is flagged, and `hwmap` warns about it.
3. **`config/lab.yaml`** (per installation, git-ignored, optional; start from
   [`config/lab.example.yaml`](../config/lab.example.yaml)): overrides.  Per
   slot, `bays.<slot>.platform`, `runner`, `id`, `serial`, `console`, `ci`,
   `fixtures`, `product`, `baud` win over what the node says, and `role:
   analyzer` marks a DATA ×4 port that holds the bay's logic analyzer (kept out
   of the map).  Per node, `host:` (else the hub's address for that position,
   else `bay-<id>.<domain>`) and the ports.  Entries for slots the rack does not
   report (a node offline, or no hub) stand alone, as the example file does.
4. **`mechanical/boards/boards.yaml`, `zephyr:`**: defaults per board family
   (runner, twister `product`, notes), the family found from the target, or
   named by a lab entry's `board:`.

The console's path on the CI host is derived from the device's strings the
way udev names `/dev/serial/by-id` (systemd's `60-serial.rules` and its
`usb_id` builtin): `usb-<vendor>_<product>_<serial>-if<NN>`, plus `-port<P>`
for a USB-serial bridge (FTDI, CP210x, CH34x, PL2303); a missing manufacturer
or product string gives the VID or the PID instead, and characters udev does not
keep become `_`.  `console: usb` is the device's first serial port, `usb:02`
the one on interface 2.  The probe id is the slot's own, else the device's USB
serial number (for the `esp32` runner: the console's path).

```console
$ export BAYCTL_HUB=rack.local
$ python tools/bayctl.py list --probe
A1    nucleo-64           nucleo_g474re                      stm32cubeprogrammer  usb     192.168.1.61  VBUS on 92 mA
A2    nucleo-144          (no target)                        stm32cubeprogrammer  usb     192.168.1.62  VBUS on 88 mA
B2    giga-r1-display     arduino_giga_r1/stm32h747xx/m7     dfu-util             aux     192.168.1.78  VBUS on 210 mA
B3.1  xiao                xiao_esp32c3                       esp32                usb     192.168.1.79  VBUS on 41 mA
B3.3  -                   analyzer: gusmanb 6.0.0.1          -                    usb     192.168.1.79  [analyzer]  VBUS on 23 mA
...
```

## CI host setup (Linux)

* `usbip` and the client kernel module: `sudo apt install linux-tools-generic`
  (or your distro's `usbip`), `sudo modprobe vhci-hcd`, and add `vhci-hcd` to
  `/etc/modules`.
* `usbip attach` needs root: bayctl runs it through `sudo -n`, so give the CI
  user a NOPASSWD sudoers rule for the `usbip` binary only (or set
  `BAYCTL_USBIP` to another wrapper).
* The hub: `BAYCTL_HUB=<its address>` in the CI job's environment (or `hub:`
  in `config/lab.yaml`), unless `rack.local` resolves there.  The nodes are
  then reached by the addresses the hub gives; `bay-<id>.local` names (mDNS:
  `avahi-daemon` + `libnss-mdns`) or `host:` per bay only without a hub.
* The flashing tools of the boards you host (nrfutil, LinkServer, pyOCD,
  STM32CubeProgrammer, ...) and their udev rules, exactly as for boards plugged
  into the host directly: after `usbip attach` the probe is a local USB device.

Then give each slot its board target, once, on its node's page (the USB
devices card: Set board… or Edit under the device, for the target, the
runner, the probe id and the console; the dialog suggests targets from the
device's USB id, [firmware/README.md › Board targets](../firmware/README.md#board-targets)).  The node keeps it across
restarts and firmware updates, and it follows the board to another port of
the bay.  Bays whose board prints its console on a UART
rather than on the probe's virtual COM port (Pico 2, UNO R4 Minima, ...) get
console `aux` and three wires (TX, RX, GND) to the bay's AUX connector.  A
probe with several serial ports takes `usb:NN`, its interface number: the
by-id names after an attach show it.

```console
$ python tools/bayctl.py attach A3 --show
/dev/serial/by-id/usb-SEGGER_J-Link_001050012345-if00
```

## Backups: export and import

```console
$ python tools/bayctl.py export lab -o rack-targets.yaml
wrote rack-targets.yaml (9 slots)
$ python tools/bayctl.py import lab rack-targets.yaml          # every slot in the file
$ python tools/bayctl.py import lab rack-targets.yaml B3.2 A1  # or only these (B3: all of B3's)
```

`export lab` writes every slot's target as the nodes hold it, in the form of
`config/lab.yaml` (`platform`, `runner`, `id`, `console`, `ci: false` for a
slot out of the map) plus the device it is pinned to (`pin: {vid, pid,
serial}`).  `import lab` writes them back (`PUT /api/ports/<n>/board`, the
control right; refused while another host holds the port's lease), with that
pin: a restored slot still flags another board in it.  An entry without a pin
is pinned to the device in the slot now.  Any lab file with `platform:`
entries can be imported, a hand-written `config/lab.yaml` included.

## Zephyr twister

```console
$ python tools/bayctl.py hwmap -o rack-map.yaml
wrote rack-map.yaml (8 boards) and pre-scripts in rack-scripts
$ west twister --device-testing --hardware-map rack-map.yaml \
      -p nucleo_g474re -p wio_terminal -T samples/hello_world
```

Each entry of the map is one board (a bay's, or a DATA ×4 port's):

```yaml
- connected: true
  platform: nucleo_g474re
  product: ST NUCLEO-64 (MB1136 / MB1367) (bay A1)
  runner: stm32cubeprogrammer
  id: 003A00283133510837363734
  serial: /dev/serial/by-id/usb-STMicroelectronics_STLINK-V3_003A00283133510837363734-if02
  baud: 115200
  pre_script: /ci/rack-scripts/bay-a1-pre.sh
  script_param:
    pre_script_timeout: 90
  fixtures:
  - bay:A1
```

* **`pre_script`** runs `bayctl prepare <bay>` before every test: data path to
  USB/IP, DUT powered (a latched over-current is cleared), wait until the node
  has enumerated the DUT, `usbip attach` if needed, wait for the console tty.
  `hwmap --power-cycle` makes it power-cycle the DUT first, for a clean state
  every time.
* **AUX consoles** use twister's `serial_pty`: `bayctl pty <bay>` bridges the
  pty twister gives it to the node's raw AUX port.  Twister splits that command
  on spaces and commas, so keep the Python and repository paths free of both.
* **Probe ids.**  Every bay gets attached to the CI host, so two nRF DKs show
  up as two J-Links at once: the runner must pick its board.  The id is the
  slot's probe id, else the USB serial number of the device in the slot; for
  the `esp32` runner the serial port *is* the id, and bayctl fills it in
  (with `flash_before: true`: twister flashes the board, then opens its
  console).  `hwmap` warns about runners shared by boards without an id.
* **`fixtures: [bay:<id>]`** lets a test plan pin a test to one bay
  (`--fixture bay:A3`; a DATA ×4 port's also has `node:<bay>`); add your own
  per slot (`fixtures:` in `config/lab.yaml`).
* Slots without a target (warned, with the node's page to set it on), slots
  out of the map (the page's switch, or `ci: false`: e.g. the bay kept for a
  laptop in classic mode), analyzers and empty DATA ×4 ports stay out of the
  map.  A board without a console path (powered off when the map was made, no
  serial port on that interface, console `none`) is written with
  `connected: false` and a warning; `serial:` in `config/lab.yaml` gives one by
  hand.  A board that is not the one its target was saved for is written as it
  is, with a warning.
* **Offline**: with no hub and no node reachable, the map comes from the lab
  file's entries alone (the repository's CI job does this with
  `config/lab.example.yaml`).

## labgrid

Install labgrid in a venv of its own: it replaces pyserial with its fork.

```console
$ python3 -m venv ~/labgrid-venv && ~/labgrid-venv/bin/pip install labgrid pytest
```

labgrid drives the boards in two ways:

* **On the host that attaches them** (the CI host): tests run there, as
  twister does.
* **Through a coordinator**: each board is a place that people and jobs
  acquire, power, watch and flash from their own machine, with a web
  dashboard.

Both flash with `bayctl flash <bay> <build dir>`: the board powered and
attached to the host (`bayctl prepare`), then `west flash --no-rebuild` with
the board's runner and probe, as twister passes them.

### On the host

```console
$ python tools/bayctl.py export labgrid -o rack-env.yaml --west ~/zephyrproject/.venv/bin/west
```

The environment has one target per board (`bay-a2-1` for A2.1):

| | |
|---|---|
| Power | `ExternalPowerDriver`.  On runs `bayctl prepare <bay>`: the board powered and attached here.  Cycle runs `prepare --power-cycle`, off `bayctl power <bay> off`. |
| Console | The AUX UART: a `NetworkSerialPort` (RFC 2217, port 4001).  A USB console: a `USBSerialPort` found by the probe's serial number and interface; labgrid waits for it to be attached.  A `serial:` path from `config/lab.yaml`, or a device without a serial number: a `RawSerialPort`. |
| Flash | `WestFlashDriver` ([`tools/bayctl_labgrid.py`](../tools/bayctl_labgrid.py), in the environment's `imports:`): `bayctl flash`. |

[`tools/labgrid_tests/`](../tools/labgrid_tests/) powers a board on, opens
its console, flashes a build and waits for a line that only the new image
prints: the old image can print again before the flash replaces it, and a
probe keeps what it printed while the port was closed.  A boot banner of its
own does it:

```console
$ west build -b frdm_mcxn947/mcxn947/cpu0 zephyr/samples/hello_world -d build/hello -- '-DCONFIG_BOOT_BANNER_STRING="hello 42"'
$ python tools/bayctl.py lease A2.1 --for 30m
$ ~/labgrid-venv/bin/pytest --lg-env rack-env.yaml tools/labgrid_tests --bay A2.1 --build-dir build/hello --expect "hello 42"
$ python tools/bayctl.py release A2.1
```

* `west` finds its workspace from the current directory or `ZEPHYR_BASE`.
  The runners' tools (`openocd`, `LinkServer`, ...) must be on `PATH`, as for
  twister.
* A power cycle ends the board's USB/IP session, and with it its USB
  console's tty: cycle the power before opening the console.
* `export labgrid --flash-attempts 3` tries a flash again when its USB/IP
  session ends.
* With OpenOCD on STM32, an image that sleeps at once (hello_world) can fail
  `west flash` after it is written: OpenOCD cannot read a sleeping target.
  Build it with `-DCONFIG_STM32_ENABLE_DEBUG_SLEEP_STOP=y`, as test images
  are.
* Regenerate the environment when boards move.

### Through a coordinator

The coordinator, the exporter and the power server run on the host that
attaches the boards, and listen on 127.0.0.1 only.  Clients reach them over
SSH.  They all restart by themselves, at boot too.  On that host:

1. **bayctl's environment.**  The services, and the flashes clients run over
   SSH, call bayctl through
   [`tools/labgrid-host/bayctl-labgrid`](../tools/labgrid-host/bayctl-labgrid),
   installed as `~/.local/bin/bayctl-labgrid`.  It reads
   `~/.config/bayctl/labgrid.env`, which sets `BAYCTL_USBIP` when `usbip`
   runs in a container, `ZEPHYR_BASE`, and a `PATH` with `bayctl` and the
   runners' tools.
2. **Power.**  `bayctl power-server` serves PDUDaemon's HTTP API on
   127.0.0.1:16421.  Power on runs `bayctl prepare`; a cycle runs
   `prepare --power-cycle`.  It runs as a systemd user service:

   ```console
   $ cp tools/labgrid-host/bayctl-power-server.service ~/.config/systemd/user/
   $ systemctl --user enable --now bayctl-power-server
   $ loginctl enable-linger        # user services start at boot
   ```

3. **Leases.**  A place keeps other labgrid clients off its board, not other
   bayctl users.  To keep them off too, lease the board to this host
   (`bayctl lease A2.1 --for 7d`).
4. **Coordinator and dashboard.**  These come from
   [labgrid-plugins](https://github.com/tfcollins/labgrid-plugins).  Copy
   [`tools/labgrid-host/dashboard.local.yml`](../tools/labgrid-host/dashboard.local.yml)
   and [`nginx.local.conf`](../tools/labgrid-host/nginx.local.conf) into its
   `coordinator/` folder, then run there
   `docker compose -f docker-compose.yml -f dashboard.local.yml up -d --build`.
   On its first start, its API creates an admin account `analog`, password
   `analog`: change the password when you first sign in.
5. **Exporter.**  It shares each board's console (USB consoles through
   ser2net) and power with the coordinator:

   ```console
   $ docker build -t rack-labgrid-exporter -f tools/labgrid-host/exporter.Dockerfile tools/labgrid-host
   $ bayctl-labgrid export labgrid-exporter -o ~/labgrid/exporter.yaml
   $ docker run -d --name rack-labgrid-exporter --restart unless-stopped --privileged --net=host \
       -v /dev:/dev -v /run/udev:/run/udev:ro -v ~/labgrid/exporter.yaml:/exporter.yaml:ro \
       rack-labgrid-exporter -c 127.0.0.1:20408 -n rack /exporter.yaml
   ```

6. **Places**, one per board, named as its target (`a2-1`) and tagged with
   its bay and Zephyr target.  They are written by
   `bayctl export labgrid-places`, for labgrid's
   [`contrib/sync-places.py`](https://github.com/labgrid-project/labgrid/blob/master/contrib/sync-places.py):

   ```console
   $ bayctl-labgrid export labgrid-places -o places.yaml
   $ LG_COORDINATOR=127.0.0.1:20408 ~/labgrid-venv/bin/python sync-places.py sync places.yaml
   ```

7. **The clients' environment**, which needs the host's SSH name as the
   clients know it, and the wrapper's absolute path:

   ```console
   $ bayctl-labgrid export labgrid --remote zephyrbox --bayctl $HOME/.local/bin/bayctl-labgrid \
       --west ~/zephyrproject/.venv/bin/west --flash-attempts 3 -o rack-remote.yaml
   ```

Regenerate the exporter's configuration, the places and the clients'
environment when boards move.

A client needs labgrid and a checkout of this repository: the environment
imports `bayctl_labgrid` from `tools/`.

```console
$ export LG_COORDINATOR=127.0.0.1:20408 LG_PROXY=zephyrbox
$ labgrid-client places
$ labgrid-client -p a2-1 acquire
$ labgrid-client -p a2-1 power cycle
$ labgrid-client -p a2-1 console
$ pytest --lg-env rack-remote.yaml tools/labgrid_tests --bay A2.1 --build-dir build/hello --expect "hello 42"
$ labgrid-client -p a2-1 release
```

* Flashing copies the build to the host over SSH: the CMake caches,
  `runners.yaml`, `.config` and the images.  Run there,
  `bayctl flash --copy` points the copy at the host's own workspace and
  Zephyr SDK, OpenOCD included.  The host's Zephyr tree must hold the board.
* The dashboard is at http://localhost:3000 once
  `ssh -N -L 3000:127.0.0.1:3000 zephyrbox` runs.  It shows the places, who
  holds them, the resources and how they connect.
* The consoles' ser2net ports listen on every address of the host, as the
  nodes' AUX consoles do.

## LAVA (PDUDaemon)

```console
$ python tools/bayctl.py export pdudaemon > pdudaemon.conf
# PDUDaemon ports: 1=A1, 2=A2, 3=A3, ...
```

declares the rack as one PDU (`hw-testing-rack`) with PDUDaemon's
`localcmdline` driver, one port per board in rack order, as the rack reports
them (empty DATA ×4 ports left out; `bayctl power-port <n>`): regenerate it
when boards move.
A LAVA device then uses the usual
`pduclient --daemon <host> --hostname hw-testing-rack --port <n> --command on|off|reboot`.

## Access control

Each node only serves the addresses its rules allow
([`firmware/README.md`](../firmware/README.md#access-control)); an unclaimed
node is open.  For a rack used by CI:

1. **A rack key.**  `python tools/bayctl.py access keygen` prints a random
   key; keep it where your CI keeps secrets and export it as `BAYCTL_KEY`
   wherever you run admin commands.  It never goes in `config/lab.yaml`.
2. **Claim the nodes** with it, once: `bayctl access claim A1 A2 ...` asks
   each node in turn and waits while someone presses its BOOT button (the
   node's LED blinks white).
3. **Write the rules** in the `access:` section of `config/lab.yaml` (see
   [`config/lab.example.yaml`](../config/lab.example.yaml)) and push them:

```console
$ python tools/bayctl.py access push
A1   updated
A2   unchanged
B2   not claimed: bayctl access claim B2
...
$ python tools/bayctl.py access show B3      # with BAYCTL_KEY: the rules and the refusal log too
```

The CI hosts need status, control, console and USB/IP; telnet (shell) is
for admin hosts.  A bay's own `access:` adds sources for that bay only.

**Reservations.**  A job that holds a bay keeps the others off it: power,
reset, the console and USB/IP answer only the holder until it releases the
bay or the reservation lapses.

```console
$ python tools/bayctl.py lease B3 --for 30m --note "twister job $CI_JOB_ID"
$ python tools/bayctl.py release B3
$ python tools/bayctl.py release B3 --force   # someone else's, with BAYCTL_KEY
```

`bayctl hwmap --lease 30m` makes each test reserve its bay in the
pre-script (`prepare --lease`, renewed by every test) and release it in a
twister `post_script`.  For labgrid, lease the bays in the job before the
tests and release them after.

`bayctl access kick B3 usbip:51234` closes a connection (ids from
`access show`) and refuses its address that service for a minute.

## By hand

```console
$ python tools/bayctl.py power B3 cycle --ms 2000
$ python tools/bayctl.py reset B3
$ python tools/bayctl.py boot B3          # ROM bootloader: BOOT held across a RESET pulse
$ python tools/bayctl.py mode B4 classic  # hand the DUT to the laptop on the front port
$ python tools/bayctl.py status B3
$ python tools/bayctl.py target B3.2      # its board target; none yet: the ones boards.yaml gives for its USB ID
$ python tools/bayctl.py target B3.2 nucleo_g474re --runner openocd --no-map
```

A DATA ×4 port's power on fails (409, exit 1) when the bay's power budget
has no room for it ([multi-dut-node.md](multi-dut-node.md#power-budget)).
A script that can wait asks for it explicitly:

```console
$ python tools/bayctl.py power B3.4 on --when available   # queued (exit 0): on by itself once there is room
$ python tools/bayctl.py power B3.4 on --wait 600         # the same, and block until it is on
$ python tools/bayctl.py power B3.4 cancel                # withdraw a queued power on (an off does too)
```

`--wait` gives up after its timeout: it cancels the request, so the port
does not come on later behind the script's back, and exits 1.

**Shell completion** of the commands, their options, and the bays and boards
the rack holds, for a `bayctl` command on the PATH.  Make the script again
when bayctl changes.  zsh: save it as `_bayctl` in a folder of `$fpath`.
bash (4.3 or later): source it from `~/.bashrc`.

```console
$ bayctl completion zsh > ~/.zfunc/_bayctl
$ bayctl completion bash > ~/.bayctl-completion.bash
```

## AI agents (MCP)

`bayctl mcp` gives an AI agent the same rack, as Model Context Protocol
tools on stdin/stdout.  For Claude Code, in `.mcp.json` at the repository's
root:

```json
{"mcpServers": {"bayctl": {"command": "python3", "args": ["tools/bayctl.py", "mcp"],
                           "env": {"BAYCTL_ZEPHYR": "/home/ci/zephyrproject"}}}}
```

| Tools | What they do |
|---|---|
| `list_bays`, `bay_status`, `access_show`, `hub_status`, `hub_events` | what `list`, `status`, `access show` and `hub` show |
| `camera_snapshot` | a picture from the bay's camera |
| `console` | read a board's console, send it a line, or reset it and read its boot |
| `suggest_targets`, `find_zephyr_boards`, `set_board` | declare a board: the targets `boards.yaml` gives for its USB ID, any Zephyr board by name (`west boards`), then its target, runner, probe, console, name and icon |
| `lease`, `release` | reserve a board, end the reservation |
| `power`, `reset`, `boot`, `prepare` | as the commands; `prepare` on a Linux host only |
| `label`, `wire`, `capture` | a DATA ×4 bay's pin names, matrix and logic analyzer |

* **Lease first.**  The tools that act on a board need this host to hold its
  lease: the agent takes it with `lease`.  A board someone else reserved is
  refused.
* **One board at a time.**  Name `B3.2`, not a whole DATA ×4 bay.  `wire`
  needs the lease of every board whose pins move.
* **No admin tool.**  No `update`, `access`, `row` or hub control: the server
  drops `BAYCTL_KEY` from its environment.
* **`find_zephyr_boards`** runs `west boards` in the west workspace
  `BAYCTL_ZEPHYR` names (default: the one `ZEPHYR_BASE` is in).
  `BAYCTL_WEST` names the `west` to run, when it is not on the `PATH`.
* **`console`** reads the board target's console: the AUX UART, or the
  board's USB serial port once `prepare` attached it.  It takes the console's
  one client while it reads.

## Limits

* **Access control is address based, without TLS.**  The rules keep
  uninvited hosts and other jobs off a bay; they do not stop someone who
  spoofs an allowed address on the same network, and a node's key crosses
  the network in clear once, when it is claimed.  Keep the rack on a lab
  network or behind a VPN.  A refused `usbip attach` times out (the node
  drops the connection) rather than failing at once.
* **USB/IP through the ESP32-S3** is full speed, and Zephyr's DWC2 host driver
  does control, bulk and interrupt IN only: probes that need interrupt OUT
  (CMSIS-DAP v1, i.e. HID) or isochronous endpoints won't work yet; J-Link,
  ST-LINK/V2-1, CMSIS-DAP v2 (bulk) and CP210x / CH34x UART bridges do.  An
  STLINK-V3 has no working full-speed interface: its boards need classic
  mode, or DFU on the MCU's own USB.  An
  MCU-Link at full speed takes each 64-byte packet as a whole command while
  it announces 512-byte packets: the tool must keep its DAP packets to 64
  bytes ([bring-up.md › What the bench finds](bring-up.md#what-the-bench-finds)).
  Boards with an on-board USB hub don't work over USB/IP either.
* The raw (4000) and RFC 2217 (4001) AUX ports take **one client** each: while
  twister's `serial_pty` holds the raw port, `nc` can't connect to it (the web
  console still shows the traffic).  `bayctl pty` uses the node's saved AUX
  settings: set the baud rate once from the web console or `bay aux <baud>`.
