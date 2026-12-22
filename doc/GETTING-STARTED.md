# Amstrad CPC for MEGA65: User's Manual

*For version 1.7 of the core (CPC4MEGA65), on the MEGA65 R3, R3A and R6.*

This manual takes you from an empty SD card to a running CPC, and then covers
everything the core can do. You don't need to have used an Amstrad before. If
you come from a Commodore machine, look for the notes marked **Coming from
Commodore**: they point out the few things that work differently.

![A MEGA65 running the core](demopics/v17-mega65.jpg)

**In a hurry?** Read chapter 1 to install the core, then chapter 4 to run your
first disk.

## Contents

1. [Installing the core](#1-installing-the-core)
2. [Starting up, resetting and the menu](#2-starting-up-resetting-and-the-menu)
3. [The keyboard](#3-the-keyboard)
4. [Disks](#4-disks)
5. [A little BASIC](#5-a-little-basic)
6. [Tapes](#6-tapes)
7. [Snapshots](#7-snapshots)
8. [Choosing the machine](#8-choosing-the-machine)
9. [CPC+ cartridges](#9-cpc-cartridges)
10. [Dandanator ROMs](#10-dandanator-roms)
11. [Expansion ROMs](#11-expansion-roms)
12. [Joysticks](#12-joysticks)
13. [The MEGA65's own floppy drive](#13-the-mega65s-own-floppy-drive)
14. [Picture and sound](#14-picture-and-sound)
15. [When something goes wrong](#15-when-something-goes-wrong)
16. [Technical details](#16-technical-details)

---

## 1. Installing the core

### What you need

- A MEGA65 R3, R3A or R6.
- An SD card.
- The files from the
  [latest release](https://github.com/dfernande132/CPC4Mega65/releases/latest):
  the core (`.cor`) for your board and the settings file `m2mcfg`.
- Three Amstrad ROM files. They belong to Amstrad and are **not included**.

### Flash the core

1. Copy the `.cor` file for your board to the SD card:

   | Your MEGA65 | File |
   |---|---|
   | R6 | `CPC4MEGA65-CoreCPC-v1.7_r6.cor` |
   | R3 or R3A | `CPC4MEGA65-CoreCPC-v1.7_r3.cor` |

2. Hold **NO SCROLL** while you switch the MEGA65 on. The core menu appears.
3. Flash the file into a free slot. The MEGA65 User's Guide describes the
   steps.
4. From then on, start the CPC by choosing its slot in that same menu.

### Prepare the SD card

Create a folder called `cpc4mega65` in the root of the card and put these
files in it. The names must be exactly these, in lower case.

| File | Size | What it is |
|---|---|---|
| `os6128.rom` | 16 KB | CPC 6128 firmware. **Required** |
| `basic6128.rom` | 16 KB | Locomotive BASIC 1.1. **Required** |
| `amsdos.rom` | 16 KB | AMSDOS, the disk system. **Required** |
| `m2mcfg` | 71 bytes | Your menu settings. Without it the core works, but forgets them at every power-off |

**Where to get them:** download the three ROMs from the
[CPCWiki ROM list](https://www.cpcwiki.eu/index.php/ROM_List), in the language
you prefer (English, Spanish, French...). They come with other names, so
rename them to the names in the table.

Some features need more files in the same folder. You can add them later, and
they also need exactly these names:

| File | What it is for | Where to get it | Chapter |
|---|---|---|---|
| `os464.rom`, `basic464.rom` | the CPC 464 models | [CPCWiki ROM list](https://www.cpcwiki.eu/index.php/ROM_List) | 8 |
| `os664.rom`, `basic664.rom` | the CPC 664 model | [CPCWiki ROM list](https://www.cpcwiki.eu/index.php/ROM_List) | 8 |
| `system_plus.cpr` | the CPC 6128 Plus model | [CPCWiki Plus System Cartridge](https://www.cpcwiki.eu/index.php/Plus_System_Cartridge) (the 128 KB `.cpr`) | 9 |
| `rom01.rom` to `rom15.rom` (not `rom07.rom`) | expansion ROMs loaded at power-on | your own choice | 11 |

Your disks, tapes, snapshots and cartridges can go anywhere on the card.

### Upgrading from an older version

Flash the new `.cor`. If you come from 1.5 or 1.6, that is all: your `m2mcfg`
still works. If you come from 1.4 or older, replace `m2mcfg` with the one from
this release. A settings file of the wrong size is ignored.

---

## 2. Starting up, resetting and the menu

When the core starts, it shows a welcome screen. Press **SPACE** and you are
in BASIC:

![The CPC 6128, ready for you](demopics/v17-basic.jpg)

If you see the name of a file instead, that ROM is missing from
`/cpc4mega65/`. See chapter 15.

### The menu

**HELP** opens and closes the core's menu. This is where you load software
and change settings.

![The main menu](demopics/v17-menu.jpg)

| Key | In the menu | In the file browser |
|---|---|---|
| Cursor up / down | move | move |
| Cursor left / right | | previous / next page |
| **RETURN** | choose the line | open the folder or load the file |
| **SPACE** | **unload** what is loaded on that line | |
| **RUN/STOP** | go back one level | leave without choosing |
| **HELP** | close the menu | |
| **F1** / **F3** | | internal / external SD card slot |

Three things worth knowing:

- **To unload something, press SPACE on its line.** It works for disks, tapes,
  snapshots, cartridges and ROMs. To swap a file for another one, just press
  RETURN and choose the new one.
- **The CPC keeps running while the menu is open**, but the keyboard and the
  joysticks don't reach it. Pause your game first.
- The browser only lists files that fit the line you chose: `.DSK` for a
  drive, `.CDT` and `.TZX` for the tape, and so on.

### What each line does

| Line | What it does | Chapter |
|---|---|---|
| `Drive A:` / `Drive B:` | insert a disk image | 4 |
| `Tape:` | insert a tape | 6 |
| `Snapshot:` | load and start a snapshot | 7 |
| `Cartridge:` | load a CPC+ cartridge | 9 |
| `Dandanator:` | load a Dandanator ROM | 10 |
| `Model:` | choose the machine | 8 |
| `Internal floppy:` | use the MEGA65's own drive | 13 |
| `ROMs` | load the OS and expansion ROMs | 11 |
| `Swap joystick ports` | exchange ports 1 and 2 | 12 |
| `Tape sound` | hear the tape while it loads | 6 |
| `HDMI:` and the lines below it | picture and sound | 14 |

Your settings are saved to `m2mcfg` when they change. The files you load are
not remembered: after a power-off, all the drives are empty again. If you
switch to the other SD card slot, the core stops saving settings until you
restart it.

### Resetting

| To do this | Press |
|---|---|
| Restart the CPC, as on a real one | **CTRL + SHIFT + ESC** |
| Restart the CPC even if it has hung | the reset button, briefly |
| Restart the whole core | the reset button, for more than 1.5 seconds |

---

## 3. The keyboard

Letters, digits and most symbols are where the MEGA65 prints them. The orange
keys in this picture are the ones that do something different:

![MEGA65 keyboard with the CPC functions marked](demopics/keyboard-map.png)

### Symbols

Nearly all of them are where the MEGA65 prints them, including `=`, `+`, `*`
and `£`. These are the ones to learn:

| To type | Press |
|---|---|
| `\|` | **SHIFT + ↑** or **SHIFT + @** |
| `^` | **↑** (the arrow key next to RESTORE) |
| `[` and `]` | **SHIFT + :** and **SHIFT + ;** |
| `{` and `}` | **MEGA + :** and **MEGA + ;** |
| `\` | **MEGA + /** |
| `` ` `` | **MEGA + 7** |
| `_` | **SHIFT + 0** |

SHIFT + `-` also gives `=`, as on a real CPC.

All this is for the English ROMs. With Spanish or French ROMs, the keys give
what they give on a Spanish or French CPC.

> **Coming from Commodore:** remember **SHIFT + ↑**, which types `|`. Every disk command that
> isn't part of BASIC starts with `|`.

### Special keys

| CPC key | MEGA65 key | What it does in BASIC |
|---|---|---|
| ESC | ESC | once: pause. Twice: stop the program |
| COPY | **ALT** | copies the character under the copy cursor |
| CLR | **CLR HOME** | deletes the character under the cursor |
| DEL | INST DEL | deletes the character to the left |
| ENTER | RETURN | |
| f1, f3, f5, f7, f9 | F1, F3, F5, F7, F9 | |
| f2, f4, f6, f8 | SHIFT + F1, F3, F5, F7 | |
| f0 | **F11** | |
| f. (keypad dot) | **F13** | |
| small ENTER (keypad) | **MEGA + RETURN** | the same as ENTER |

The CPC's function keys are its number pad, so in BASIC F1 types a `1`.
Programs can change that. CTRL with the small ENTER, that is **CTRL + MEGA +
RETURN**, types `RUN"` for you, which is handy for tapes.

RUN/STOP, RESTORE, NO SCROLL and `←` do nothing on the CPC. HELP always belongs
to the menu.

---

## 4. Disks

### Run your first disk

1. Copy a `.DSK` file to the SD card. The
   [Amstrad CPC Game Collection](https://archive.org/download/AmstradCPCGameCollectionByGhostware)
   at the Internet Archive has many.
2. Press **HELP**, choose `Drive A:` and pick the file.
3. Close the menu with **HELP** and type:

   ```
   CAT
   ```

   The CPC lists what is on the disk.
4. Look for a name that seems to be the game, often one ending in `.BAS`, or
   `DISC.BIN`. Run it without its extension:

   ```
   RUN"GAME
   ```

![Choosing a disk in the file browser](demopics/v17-browser.jpg)

![Green Beret running on the MEGA65](demopics/cpc4mega65-0.jpeg)

The closing quote is optional, and hardly anybody types it.

> **Coming from Commodore:** there is no `LOAD"$",8`. `CAT` shows the list and
> leaves the program in memory alone. There is no `,8,1` either: `RUN"NAME`
> also loads and starts machine code.

### Disk commands

| Type | To |
|---|---|
| `CAT` | list the disk |
| `RUN"NAME` | load and run a program |
| `LOAD"NAME` | load a BASIC program without running it |
| `SAVE"NAME` | save the BASIC program in memory |
| `\|A` and `\|B` | change to drive A: or B: |
| `\|DIR` | list the disk, without file sizes |
| `\|ERA,"NAME.BAS"` | erase a file |
| `\|REN,"NEW.BAS","OLD.BAS"` | rename a file (the **new** name goes first) |
| `\|CPM` | start CP/M from the disk in drive A: |

File names have up to 8 characters, plus an extension of up to 3. When you
load, you can leave the extension out.

### Saving

What the CPC writes on a disk image goes back into the `.DSK` file on the SD
card, about two seconds after the last write. Wait for it before you switch
off. If the menu shows `<Saving>` on the drive's line, it hasn't finished.

The core can't create an empty `.DSK`. Make one on a PC with a CPC emulator
and copy it to the card.

### Games on several disks or sides

When the game asks for the next disk, open the menu, press RETURN on
`Drive A:`, choose the next `.DSK` and close the menu. Then carry on in the
game.

### Disks that don't list properly

Some commercial disks show a message, or nonsense, instead of a list. That is
part of their protection or their design. Type the command that the disk's
instructions give, usually `RUN"DISC` or `|CPM`.

### CP/M

The CPC 6128 came with CP/M Plus. You can get
[its disks from CPC-Power](https://www.cpc-power.com/index.php?page=detail&onglet=dumps&num=4174).
Put the first one in `Drive A:` and type `|CPM`. CP/M Plus needs a 6128; it
doesn't run on the 464 and 664 models.

![CP/M Plus on the MEGA65](demopics/v17-cpm.jpg)

---

## 5. A little BASIC

You don't need BASIC to play, but it is right there. Type this, with RETURN
after each line:

```
10 FOR i=1 TO 15
20 PEN i:PRINT "Hello from the MEGA65"
30 NEXT
MODE 0
RUN
```

Lower case is fine; BASIC understands both.

| Type | To |
|---|---|
| `LIST` | see the program |
| `EDIT 20` | change line 20 |
| `NEW` | erase the program from memory |
| `MODE 0` | 20 columns, 16 colours |
| `MODE 1` | 40 columns, 4 colours (how the CPC starts) |
| `MODE 2` | 80 columns, 2 colours |

To stop a program, press **ESC** twice.

**The copy cursor.** To reuse something already on the screen, hold **SHIFT**
and move with the cursor keys: a second cursor appears. Take it to the text
you want and hold **ALT** (the CPC's COPY key). The text is copied to the line
you are typing.

---

## 6. Tapes

`Tape:` takes `.CDT` and `.TZX` files of up to 3 MB.

1. Choose the file on the `Tape:` line and close the menu.
2. On a 6128, 664 or 464+DDI-1, tell the CPC to use the tape:

   ```
   |TAPE
   ```

   The plain CPC 464 already uses the tape, so skip this step there.
3. Type:

   ```
   RUN"
   ```

4. The CPC says `Press PLAY then any key:`. There is no PLAY to press. Press
   any key and the tape starts.

It loads at the speed of a real tape, so a game takes several minutes.
This is Bruce Lee, loaded from tape:

![Bruce Lee, loaded from tape](demopics/v17-game.jpg)

- The CPC starts and stops the tape by itself. **ESC** interrupts the loading.
- To rewind, reset the CPC or load the tape again. There is no fast-forward.
- To load in silence, untick `Tape sound` in the menu.
- To go back to disks, type `|DISC`.
- If a tape game doesn't load on the 6128, try it with the `CPC 464` model.
  Some old games expect that machine.

---

## 7. Snapshots

A snapshot (`.SNA`) is a CPC frozen at one moment. Choose one on the
`Snapshot:` line and it carries on from there, with nothing to type.

- Snapshots normally say which machine they were taken on, and the core
  switches to it until the next reset.
- 464 and 664 snapshots need the ROM files of those machines (chapter 8).
  Without them, most reset or crash.
- Very old snapshots (version 1 of the format) don't say their machine. Choose
  the right one in `Model:` first.
- SPACE on the line only clears the name. To leave the program, reset the CPC.

The core can load snapshots but not make them.

---

## 8. Choosing the machine

The `Model:` submenu has five machines. Changing the model resets the CPC.

![The Model submenu](demopics/v17-model.jpg)

| Model | Memory | Disk | ROM files |
|---|---|---|---|
| `CPC 6128` (default) | 128 KB | yes | the three required ones |
| `CPC 664` | 64 KB | yes | `os664.rom`, `basic664.rom` |
| `CPC 464` | 64 KB | no, tape only | `os464.rom`, `basic464.rom` |
| `CPC 464+DDI-1` | 64 KB | yes | `os464.rom`, `basic464.rom` |
| `CPC 6128 Plus` | 128 KB | yes | `system_plus.cpr` ([download](https://www.cpcwiki.eu/index.php/Plus_System_Cartridge), see chapter 9) |

For almost everything, stay with the 6128. The 464 is useful for old games
that don't like the newer machines.

The core reads the ROM files when it starts. If you haven't put the 464 or 664
ones on the card, those models use the 6128 ROMs. Without `system_plus.cpr`,
the 6128 Plus is an ordinary 6128.

---

## 9. CPC+ cartridges

In 1990 Amstrad released the 6128+, with 4096 colours, hardware sprites and
cartridges. Choose a `.CPR` file of up to 768 KB on the `Cartridge:` line. The
CPC becomes a 6128+ and the game starts by itself. SPACE on the line unloads
it and brings your model back.

![Mega Chase, by @shad0wfax, on the 6128+](demopics/cpc4mega65-3.jpg)

Cartridges for the GX4000 console and the 464+ load in the same way. Many
expect a joystick with two buttons (chapter 12).

### The 6128+ as a computer

To use the 6128+ with BASIC and disks, you need its system cartridge. Get the
128 KB `.cpr` from CPCWiki's
[Plus System Cartridge](https://www.cpcwiki.eu/index.php/Plus_System_Cartridge)
page, copy it to `/cpc4mega65/` as `system_plus.cpr` and restart the core. Then
choose the `CPC 6128 Plus` model.

It starts with a menu: **F1** is BASIC and **F2** (SHIFT + F1) is the game
Burnin' Rubber.

![The start-up menu of the 6128+](demopics/v17-plus-menu.jpg)

---

## 10. Dandanator ROMs

The Dandanator Mini is a modern cartridge for the CPC, with games such as *Los
Amores de Brunilda* and *The Sword of Ianna*. Its ROM files end in `.ROM` or
`.BIN` and hold up to 512 KB.

1. Choose the `CPC 6128` or the `CPC 6128 Plus` model.
2. Choose the file on the `Dandanator:` line. The CPC resets and shows the
   Dandanator's menu.
3. To unload it, press SPACE on the line.

![The Sword of Ianna, loaded from the Dandanator line](demopics/v17-dandanator.jpg)

The ROM is read-only, so games that save scores or progress to the Dandanator
lose them. A Dandanator ROM and a CPC+ cartridge can't be loaded together:
loading one unloads the other.

---

## 11. Expansion ROMs

A real CPC could be expanded with ROMs: word processors, assemblers, tools.
The `ROMs` submenu has a line for each:

| Line | What it holds |
|---|---|
| `OS` | the firmware |
| `ROM 0 BASIC` | BASIC |
| `ROM 7 AMSDOS` | the disk system |
| `ROM 1` to `ROM 6`, `ROM 8` to `ROM 15` | free for your ROMs |

Choose a free line and a `.ROM` or `.BIN` file of up to 16 KB. The CPC resets
and finds the new ROM. SPACE on the line removes it. Many ROMs announce
themselves at start-up, and some list their commands with `|HELP`.

You can also replace the `OS`, BASIC and AMSDOS, for example with another
language. SPACE brings the original back. What you load here is used on every model
until you remove it. If a bad file leaves you without BASIC or disks, unload
it from the menu.

**To load a ROM every time you switch on**, copy it to `/cpc4mega65/` with the
number of its line: `rom01.rom` for `ROM 1`, `rom12.rom` for `ROM 12`. The menu
still shows `<Load>` for these. To remove one, delete or rename its file.

**ROMs and cartridges share the same memory:**

- While a CPC+ cartridge or a Dandanator ROM is loaded, the ROM lines refuse
  new files with `Unload the cartridge first`. The same happens on the
  `CPC 6128 Plus` model when it is running its system cartridge: choose
  another model first.
- Loading a cartridge or a Dandanator ROM removes the ROMs in the free lines.
  BASIC and AMSDOS come back by themselves. For the others, load them again, or
  switch the MEGA65 off and on if they load at power-on.

---

## 12. Joysticks

> **Warning: never plug an original Amstrad CPC, CPC+ or GX4000 joystick into
> the MEGA65.** Amstrad wired the port differently. Pressing fire button 1
> makes a short circuit between +5 V and ground.

Use an Atari or Commodore joystick, or a Sega Master System or Mega Drive pad.
The Sega pads give you two buttons: B and C on the Mega Drive pad.

- Plug it in **before** you switch the MEGA65 on and don't press anything
  while the core starts. The core uses that moment to learn how the second
  button rests.
- Port 1 is the CPC's first joystick, the one nearly all games use. If a game
  doesn't respond, try `Swap joystick ports` in the menu.
- Many games also ask you to choose the joystick in their own menu.
- Don't leave a mouse or paddles plugged in. They look like button presses.
- The second joystick types letters and digits in BASIC. That is normal: a
  real CPC does it too.

---

## 13. The MEGA65's own floppy drive

The core can use the MEGA65's 3.5" drive as a real CPC drive. The CPC reads
and writes the disk directly, sector by sector.

> **Your disks are at risk only if you write to them.** Loading and listing are
> safe. `SAVE`, `|ERA` and the two actions marked `!!` in the menu change the
> disk.

### Which disks to use

Use **720K DD** disks. A 1.44 MB HD disk doesn't work as it is: cover the hole
in the corner opposite the write-protect tab with opaque tape and the drive
treats it as DD. That is less reliable than a real DD disk.

A CPC 6128 has a 3" drive. To read these disks on a real CPC, you need a 3.5"
drive connected to it.

### Switch it on

In the menu, open `Internal floppy:` and choose which CPC drive it should be:

| Option | Result |
|---|---|
| `Off` | both drives use `.DSK` files (default) |
| `Drive A:` | the real drive is A:, and B: uses `.DSK` files |
| `Drive B:` | the real drive is B:, and A: uses `.DSK` files |

![The Internal floppy submenu, with the real drive as A:](demopics/v17-floppy.jpg)

Then put a disk in and use it: `CAT`, `RUN"NAME`, `SAVE"NAME`. You can change
disks at any time, as long as the drive LED isn't red.

This is a real disk in the MEGA65's drive, made from a `.DSK` with the copy
function described below:

![A real disk listed from the internal drive](demopics/v17-cat.jpg)

### Format a disk

**This erases the whole disk. There is no undo.**

1. Put the disk in and set `Internal floppy:` to `Drive A:` or `Drive B:`.
2. In the same submenu, choose `FORMAT WHOLE DISK !!`.
3. The LED turns white while it works. A green flash means it is done. `CAT`
   shows 178K free.

### Copy a `.DSK` onto a real disk

**This erases the whole disk too.** The image goes in one drive and the real
disk is the other.

1. Set `Internal floppy:` to `Drive A:`.
2. Load the `.DSK` in `Drive B:`.
3. Put the disk you want to write in the MEGA65's drive.
4. In the submenu, choose `COPY IMAGE TO DISK !!`.
5. Wait for the green flash.

It also works the other way round, with the real drive as B: and the image in
A:. The image is always in the *other* drive.

Normal CPC disks copy well. Copy-protected games usually don't: the copier
writes only 512-byte sectors and skips the deliberate errors that protections
rely on.

### What the drive LED says

| LED | Meaning |
|---|---|
| off | nothing is happening |
| **red** | the CPC is using a disk, real or `.DSK`. **Don't eject** |
| **yellow** | the motor is still turning. Safe to eject |
| **white** | formatting or copying |
| **green flash** | formatted or copied correctly |
| **amber flash** | some tracks failed, or there was no disk |
| **red flash** | refused: the disk is write-protected, or the file isn't a `.DSK` |

The core remembers the `Internal floppy:` setting, but never the two `!!`
actions: they untick themselves when they finish and every time the core
starts. Formatting programs that run on the CPC also work on the real disk.

Don't switch off or change `Internal floppy:` while it is writing: the sector
or track being written would be lost.

---

## 14. Picture and sound

The picture comes out of the HDMI and VGA sockets at the same time.

| Menu line | What it does |
|---|---|
| `HDMI:` | `720p 50 Hz 16:9` (default) for modern televisions and monitors. `576p 50 Hz 4:3` or `576p 50 Hz 5:4` for screens of those shapes |
| `HDMI: CRT emulation` | softens the picture and adds scan lines, like an old monitor |
| `HDMI: Zoom-in` | cuts the borders to make the picture bigger. Only at 720p |
| `Audio improvements` | filters the sound. It was tuned for a C64, so use it if you like it |

VGA is always 576p at 50 Hz. Most monitors accept it, but some small ones shift
the picture or cut it off at one side.

On HDMI, scrolling makes a tiny jump every 12.5 seconds. The CPC runs at 50.08
pictures per second and HDMI at exactly 50, so one is dropped.

---

## 15. When something goes wrong

### Starting up

| What you see | What to do |
|---|---|
| The core stops and names a file | that ROM isn't in `/cpc4mega65/`. Check the folder, the name (lower case, no second extension such as `.rom.bin`) and the size: exactly 16 KB |
| The core can't mount the SD card | take the card out, put it in again and restart |
| Settings are lost at power-off | `m2mcfg` is missing, or is from version 1.4 or older |

### Messages in the menu

| Message | Meaning |
|---|---|
| `Unload the cartridge first` | a cartridge or Dandanator ROM is using the ROM memory. Press SPACE on its line. On the `CPC 6128 Plus` model, choose another model |
| `ROM larger than 16 KB` | expansion ROMs can't be bigger. A Dandanator ROM goes on the `Dandanator:` line |
| `Not a CDT/TZX tape` | the file isn't a tape, or is damaged |
| `Tape larger than 3 MB` | the limit is 3 MB |
| `Not a CPC snapshot` | the file isn't a `.SNA`, or is damaged |
| `Not a CPR cartridge` | the file isn't a `.CPR`, or is damaged |
| `Cartridge too large` | the limit is 768 KB |
| `Empty Dandanator ROM`, `Dandanator ROM too large` | the file is empty, or over 512 KB |

### Messages from the CPC

| Message | Meaning |
|---|---|
| `Syntax error` | a typing mistake. Often a missing `\|`: it is SHIFT + ↑ or SHIFT + @ |
| `Unknown command` | the CPC doesn't know that `\|` command. The plain `CPC 464` has no disk commands |
| `Drive A: disc missing` | no disk in that drive. Load a `.DSK`, then press `R` to retry or `C` to cancel |
| `Drive A: disc write protected` | move the tab on the real disk |
| `NAME. not found` | check the name with `CAT` |

### Programs

| Problem | Try this |
|---|---|
| The tape doesn't start | on the 6128, type `\|TAPE` before `RUN"`, and press a key when it asks |
| A 464 snapshot resets | add `os464.rom` and `basic464.rom` (chapter 8) |
| A game doesn't start on the 6128 | try the `CPC 464` or `CPC 464+DDI-1` model |
| The joystick doesn't respond | choose it in the game's own menu, or tick `Swap joystick ports` |
| A button seems stuck | unplug any mouse or paddles, then restart the core with nothing pressed |
| A real disk can't be read | check that it is DD, or that its HD hole is covered |

### Reporting a problem

Open an issue at
[github.com/dfernande132/CPC4Mega65](https://github.com/dfernande132/CPC4Mega65/issues)
and include:

1. your MEGA65 board, R3 or R6;
2. the version, on the welcome screen;
3. the file you were using, and what you did;
4. for the internal drive, what the LED did.

---

## 16. Technical details

You don't need this chapter to use the core.

**Disks**

- `FORMAT WHOLE DISK !!` writes the CPC DATA format: 40 tracks, one side, 9
  sectors of 512 bytes per track, numbered `&C1` to `&C9`.
- `COPY IMAGE TO DISK !!` formats each track with the image's own sector
  numbers. It keeps deleted-data sectors and skips empty tracks. Sectors of
  other sizes are formatted but left empty. Sectors that the image marks with a
  data error, or without data, are not written.

**Tapes**

- "Stop the tape" marks inside the file are ignored.

**Snapshots**

- Versions 1, 2 and 3 are supported, including compressed version 3 files, with
  64 KB or 128 KB of memory. Snapshots of more than 64 KB always run as a 6128.

**ROMs**

- Files with a 128-byte AMSDOS header are accepted when you load them from the
  menu. The header is skipped.

**Cartridges and Dandanator ROMs**

- Cartridges up to 256 KB always run at full speed. With bigger ones, and with
  Dandanator ROMs, the CPC pauses for about a third of a millisecond the first
  time it needs a page that isn't in fast memory.
- You can also load the 6128+ system cartridge by hand, from the `Cartridge:`
  line. `tools/make_plus_cpr.py`, in the source code, builds a cartridge from
  separate ROM files.
- The GX4000 and the 464+ are not separate models. The analogue joystick
  inputs of the CPC+ are not emulated.

**Joysticks**

- Fire 1 is read from pin 6, fire 2 from pin 9 (POTX) and fire 3 from pin 5
  (POTY). In BASIC, `JOY(0)` gives 16 for fire 1 and 32 for fire 2.
- Joysticks whose second button is wired in parallel with the first, or only
  to ground, give a single button.

---

*CPC4MEGA65 by dfsantos. Based on the MiSTer Amstrad core and the
MiSTer2MEGA65 framework by sy2002 and MJoergen. See `AUTHORS` for the full
credits. The Amstrad firmware is not included.*
