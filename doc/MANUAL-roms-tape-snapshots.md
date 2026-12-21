ROMs, tapes and snapshots
=========================

Version 1.4 adds three ways of getting software into the CPC besides disks:
expansion ROMs, cassette tapes (`.CDT`) and snapshots (`.SNA`). All three are
loaded from the Options menu. This page explains what each one does and what to
expect.

To **remove** a tape, snapshot or ROM, move to its line in the menu and press
**Space**. The line shows `<Load>` again. Return on a line always opens the file
browser, so that a new file can replace the old one directly.

> If something here does not match what the core does, please report it.

Tape
----

`Tape:` in the main menu loads a `.CDT` file (a `.TZX` works too: it is the same
format) into the MEGA65's HyperRAM. Up to 3 MB, which is far more than any CPC
tape.

Loading the file does not start it. On the 6128 the cassette is not the default
device, so tell the CPC to use it first:

```
|TAPE
RUN"
```

(`|` is SHIFT + @ on the MEGA65 keyboard.) The CPC switches the cassette motor
on, the tape plays, and the CPC loads it exactly as from a real recorder, at
real speed. Stop it with ESC, as usual.

- **Rewind**: the tape goes back to the start whenever the CPC is reset, and
  when a new tape is loaded. There is no other rewind or fast-forward.
- **Tape sound** (main menu, on by default): you hear the tape while it loads,
  like on a real CPC. Untick it for silence.
- The CPC itself switches the motor on and off, so the tape only moves while
  the CPC is loading, as with a real recorder. "Stop the tape" markers inside
  the file are ignored, as in the MiSTer core.
- Files that are not tapes are refused with "Not a CDT/TZX tape".
- **Eject**: Space on the `Tape:` line removes the tape; a CPC that is waiting
  for it keeps waiting, as with an empty recorder.

Snapshots
---------

`Snapshot:` loads a `.SNA` file: a frozen copy of a CPC's memory and chips.
The core resets, puts the snapshot in place and continues from the exact point
where it was taken. Nothing has to be typed.

- Versions 1, 2 and 3 of the format are understood, including the compressed
  memory blocks of version 3.
- 64 KB and 128 KB snapshots both work.
- **Snapshots choose their model** (1.5). Byte `0x6D` of a version 2 or 3
  file says the machine it was taken on (0 = 464, 1 = 664, 2 = 6128) and the
  core becomes that machine, with its ROMs and its RAM, until the next reset;
  a snapshot of more than 64 KB always runs as a 6128. This needs the 464/664
  ROM files described under *Models*: without them a 464 snapshot gets the
  6128 ROMs, and most games crash because the firmware jump blocks in the
  saved RAM point into the 464 ROM. Version 1 files do not say their model and
  run on the one chosen in the menu.
- Files that are not snapshots are refused with "Not a CPC snapshot", and the
  CPC simply restarts.
- Space on the `Snapshot:` line only clears the name: the program that is
  running keeps running. Reset the CPC to leave it.

Models
------

The `Model` submenu turns the core into a `CPC 6128` (the default), a
`CPC 664`, a `CPC 464`, a `CPC 464+DDI-1` (a 464 with Amstrad's disc
interface) or a `CPC 6128 Plus` (see *CPC+ cartridges* below). Changing it
resets the CPC.

- The 464 and 664 have 64 KB of RAM. Programs that need 128 KB only work on
  the 6128.
- Each model boots with its own ROMs if they are on the SD card, in
  `/cpc4mega65/`:

  | Model | OS | BASIC |
  |---|---|---|
  | 6128 | `os6128.rom` (mandatory) | `basic6128.rom` (mandatory) |
  | 664 | `os664.rom` | `basic664.rom` |
  | 464 | `os464.rom` | `basic464.rom` (BASIC 1.0) |

  The 464 and 664 files are optional: a missing one is replaced by the 6128
  file, so the machine still starts. They are read only at power-on.
- AMSDOS (`amsdos.rom`) is shared by the 6128, the 664 and the 464+DDI-1. The
  plain 464 has no AMSDOS, like the real one, so it starts in tape mode.
- An OS or BASIC loaded from the `ROMs` submenu replaces the model's own on
  any model, until you remove it with Space.

ROMs
----

The `ROMs` submenu has one line for the lower ROM (`OS`) and one for each of
the 16 upper ROM banks (`ROM 0` to `ROM 15`). Pick a line and a `.ROM` or `.BIN`
file of up to 16 KB; files with a 128-byte AMSDOS header are recognised and the
header is skipped. The CPC resets after each load so that it finds the new ROM
when it starts.

- `ROM 0` is BASIC and `ROM 7` is AMSDOS. Replacing them is allowed (another
  language, a patched AMSDOS), but a broken file there leaves you without BASIC
  or without disks until you load a good one or power-cycle.
- The free banks are 1-6 and 8-15. A ROM loaded there is announced to the CPC,
  so its RSX commands work and `|HELP` (if the ROM provides it) lists it.
