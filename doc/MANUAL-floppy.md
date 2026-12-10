CPC4MEGA65 - The internal floppy drive (version 1.2)
====================================================

An Amstrad CPC 6128 for the MEGA65. This manual covers the **internal floppy
drive**. Everything else (video, sound, keyboard, joystick, `.DSK` images from
the SD card) behaves like any other MiSTer2MEGA65 core.


1. Installing
-------------

1. Copy the `.cor` file for **your** board to the SD card and flash it the
   usual way. `..._r6.cor` for an R6, `..._r3.cor` for an R3.
2. Create a folder called `/cpc4mega65/` on the SD card.
3. **Put the three CPC ROM files in it.** The core does not boot without
   them - they are the Amstrad firmware and they are not mine to distribute,
   so you have to supply them yourself:

   | File | Size | What it is |
   |---|---|---|
   | `/cpc4mega65/os6128.rom` | 16 KB | CPC 6128 firmware / OS |
   | `/cpc4mega65/basic6128.rom` | 16 KB | Locomotive BASIC 1.1 |
   | `/cpc4mega65/amsdos.rom` | 16 KB | AMSDOS (the disk extension) |

   All three are mandatory. If one is missing the core tells you **which**
   file it could not find and stops - so if you get that screen, read the
   filename on it rather than guessing.

4. Copy the `m2mcfg` file **that comes with this version** into the same
   folder. That is where your settings are stored. The menu changed in 1.2,
   so the file from 1.0 or 1.0.1 does not fit: with it, the core starts with
   default settings and does not save anything.

Open the Options menu with the **Help** key.


2. The disks you can use
------------------------

### They must be 720K DD disks

The MEGA65 has a 3.5" HD drive. The CPC writes at double density, so:

- A **720K DD** disk works. That is what you want.
- A **1.44 MB HD** disk does **not**. The drive sees the second hole in the
  corner and switches itself to high density, and nothing will read or write
  correctly. **Cover that hole with a piece of tape** and the drive treats it
  as DD. This is the standard trick and it works, but a taped HD disk is less
  reliable than a real DD disk - if you have real DD disks, use those.

### 3.5" and 3"

A disk written by the MEGA65 is a **3.5"** disk. A standard CPC 6128 has a
**3"** drive, so to use one of these on a real CPC you need a 3.5" drive
attached to it (normally as `B:`).


3. Turning the internal drive on
--------------------------------

In the Options menu, go into **`Internal floppy`**. Inside you choose which of
the CPC's two drives the physical drive takes over:

```
  Off        <- default: both drives are .DSK images from the SD card
  Drive A:   <- the physical drive becomes the CPC's A:
  Drive B:   <- the physical drive becomes the CPC's B:
```

The other drive keeps working as a normal `.DSK` image.


4. Using it
-----------

There is nothing else to do. Put a disk in and use it from the CPC as you
would use a real drive:

```
CAT
RUN"GAME
SAVE"PROG
|ERA,"OLD.BAS"
|CPM
```

Every read and every write goes to the physical disk, one sector at a time,
when the CPC asks for it. A `SAVE` is on the disk by the time the `Ready`
prompt comes back.

- **No disk in the drive**: AMSDOS says `Drive A: disc missing`, as on a real
  CPC.
- **Write-protected disk**: AMSDOS says `Drive A: disc write protected`. Move
  the tab in the corner of the disk.
- **Changing disks**: just swap them. Nothing is kept in memory, so there is
  nothing to refresh. Do not eject while the LED is red (see section 7).

Formatting from the CPC works too: a CPC formatting program sends its format
commands to the drive like any other command.


5. Formatting a disk from the menu
----------------------------------

**This destroys everything on the disk. There is no undo.**

1. Put the disk in and set `Internal floppy` to `Drive A:` or `Drive B:`.
2. Tick **`FORMAT WHOLE DISK !!`**.
3. The LED goes **white** while it writes, track by track.
4. A **green** flash means it worked. `CAT` it from the CPC: a freshly
   formatted disk shows 178K free.

What gets written is the CPC **DATA** format: 40 tracks, one side, 9 sectors
of 512 bytes per track, sector IDs `&C1` to `&C9`.

If the LED flashes **red**, the disk is write-protected: move the tab in the
corner. If it flashes **amber**, there was no disk in the drive, or some
tracks failed.


6. Copying a `.DSK` onto a real disk
------------------------------------

**This also destroys everything on the target disk.**

The image comes from one drive, the physical disk is the other.

1. Set `Internal floppy` to **`Drive A:`**.
2. Mount the `.DSK` you want to copy in **`Drive B:`** (the normal way, from
   the SD card).
3. Put a blank or expendable disk in the MEGA65's drive.
4. Tick **`COPY IMAGE TO DISK !!`**.
5. White LED while it writes, then a **green** flash.

It works the other way round too: internal drive as `B:`, image mounted in
`A:`. The rule is simply that the image must be in the *other* drive.

Each track is formatted with the image's own sector IDs, and then its
sectors are written. A file that is not a `.DSK` or EDSK image is refused with
a **red** flash before the disk is touched.

### What it does not copy

The copier writes **512-byte sectors** - CPC DATA and SYSTEM disks, and nearly
every ordinary CPC disk. Deleted-data sectors are written as deleted, and
tracks that are empty in an EDSK are skipped.

It does **not** reproduce copy protection. Sectors of any other size are left
formatted but empty, and sectors that the image records with a data error or
without a data field are not written. A protected game copied this way will
usually not load. An **amber** flash at the end means some track or sector
could not be written.


7. The drive LED
----------------

| LED | Meaning |
|---|---|
| off | nothing is happening |
| **red** | the CPC is reading or writing a disk right now |
| **yellow** | the physical drive is spinning, nothing is being transferred |
| **white** | `FORMAT` or `COPY` from the menu is writing |
| **green flash** | `FORMAT` / `COPY` finished correctly |
| **amber flash** | finished with failed tracks or sectors, or there was no disk |
| **red flash** | refused: the disk is write-protected, or the file is not a `.DSK` |

Red also lights up for the `.DSK` image drives, because the CPC is using a
disk there too.

**Do not eject a disk while the LED is red.** Once it is not red, everything
the CPC wrote is on the disk. Yellow is safe: the motor keeps turning for a
few seconds after the last access, as on a real drive.


8. Things worth knowing
-----------------------

- **Actions are never remembered.** `FORMAT` and `COPY` are cleared every time
  the core starts, on purpose - a core switched off with `FORMAT` ticked would
  otherwise format whatever disk was in the drive at power-on. `Internal
  floppy` *is* remembered, because it is a setting.
- **Actions untick themselves** when the operation ends, so you can run the
  same one again without clearing it first.
- **Do not switch the drive off in the middle of a write.** The write gate
  closes immediately, which is correct, but the sector or track being written
  is lost.
- Only the CPC **6128** is implemented. No tape yet. The 464, the 664 and
  tape support are on the roadmap.


9. If something goes wrong
--------------------------

Three things identify most problems on their own:

1. **Which MEGA65 you have**, R3 or R6.
2. **What the LED did**, and what AMSDOS said on screen, if anything.
3. **Which disk**, if a particular one is involved. For `COPY` problems, the
   `.DSK` file itself is the best thing to send: whether it copies depends
   on the file, so it can be reproduced here without your disk.
