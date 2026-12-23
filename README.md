Amstrad CPC for MEGA65 (CPC4MEGA65)
===================================

A port of the **Amstrad CPC 6128, 664, 464 and 6128+** to the **MEGA65**, built on top of the
[MiSTer2MEGA65](https://github.com/sy2002/MiSTer2MEGA65) (M2M) framework and based on the [MiSTer-devel/Amstrad_MiSTer](https://github.com/MiSTer-devel/Amstrad_MiSTer) core (`T80pa` Z80 CPU, `ga40010` gate array, `UM6845R` CRTC, `YM2149` PSG, `i8255` PPI, `u765` uPD765 floppy controller).

**Current status: version 1.7, for MEGA65 R3 and R6.**

With version 1.7 the core is a whole family of Amstrad machines, tested on
real MEGA65 hardware:

- **Four models**: CPC 6128, 664, 464 (with or without its disc interface)
  and the CPC 6128+.
- **CPC+ cartridges** (`.CPR`, up to 768 KB) with the full Plus ASIC: 4096
  colours, hardware sprites, split screen, fine scrolling, programmable
  interrupts and DMA sound. Burnin' Rubber, Pang, Tintin on the Moon,
  Scramble, ALCON 2020, Mega Chase and Sonic the Hedgehog run.
- **Dandanator ROMs** (`.ROM`/`.BIN`, up to 512 KB), such as Los Amores de
  Brunilda and The Sword of Ianna.
- **Disks, tapes and snapshots**: two `.DSK`/EDSK drives, `.CDT` tapes at
  real speed, `.SNA` snapshots that pick their own model.
- **Expansion ROMs**: the OS and all 16 upper ROM banks, from the menu or at
  power-on.
- **The MEGA65's own floppy drive as a real CPC drive.**
- **Every CPC key on the MEGA65 keyboard**, including `COPY`, `CLR`, the
  small keypad Enter and every symbol (``[ ] { } \ | ` ``), and a complete
  user's manual.

What makes this port unusual is that **the MEGA65's internal 3.5" floppy drive works as a real CPC
drive**. Since version 1.2 it is a drive in the literal sense: the CPC's disk
controller asks it for each sector as it needs it, and every write is on the
disk before the command finishes. There is no pre-read, no copy of the disk in
memory and nothing waiting to be written back - put a disk in and `CAT` it.
The core can also format disks and write `.DSK` images onto them from its own
menu.

See `.research/PORTING-PLAN.md` for the technical plan the port was built
against, and `doc/m2m/exceptions.md` for every change made to the framework and
to the MiSTer core, each with the reasoning behind it.

Screenshots
-----------

All of these are photographs of the core running on a real MEGA65.

![A MEGA65 running CPC4MEGA65 1.7](doc/demopics/v17-mega65.jpg)

| | |
|---|---|
| ![The core's menu](doc/demopics/v17-menu.jpg) | ![The Sword of Ianna](doc/demopics/v17-dandanator.jpg) |
| The menu, opened with the **Help** key | The Sword of Ianna, a Dandanator ROM |
| ![A real CPC disk catalogued from the MEGA65's internal drive](doc/demopics/v17-cat.jpg) | ![CP/M Plus](doc/demopics/v17-cpm.jpg) |
| A real disk in the MEGA65's own 3.5" drive, written with `COPY IMAGE TO DISK` from the core's menu | CP/M Plus: `61K TPA, 2 disc drives` |
| ![Mega Chase by @shad0wfax on the CPC 6128+](doc/demopics/cpc4mega65-3.jpg) | ![The start-up menu of the CPC 6128 Plus model](doc/demopics/v17-plus-menu.jpg) |
| Mega Chase, a CPC+ game by @shad0wfax | The `CPC 6128 Plus` model with its system cartridge |
| ![Green Beret](doc/demopics/cpc4mega65-0.jpeg) | ![Bruce Lee](doc/demopics/v17-game.jpg) |
| Green Beret (Konami, 1986) | Bruce Lee, loaded from tape |

CPC Doctor, a diagnostic program, sees a 6128 with 128 KB. Its RAM, ROM,
picture, sound and disk tests pass ("Superado"):

![CPC Doctor on the CPC 6128 model](doc/demopics/v17-cpcdoctor.jpg)

Installation
------------

You need the core, three Amstrad ROM files and the settings file, all on the
MEGA65's SD card.

### 1. Flash the core

Download the [latest release](https://github.com/dfernande132/CPC4Mega65/releases/latest)
and take the `.cor` for your board: `CPC4MEGA65-CoreCPC-v1.7_r6.cor` for a
MEGA65 R6 or `..._r3.cor` for an R3/R3A. Copy it to the SD card and flash it
into a free core slot with the MEGA65's core menu (switch the MEGA65 on while
holding **No Scroll**; the MEGA65 User's Guide describes the flashing steps).
The same menu then starts the core from its slot.

### 2. The `/cpc4mega65/` folder

Create a folder called `cpc4mega65` in the root of the SD card. The core reads
everything it needs from there:

| File | Needed? | What it is |
|---|---|---|
| `os6128.rom` | **yes** | CPC 6128 firmware (16 KB) |
| `basic6128.rom` | **yes** | Locomotive BASIC 1.1 (16 KB) |
| `amsdos.rom` | **yes** | AMSDOS, the disk system (16 KB) |
| `m2mcfg` | recommended | settings file, from the same release as the core |
| `os464.rom`, `basic464.rom` | optional | CPC 464 firmware and BASIC 1.0, for the `CPC 464` models |
| `os664.rom`, `basic664.rom` | optional | CPC 664 firmware and BASIC, for the `CPC 664` model |
| `system_plus.cpr` | optional | the 6128+ system cartridge (128 KB), for the `CPC 6128 Plus` model |
| `rom01.rom` ... `rom15.rom` | optional | expansion ROMs loaded at power-on, one per bank (not `rom07`, that bank is AMSDOS) |

- **The ROMs are not included**: they are Amstrad firmware. They are all on
  the [CPCWiki ROM list](https://www.cpcwiki.eu/index.php/ROM_List), and the
  system cartridge is on CPCWiki's [Plus System Cartridge](https://www.cpcwiki.eu/index.php/Plus_System_Cartridge) page. Any language
  works (English, Spanish, French...). Rename the files to exactly the names
  above, in lower case; each `.rom` must be exactly 16 KB. (ROMs loaded from
  the menu may also carry a 128-byte AMSDOS header.)
- If one of the three mandatory ROMs is missing, the core does not boot and
  names the file it could not find. A missing 464 or 664 file is replaced by
  the 6128 one; without `system_plus.cpr` the `CPC 6128 Plus` model is a
  plain 6128.
- **`m2mcfg`** stores the menu settings. Without it the core works but forgets
  them at every power-off. Always use the one from the same release: its size
  changes with the menu, and a file of the wrong size is ignored (1.5 does not
  use the file of 1.4; 1.6 and 1.7 use the same file as 1.5).

### 3. Your software

`.DSK` disks, `.CDT` tapes, `.SNA` snapshots, `.CPR` cartridges, Dandanator
ROMs and other `.ROM` files can be anywhere on the SD card. Open the menu
with the **Help** key and choose `Drive A:`, `Tape:`, `Snapshot:`,
`Cartridge:`, `Dandanator:` or the `ROMs` submenu. The [manual](doc/GETTING-STARTED.md) explains the
first commands.

Documentation
-------------

The **[manual](doc/GETTING-STARTED.md)** starts from zero - it assumes you are
arriving from a Commodore machine and says so out loud: how `CAT` is not `LOAD"$",8`, and where every CPC key and
symbol is on the MEGA65 keyboard. **It is also where the download links are**:
the ROM files the core will not boot without, the CPC+ system cartridge, and
where to find `.DSK` images and the CP/M disks.

It then covers, one chapter each: disks and CP/M, tapes, snapshots, the five
machine models, CPC+ cartridges, Dandanator ROMs, expansion ROMs, joysticks,
the MEGA65's own floppy drive (which disks it accepts, formatting, copying a
`.DSK` onto a real disk, and what the drive LED is telling you), picture and
sound, and what to do when something goes wrong.

Feature overview
----------------

- **Machine**: Amstrad CPC 6128 (128 KB RAM), 664 or 464 (64 KB) or 6128+
  from the `Model` submenu (1.5), PAL video, and joystick support with
  swappable ports.
- **Keyboard**: the CPC keys sit where the MEGA65 prints them. Since 1.7 every
  CPC key can be typed: `COPY` is ALT, `CLR` is CLR HOME, `f0` and `f.` are F11
  and F13, MEGA + RETURN is the small keypad Enter, the `=` `+` `*` `£` keys
  type their symbol directly, SHIFT + `:` `;` give `[` `]`, MEGA + `:` `;` give
  `{` `}`, MEGA + `/` gives `\`, MEGA + `7` gives `` ` `` and SHIFT + `↑` gives
  `|`. The full table is in the manual.
- **ROMs (not included)**: the core loads three mandatory 16 KB files from
  `/cpc4mega65/` on the SD card - `os6128.rom`, `basic6128.rom` and
  `amsdos.rom` - and does not boot without them. They are Amstrad firmware and
  are not mine to distribute. If one is missing, the core names the file it
  could not find rather than failing silently.
- **Expansion ROMs** (1.4): the OS and all 16 upper ROM banks can be loaded
  from the menu, and `rom01.rom` ... `rom15.rom` in `/cpc4mega65/` are loaded
  at power-on if present. Space on a menu line removes what was loaded; `OS`,
  BASIC and AMSDOS then go back to the 6128 ROMs. While a CPC+ cartridge or a
  Dandanator ROM is loaded the ROM banks are its cache, so loading an
  expansion ROM is refused with "Unload the cartridge first" (1.7).
- **Tapes and snapshots** (1.4): `.CDT` tapes play at real speed through the
  CPC's own loader (`|TAPE`, `RUN"`), and `.SNA` snapshots start instantly.
  Tapes can be up to 3 MB.
- **CPC+ cartridges** (1.5): the `Cartridge` line loads a `.CPR` of up to
  768 KB and turns the machine into a 6128+, with the Plus ASIC's 4096-colour
  palette, hardware sprites, split screen, fine scrolling, programmable
  interrupts and DMA sound. With the system cartridge on the SD card as
  `/cpc4mega65/system_plus.cpr`, the `CPC 6128 Plus` model boots to the
  6128+ menu (BASIC 1.1 or Burnin' Rubber). Version 1.6 fixes the DMA and
  vertical scroll details that Sonic the Hedgehog depends on; version 1.7
  makes the DMA `REPEAT` count match a real 6128 Plus (measured on one), lets
  sprites enter from the left and top edges, and makes a small cartridge repeat
  itself past its end as the real hardware does.
- **Dandanator ROMs** (1.6): the `Dandanator` line loads the ROM of a CPC
  Dandanator Mini (`.ROM` or `.BIN`, up to 512 KB), such as Los Amores de
  Brunilda or The Sword of Ianna. The CPC resets and starts the Dandanator
  menu.
- **Disk drives**: two virtual drives, `Drive A:` and `Drive B:`, each able to
  mount a `.DSK` or `.EDSK` image from the SD card, exactly like any other
  MiSTer2MEGA65 core.
- **Real floppy drive**: either virtual drive can be replaced by the MEGA65's
  own internal 3.5" drive. See the next section; this is the headline feature.
- **Video**: CRT emulation, 4:3 / 5:4 / 16:9 HDMI aspect ratios, HDMI zoom.
- **Audio**: audio improvement filter.
- **Settings**: remembered across power cycles, with one deliberate exception
  (see "Actions are never remembered" below).

Version history
---------------

Each version adds to the previous one; nothing has been taken away. The
[changelog](CHANGELOG.md) has the details.

| Version | Date | What it added |
|---|---|---|
| **1.7** | 2026-12-23 | Fixes from a full code review: CPC+ DMA `REPEAT` (checked on a real 6128 Plus), sprite coordinates, ASIC page after locking, disk controller (u765) details, ROM loads refused while a cartridge is in use, tapes limited to 3 MB. Every CPC key on the MEGA65 keyboard. One user's manual. |
| **1.6** | 2026-12-21 | Dandanator ROMs (CPC Dandanator Mini, up to 512 KB). CPC+ fixes for Sonic the Hedgehog: DMA `PAUSE`, combined DMA opcodes, vertical fine scroll. |
| **1.5** | 2026-12-20 | Model selector: CPC 464, 464+DDI-1, 664, 6128 and 6128+. CPC+ cartridges up to 768 KB with the Plus ASIC. Second and third joystick buttons. |
| **1.4** | 2026-12-15 | Expansion ROMs (OS and 16 upper banks, from the menu or at power-on), `.CDT` tapes at real speed, `.SNA` snapshots. |
| **1.2** | 2026-12-12 | The internal floppy drive becomes a real-time CPC drive: each sector is read and written as the CPC asks for it, with no copy in memory. |
| **1.0.1** | 2026-10-05 | Fix: the 6128 had 192 KB instead of 128 KB, which hung CPC diagnostic programs. |
| **1.0** | 2026-09-22 | First release: CPC 6128, `.DSK` drives, joystick, and the internal floppy drive able to read, format and write CPC disks. |

Joysticks
---------

> **Warning: do not plug an original Amstrad CPC, CPC+ or GX4000 joystick
> or pad straight into the MEGA65.** Amstrad wired its joystick port
> differently. On the MEGA65, pin 7 is +5 V and pin 8 is ground, while an
> Amstrad joystick uses pin 7 for fire button 1 and pin 8 as the common
> line. Pressing button 1 shorts +5 V to ground. It needs a rewired adapter.

Use an Atari/Commodore-style joystick (one button), or a two-button pad that
puts its second button on pin 9, like a Sega Master System / Mega Drive pad
(buttons B and C). Version 1.5 reads the second button from the POTX line
(pin 9) and a third one from POTY (pin 5). In `JOY(0)` the fire button on
pin 6 gives 16 and the button on pin 9 gives 32, as on a real CPC.

The POT lines are analogue, so the core learns their resting level when it
starts: plug the pad in **before** switching on, and don't press anything
while the core boots. Two-button joysticks whose second button is wired in
parallel with the first one, or only to ground, are not seen. A mouse or a
paddle in the port gives false presses.

The real floppy drive
---------------------

Set `Internal floppy` to `Drive A:` or `Drive B:` in the Options menu and that
drive stops being an image and becomes the physical 3.5" drive in your MEGA65.
The other drive keeps working as a `.DSK` image from the SD card.

From then on the CPC uses the disk the way it would use its own drive. Every
read and every write goes through the emulated uPD765 to the real disk, one
sector at a time, and the command waits until the sector has actually been
read or written - which is also what a real uPD765 does. `CAT`, `LOAD`, `SAVE`,
`|ERA`, CP/M, and formatting from a CPC program all work on the physical disk.
Write-protected disks and an empty drive are reported to the CPC exactly as a
real drive would report them, so AMSDOS shows its own messages.

The submenu also has two actions of its own:

| Menu item | What it does |
|---|---|
| `FORMAT WHOLE DISK !!` | Formats all 40 tracks in CPC DATA format (single sided, 9 x 512-byte sectors, IDs `&C1`-`&C9`). **Destroys the disk data.** |
| `COPY IMAGE TO DISK !!` | Writes the `.DSK` mounted in the *other* drive onto the physical disk, track by track, with each track's own sector IDs. **Destroys the disk data.** |

### What the LED tells you

| LED | Meaning |
|---|---|
| **red** | the CPC is reading or writing a disk right now |
| **yellow** | the physical drive is spinning, nothing is being transferred |
| **white** | `FORMAT` or `COPY` from the menu is writing |
| **green flash** | `FORMAT` / `COPY` finished correctly |
| **amber flash** | finished with failed tracks or sectors, or there was no disk |
| **red flash** | refused: the disk is write-protected, or the file is not a `.DSK` |

Nothing is ever pending: once the LED is not red, everything the CPC wrote is
on the disk.

### Actions are never remembered

`FORMAT` and `COPY` are *actions*, not settings. They are cleared every time the
core starts on purpose: the framework's settings file stores every menu bit
alike, so without this, a core that was switched off with `FORMAT` ticked would
format whatever disk was in the drive at power-on. `Internal floppy` is
remembered because it is a state.

Actions also untick themselves as soon as the operation ends, so you never have
to remember to clear them before running the same one again.

Known issues
------------

### What `COPY IMAGE TO DISK` can reproduce

The copier writes 512-byte sectors, which is what CPC DATA, SYSTEM and nearly
every other CPC disk use. Deleted-data sectors are written as deleted. Tracks
that are empty in an EDSK are skipped.

It does **not** reproduce copy protection: sectors of other sizes are left
formatted but empty, and sectors that the image records with a data error or
without a data field are not written. A protected original copied this way
will usually not work. Version 1.0's copier went further here, and refused
images it could not reproduce exactly; it belonged to the old in-memory
design, which version 1.2 replaces. Copying protected originals properly needs
a flux-level copier and is on the roadmap.

### Other known issues

- **The CPC runs at its authentic 50.08 Hz while HDMI outputs exactly 50.000
  Hz**, so one frame is dropped every 12.5 seconds. It is on the roadmap.
- **Some small VGA monitors frame the picture badly.** The VGA output is
  576p at 50 Hz (31.25 kHz), which is not a VESA PC mode. A 10" monitor tested
  here shows it shifted and cut on one side - and does the same with other
  MEGA65 cores - while a normal PC monitor shows the same build correctly.
- **Switching the drive off in the middle of a write** loses the sector or
  track being written. Closing the write gate immediately is the correct thing
  to do; let the operation finish.
- **`Audio improvements` applies a filter that was tuned for a C64**, not for a
  CPC. The MiSTer Amstrad core defines no audio filter at all, so there were no
  correct values to copy from it and the framework's C64 defaults are still in
  place. It is a low-pass, so it does not damage the sound - but it does not
  model the 6128's output stage either. Doing it properly means deriving the
  coefficients from the real hardware, which is on the roadmap.
- **The 464 and 664 need their own ROM files** on the SD card (`os464.rom`,
  `basic464.rom`, `os664.rom`, `basic664.rom`); without them they start with
  the 6128 ROMs, and snapshots taken on a 464 or 664 mostly reset the CPC.
- **Dandanator ROMs are read-only.** Games that save to the Dandanator's
  EEPROM (high scores, saved games) don't keep what they save.
- **The GX4000 and the 464+ are not separate models.** Their cartridges run
  on the 6128+. The CPC+ analogue joystick inputs read as "nothing
  connected".
- **Comments in the source refer to `DECISIONES.md`, which is not here.** It is
  a day-by-day development log kept outside this repository and deliberately
  not published. Where a decision matters to someone reading the code, the
  reasoning is in the comment itself, so nothing is hidden behind that name -
  but the dangling reference is real and you will run into it.

Intentional design choices
--------------------------

### The physical drive is driven sector by sector, like the real thing

Up to version 1.0 the core read the whole disk into an image in memory (26
seconds), let the CPC use that image, and wrote changed tracks back later.
Version 1.2 follows the model of the z486 core instead: the uPD765 asks the
drive for each sector, by its ID, and waits for the answer. It costs nothing in
speed - a real CPC drive also waits for each sector to come round - and it
removes the pre-read, the dirty-track map, the write-back and the "do not eject
yet" state all at once. The controller's own command logic is untouched; the
changes to `u765.sv` are listed in `doc/m2m/exceptions.md`.

### `COPY` needs a `.DSK` in the other drive

The copier's source is the image mounted in the *other* drive - if `Internal
floppy` is `Drive A:`, it copies the `.DSK` in `Drive B:`. A file that is not a
`.DSK` or EDSK is refused before the disk is touched.

Building
--------

The project targets Vivado 2022.2. There is one build script per board:

```bash
vivado -mode batch -source CORE/build_core.tcl
```

```bash
vivado -mode batch -source CORE/build_core_r3.tcl
```

The first builds for R6, the second for R3. `build_core_r3.tcl` only selects
the board and runs `build_core.tcl`, because the R3 and R6 projects are the
same sources with different top-level entities and constraints. Both scripts
find everything relative to their own location, so the repository can live in
any folder. Clone it with its submodules (`git clone --recursive`).

An implementation strategy can be passed as an argument
(`-tclargs Performance_Explore`), and `CORE/impl_only.tcl` re-runs only the
implementation of an existing synthesis with another strategy
(`-tclargs Performance_Explore R6`). Version 1.7 meets timing on both boards
with the default strategy; the R6 `.cor` of 1.6 needed `Performance_Explore`.
The CHANGELOG says which strategy each released `.cor` used.

On Windows, `CORE/build_release.ps1 -Version v1.7 -Build M17003` does a whole
release in one command: it builds both boards, retries with
`Performance_Explore` if timing fails, converts the bitstreams with `bit2core`
(the one from mega65-tools, path in `CPC4MEGA65_BIT2CORE`) and writes the
`.cor` files, the timing, utilization, CDC and methodology reports, the logs and
`SHA256SUMS` to `BUILDS/`. Each build also leaves its reports in
`CORE/reports/<board>/`.

On Windows, the QNICE firmware is assembled through WSL: the build expects an
Ubuntu distribution with the QNICE toolchain built in
`M2M/QNICE/assembler` (see `M2M/QNICE/tools/make-toolchain.sh`). The
distribution can be chosen with `CPC4MEGA65_WSL_DISTRO`.

The build script checks timing after implementation and **fails the build on
negative slack**. Vivado will happily write a bitstream that does not meet
timing, but the resulting core fails erratically on real hardware.

The QNICE Shell firmware is reassembled automatically at the start of synthesis
(`CORE/m2m-rom/synth_pre.tcl`), which also regenerates the menu index constants
from `CORE/vhdl/menu_pkg.vhd`, so a menu change can never leave a stale index
behind in the firmware. Since 1.7 it also runs `CORE/m2m-rom/heap_check.py`,
which stops the build if the menu no longer fits in the firmware's heap or if a
`C_MENU_*` index no longer points at its own line of the menu. **The build stops if that reassembly did not actually
happen** - it checks that the firmware image is newer than its sources, rather
than trusting the exit code of the script that builds it. That matters more
than it sounds: a stale firmware passes timing cleanly, because the contents of
an initialised BRAM never touch the critical path, and the only symptom is menu
lines that do somebody else's job.

Simulation
----------

`CORE/sim/run_sim.sh` runs the GHDL test benches: expansion ROMs, CPC+ ASIC,
cartridges, Dandanator, tapes, snapshots, the floppy controller and the
keyboard map. `CORE/sim/fullsys/` is a Verilator simulation of the whole
system (Z80, gate array, CRTC, cartridge and HyperRAM) that boots the 6128 to
BASIC and loads a Dandanator test ROM; see its `README.md`.

Credits
-------

See `AUTHORS`. In short: the Amstrad CPC hardware is Amstrad plc's, the MiSTer
core is the MiSTer Development Team's, the framework is MiSTer2MEGA65's, and
the MEGA65 port is mine. **No Amstrad ROMs are included.**

The internal floppy drive builds on the floppy code of **z486 for MEGA65** by
TiwazM: its MFM data separator and writer are used here, and the way it drives
the drive sector by sector is the model this core follows. The data separator's
digital PLL comes from sy2002's **AExp**. **Megamiga** by johansmolinski was a
useful reference for the drive mechanics.

Particular thanks to **sy2002** for MiSTer2MEGA65 and for his help along the
way. The framework is what makes a port like this the work of weeks rather than
months - the QNICE Shell, the on-screen menu, the HDMI pipeline and the SD card
handling are all his and his team's, and none of it had to be invented here. He
also took the time to answer the questions raised upstream during this port,
both on how a menu item that performs an *action* should behave and on where
physical floppy drive work had already been done in the C64 core. That guidance
is shaping where this port goes next.