- Files bigger than 16 KB (plus header) are refused with "ROM larger than 16 KB".
- **Removing a ROM** (Space on its line) resets the CPC. A free bank becomes
  empty again; `OS`, `ROM 0` and `ROM 7` go back to the ROMs of the current
  model loaded at power-on. A failed load in those three lines also leaves
  that ROM in place.

### Loading ROMs at every power-on

Menu loads last until the MEGA65 is switched off. To have a ROM loaded every
time, copy it to `/cpc4mega65/` on the SD card with the name of its bank:

| Bank | File name |
|---|---|
| 1 to 6 | `rom01.rom` ... `rom06.rom` |
| 8 to 15 | `rom08.rom` ... `rom15.rom` |

These files are optional: a missing one is skipped without a message. The three
mandatory files (`os6128.rom`, `basic6128.rom`, `amsdos.rom`) are still loaded
as before.

A ROM loaded at power-on this way still shows `<Load>` in the menu: the menu
only shows names for files loaded from the menu itself, and Space does not
remove it (rename or delete the file on the SD card instead).

Settings file
-------------

The menu grew to 71 lines in 1.5 (61 in 1.4), so a settings file from an older
version is not used (the framework only accepts a file of the exact size). The
core starts with its defaults; copy the new `m2mcfg` that comes with the
release.

## CPC+ cartridges (`.CPR`)

Version 1.5 adds the `Cartridge` line to the main menu. A CPC+ has no ROMs
of its own: its firmware, BASIC and AMSDOS live on the cartridge. While a
cartridge is loaded the core is a CPC 6128+; Space on the line unloads it
and the machine goes back to the model chosen in the `Model` submenu.

- Cartridges up to 768 KB are supported. The file goes to HyperRAM and the
  memory of the expansion ROMs holds the 16 pages in use, so after loading
  one, ROMs 1-15 are gone until the next power-on (BASIC and AMSDOS come
  back by themselves). Cartridges up to 256 KB always run at full speed.
  On bigger ones, the first time the game switches to a page that is not
  held, the CPC pauses for about a third of a millisecond while it is
  copied.
- **`CPC 6128 Plus` model**: copy the system cartridge (the
  128 KB `.cpr` from CPCWiki's Plus System Cartridge page) to the SD card as
  `/cpc4mega65/system_plus.cpr`. The core loads it at power-on, and choosing
  `CPC 6128 Plus` in the `Model` submenu turns the machine into a 6128+
  running from it, with disc and tape, for typing programs or loading them
  from disc. A game cartridge loaded from the `Cartridge` line takes over
  while it is loaded; unloading it goes back to the system cartridge. If the
  file is missing, the model behaves as a plain 6128. The system cartridge
  is kept apart from game cartridges in its own 256 KB of HyperRAM.
- You can also load the system cartridge by hand from the `Cartridge` line. The F1/F2 start-up menu
  is in its page 3, inside the Plus version of AMSDOS (v0.7), and Burnin'
  Rubber is in pages 2 and 4-7. `tools/make_plus_cpr.py` can build a
  cartridge from separate ROMs, but with the 6128's AMSDOS in page 3 there
  is no menu and the machine boots straight into the disc.
- Hardware sprites, split screen, fine scrolling, programmable raster
  interrupts and DMA sound are supported. The GX4000 and the 464+ are not
  separate models: their cartridges run on the 6128+.
- Two-button joysticks: button 2 is read from pin 9 (POTX) and button 3
  from pin 5 (POTY). Plug the joystick in before switching on: the core
  learns the idle level of those lines at power-on. Never plug in an
  original Amstrad joystick: see the Joysticks section of the README.
- On the MEGA65, F2, F4, F6 and F8 are Shift + F1, F3, F5 and F7. F2 in
  the 6128+ start-up menu starts Burnin' Rubber.

## Dandanator ROMs

Version 1.6 adds the `Dandanator` line to the main menu, under
`Cartridge`. It loads the ROM of a CPC Dandanator Mini, the cartridge that
plugs into the expansion port and carries games such as Los Amores de
Brunilda or The Sword of Ianna.

- Choose the `.ROM` or `.BIN` file (up to 512 KB, 32 slots of 16 KB). When
  it has loaded, the CPC resets by itself and starts the Dandanator menu.
  Use the normal `CPC 6128` model.
- Space on the line unloads it, and the CPC goes back to BASIC.
- The ROM is kept in HyperRAM and the memory of the expansion ROMs holds the
  16 slots in use, as with CPC+ cartridges. While a Dandanator ROM is loaded,
  ROMs 1-6 and 8-15 are gone until the next power-on (BASIC and AMSDOS keep
  working). The first time a game reads a slot that is not held, the CPC
  pauses for about a third of a millisecond while it is copied.
- A Dandanator ROM and a CPC+ cartridge cannot be loaded together: loading
  one unloads the other.
- The ROM is read-only. Games that save to the Dandanator's EEPROM (high
  scores, saved games) will not keep what they save.
- The menu still has 71 lines, so the `m2mcfg` of 1.5 keeps working.
