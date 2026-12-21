How to update CPC4MEGA65
=========================

The following changes have been made to the original MiSTer-devel/Amstrad_MiSTer
core, and to the shared MiSTer2MEGA65 framework (`M2M/`). As soon as you update
`CORE/Amstrad_MiSTer/` or the framework, make sure you re-apply the changes described here.

MiSTer core Amstrad_MiSTer
--------------------------

### Removed the embedded "hid" instance from `rtl/Amstrad_motherboard.v` - replaced by `CORE/vhdl/keyboard.vhd`, a MEGA65-native matrix translator

The original `Amstrad_motherboard.v` instantiates `hid` (`rtl/hid.sv` - a PS/2-scancode-to-
CPC-matrix decoder that also handles joystick-as-keys and mouse) directly inside itself,
taking `ps2_key`/`ps2_mouse`/`joy1`/`joy2`/`right_shift_mod`/`keypad_mod` as top-level inputs
and producing the matrix internally (`Y` = row select from the i8255's `portC[3:0]`, `X` =
column data fed into the YM2149's `IOA_in`). `Amstrad_motherboard.v` was modified to:

* Remove the internal `hid HID(...)` instantiation.
* Remove six top-level ports that only fed `hid`: `joy1`, `joy2`, `right_shift_mod`,
  `keypad_mod`, `ps2_key`, `ps2_mouse` - and three top-level outputs `hid` used to drive:
  `key_nmi`, `key_reset`, `Fn` (NMI/reset-via-keyboard shortcuts and the F-key-with-Alt
  vector; none of the three defined milestones through M6 use them).
* Add two new top-level ports in their place: `kbd_row_o` (4 bits, out - what `portC[3:0]`
  used to feed straight into `hid`'s `Y` input) and `kbd_col_i` (8 bits, in - what `hid`'s
  `X` output used to drive into the YM2149's `IOA_in`).
* `assign kbd_row_o = portC[3:0];` replaces the removed `.Y(portC[3:0])` connection;
  `.IOA_in(kbd_col_i)` replaces the removed `.IOA_in(kbd_out)`. `joy1_sel`/`joy2_sel` (derived
  from `portC[3:0] == 9/6`, unrelated to `hid` itself) are untouched.

**What plugs into those two ports**: `CORE/vhdl/keyboard.vhd` - a MEGA65-native translator,
same architectural role as `keyboard.vhd` in QL4M65/C64MEGA65 (both of which replaced their
own core's PS/2-consuming keyboard submodule the same way, rather than synthesizing fake
PS/2 scancodes from MEGA65 key events). It maps `kb_key_num_i`/`kb_key_pressed_n_i` directly
to the real CPC row/column matrix (the exact row/column table was extracted from
`rtl/hid.sv`'s own PS/2-scancode case statement, not guessed or taken from external
documentation - see `core/.research/PORTING-PLAN.md`, section "M1B", for the full table and
what was deliberately left unmapped for M1: the CPC's dedicated numeric-keypad Enter/./Copy
keys, the `[ ] \` symbol keys, half of the keypad's F0-F9 shortcuts, and the row6/row9
joystick-as-keyboard overlay - none of which have a direct MEGA65 key or are needed to reach
the M1 boot criterion).

Files that stay in the repository but excluded from the Vivado compile list (not deleted):
`rtl/hid.sv` (its logic is re-implemented in `CORE/vhdl/keyboard.vhd`; it also contains the
unused `mouse_axis` submodule, since mouse support is backlog, not in any of the six defined
milestones).

When updating from a newer upstream `Amstrad_motherboard.v`: re-apply this same surgery -
find wherever `hid HID(...)` is instantiated, delete it and the six/three ports it exclusively
used, re-expose `kbd_row_o`/`kbd_col_i` the same way. `CORE/vhdl/keyboard.vhd` doesn't need to
change unless the ports themselves change or the real CPC matrix layout is found to differ
from what `rtl/hid.sv` encoded (unlikely - that file itself hasn't changed across MiSTer-devel
Amstrad_MiSTer history as far as this project has checked).

### `rtl/Amstrad_motherboard.v`: named the "video_fetch" always block (Vivado build fix, 2026-09-05)

**Symptom**: `[Synth 8-10632] declarations are not allowed in an unnamed block` on the
`always @(posedge clk) begin ... reg cas_n_old; ... end` block (video fetch pipeline,
originally around line 196) - legal SystemVerilog (unnamed blocks may declare local
variables), rejected by Vivado's stricter plain-Verilog-2001 parser. Same class of issue
QL4M65 hit in `zx8301.v`/`zx8302.v`/`mdv.v`, but **the usual fix (mark the whole file
SystemVerilog in `build_core.tcl`) does not work here**: this file instantiates `T80pa`
with a port named `.do(D)`, and `do` is a reserved SystemVerilog keyword (`do...while`) -
marking the file SystemVerilog turns that legal Verilog-2001 port association into a
syntax error (`[Synth 8-2716]`/`[Synth 8-10307]`).

**Fix**: gave the block a name (`always @(posedge clk) begin : video_fetch`) instead -
Verilog-2001 allows local declarations inside a *named* block, so this needed no
SystemVerilog reclassification at all, and doesn't touch anything else in the file
(`Amstrad_MMU.v`/`i8255.v`/`UM6845R.v` hit the identical unnamed-block issue on their own
`old_wr`/`old_we`/`vsc`+`vsync_allow` declarations, but none of them instantiate anything
with a `do` port, so those three were simply marked SystemVerilog in `build_core.tcl`
instead - a build-setting-only fix, no source change).

When updating from a newer upstream `Amstrad_motherboard.v`: re-apply the same block name if
the video-fetch `always` block (or any other block gaining a local declaration) is still
unnamed and Vivado flags it again - check first whether the file can simply be marked
SystemVerilog (cheaper), and only fall back to naming the block if a keyword collision like
`do` blocks that.

### `rtl/u765/u765.sv`: made the two internal sector/track buffers dual-clock (Milestone 2, 2026-09-06)

**Why**: in MiSTer, `u765` is a single-clock module - `clk_sys` drives both the FDC state
machine and the SD-card side. In M2M that split is not optional: the Porting Guide (Part III
section 3.I.3) states that `vdrives.vhd`'s `sd_lba`/`sd_rd`/`sd_wr`/`sd_ack`/`sd_buff_*` ports
run in the **QNICE clock domain**, not the core's, and it points at C64MEGA65's `iec_drive` as
the reference - a module that is dual-clock by design (`clk` = core, `clk_sys` = *"SD card
clock for writing to the drives' internal data buffers"*). QL4M65 reused MiSTer's `sd_card.sv`,
which has the same split built in (`clk_sys`/`clk_spi` plus an `altsyncram` buffer with
separate `clock0`/`clock1`). `u765` has no such second clock, so it had to be created.

**What changed** (three small edits, no state machine touched):

* `u765_dpram`: its single `clock` port became `clock_a` (SD side) and `clock_b` (FDC side).
  It was already a textbook inferred true-dual-port RAM, so Vivado infers a genuine
  dual-clock BRAM from it unchanged otherwise.
* `u765`: new top-level input `clk_sd`, wired **only** to `clock_a` of `tinfo_ram` and
  `sector_ram`. Everything else still runs on `clk_sys`.
* Three core-domain signals select where a port-A write lands (`sd_buff_type`, `tinfo_ds0`,
  `tinfo_hds`). Rather than synchronize them inside this file, they are exported as
  `sd_sel_o[2:0]` and come back already synchronized as `sd_sel_sd_i[2:0]`; the crossing
  itself is an `xpm_cdc_array_single` in `CORE/vhdl/main.vhd`. **This split is not stylistic
  and it is not optional** - see the note below.
* `sd_ack` became **two** ports, `sd_ack` and `sd_ack_sys`, because it has two consumers in
  two different domains - something that simply did not exist in MiSTer, where the whole
  module ran on one clock. `sd_ack` (QNICE domain, used as-is with no synchronizer) gates the
  write enable of the buffers' port A, which is clocked by `clk_sd`. `sd_ack_sys` (core
  domain, pre-synchronized outside by an `xpm_cdc_single`) feeds `sdcontrol`'s `ack` shift
  register. Feeding port A from the core-synchronized copy instead creates a *new* crossing
  into a QNICE-clocked BRAM's `ENBWREN` - a mistake this port actually made and measured
  (`WNS = -3.116 ns` on exactly that path, second M2 build).

**Why no synchronizer logic lives inside this file.** The first M2 build did it the obvious
way: plain 2-FF synchronizers written in RTL right here, plus letting `u765`'s existing
6-stage `ack <= {ack[4:0], sd_ack}` chain absorb the incoming `sd_ack`. Vivado reported
`WNS = -4.982 ns` with 8 failing endpoints, and the four large violations were *exactly* those
four hand-written crossings. A synchronizer written as ordinary RTL carries no timing
exception with it, so the analyzer treats the crossing as a synchronous path and demands a
phase relationship between `main_clk` (64 MHz) and `qnice_clk` (50 MHz) that does not exist.
Worse, the `ack` shift register was synthesized as an **SRL** (a LUT-based shift register, not
adjacent flip-flops), which is not a valid metastability filter at all. The one crossing that
did *not* appear in the violation list was the one already using `xpm_cdc_array_single` - the
XPM macros ship their own `set_max_delay -datapath_only` constraints. So every core/QNICE
crossing of the FDC now lives in `main.vhd` as an XPM macro, and this file keeps zero CDC
logic and zero Xilinx-specific code (it gains two ports instead, which stays portable).

**What deliberately did NOT change**: the `sdcontrol` block stays in the core clock domain.
Its handshake with the `fdc` block is a *level held until acknowledged* protocol with
turnarounds measured in microseconds (`u765.sv` around lines 1143-1151 and 235-238), so
leaving both blocks in the same domain means no CDC is needed there at all. The only thing
that genuinely forces a domain change is the byte pump, because the QNICE firmware sets
`sd_buff_addr` and reads `sd_buff_din` combinationally in the same access - a round trip that
cannot be synchronized without a per-byte handshake. Making the buffer dual-clock removes that
round trip entirely, which is exactly what `sd_card.sv` does. `sd_ack` is now pre-synchronized
into the core domain by an `xpm_cdc_single` in `main.vhd`, so the existing 6-stage `ack` chain
becomes a plain same-domain edge filter, which is all it was ever good for.

Full reasoning, including the two designs that were considered and rejected, is in
`core/.research/PORTING-PLAN.md` section 9.

When updating from a newer upstream `u765.sv`: re-apply the same three edits. If upstream ever
gains its own second clock for the SD side, drop this exception and use theirs instead.

Also note that `main.vhd` re-implements the FDC bus glue that lives in the original top-level
`Amstrad.sv` (address decode `fdc_sel`, `io_rd`/`io_wr`, the motor latch and the `ready`
flags, `Amstrad.sv:732-780` and `959-960`), because this port instantiates
`Amstrad_motherboard` directly and never uses `Amstrad.sv`. That is new code on our side, not
a modification of a MiSTer file, but it needs re-checking against upstream in the same way.

### `rtl/u765/u765.sv`: track-info cache invalidation from outside (`tinfo_flush`) and a state readout (Milestone 4, 2026-09-17)

**Why**: this port rewrites the mounted disk image **in RAM, behind the module's back** -
`CORE/vhdl/floppy_dsk.vhd` fills the mount buffer with an image built from the physical
floppy - and `u765` caches the per-track sector list (`i_secinfo_valid` /
`image_trackinfo_dirty`), invalidating it only when an image is mounted. Without telling it,
it keeps using the sector list of the **previous** image. A real CPC `.dsk` stores its
sectors in physical, interleaved order (Bruce Lee: `C1 C6 C2 C7 C3 C8 C4 C9 C5`) while we
place ours in logical order, so the result is a **fixed permutation**: some directory entries
correct and the rest garbage, identical on every attempt.

**What changed** (two small additions, no state machine touched):

* New input `tinfo_flush`. The request is **latched** into `tinfo_flush_pend` and applied
  only while `!tinfo_lock && state == COMMAND_IDLE`, after which
  `image_trackinfo_dirty` is set and `i_secinfo_valid` cleared - the same path the module
  itself uses when changing track, so it cannot deadlock.
* New output `dbg_state` (16 bits, registered): `image_ready`, `i_scan_lock`,
  `tinfo_lock`, idle, `image_edsk`, `image_trackinfo_dirty`, the pending request,
  `image_scan_state` for both units and `i_secinfo_valid`. Purely an observation surface;
  nothing reads it inside the module.
* M5022: second observation output `dbg_state2` (16 bits): `i_current_drive`,
  `sector_search_state`, `seek_state[1:0]` and `state`. Read-only, for post-hang dumps.

**Why the latch is not stylistic.** The first attempt (build M4015) drove the invalidation
straight in and **held it for ~4 us** from outside. That gave `Read fail` with an EDSK
mounted and, in M4016, hung even the case that previously worked: holding it restarts
sequences that are in flight. The mechanism was right, the delivery was not.

Note also that the first attempt looked wrong for a second reason that had nothing to do with
this file: our own track-0 header was being written one slot late (`floppy_scan.vhd`, fixed
in M4021), so forcing `u765` to read our headers exposed a header full of `0xE5`. Both
causes had to be closed before this could work.

**What deliberately did NOT change**: `img_mounted` handling, the mount scan, the offsets
table and everything about `image_edsk`. Simulating a fresh mount by pulsing `img_mounted`
was tried (build M4014) and **hung the drive**: `image_ready` stayed 0 and AMSDOS retried
forever with the motor spinning. That is still unexplained and is deliberately not attempted
here.

When updating from a newer upstream `u765.sv`: re-apply both additions. If upstream ever
grows its own way of signalling "the image changed underneath you", drop this exception and
use theirs.
### `rtl/crt_filter.v`: NOT modified - an analog-framing change was tried and reverted (2026-09-06)

Recorded here so nobody re-derives it. `blankgen`'s line raster is genuinely lopsided: with
`hborder` counting at `CE_4` (4 MHz, one tick = 0.25 us) over a 256-tick / 64 us line, the split
is 4.00 us of HSYNC pulse + **8.25 us** of back porch + 48.00 us of active + **3.75 us** of
front porch. Real PAL uses about 5.7 us of back porch, so 8.25 is long and it does push the
picture rightwards.

`BEGIN_HBORDER`/`END_HBORDER` were briefly changed to 40/232 (splitting the 48 non-active ticks
evenly, 6.00 us each side, keeping exactly the same 192 active ticks so no pixel is lost) to
chase a report of the VGA image sitting right with its right edge off the panel. **Reverted**:
the user then observed the *stock MEGA65 core* misframing the same way on the same monitor, which
isolates the cause to the monitor's handling of a non-VESA 50 Hz mode, not to this core. The
change fixed nothing observable, and a modification to a vendored third-party file has to earn
its keep - every one of them is debt to re-apply on the next upstream update.

Confirmed again on 2026-12-10 (v1.2, M5101): the same small 10" VGA monitor showed the CPC
picture shifted right and cut at the right edge (and the Oric4MEGA65 core shifted too), while
another monitor shows the same build correctly. No change made.

Keep in mind if analog framing ever matters again (a different monitor, the R3 build): the
measurement above still stands, the change is two constants, and it does **not** affect HDMI
(ascal scales whatever `HBLANK`/`VBLANK` delimit, and that region keeps its size - only *when*
it happens inside the line changes).

MiSTer2MEGA65
-------------

### `M2M/vhdl/top_mega65-r6.vhd`: routed the internal floppy drive pins to the core (Milestone 4, 2026-09-09)

The template ties all ten FDC **outputs** to their inactive level right in the top level
(`f_density_o`, `f_motora_o`, `f_motorb_o`, `f_selecta_o`, `f_selectb_o`, `f_side1_o`,
`f_stepdir_o`, `f_step_o`, `f_wdata_o`, `f_wgate_o`) and leaves the five **inputs**
(`f_diskchanged_i`, `f_index_i`, `f_rdata_i`, `f_track0_i`, `f_writeprotect_i`) unconnected.
That is why these signals do not appear in `framework.vhd` at all: **the framework never routes
them anywhere**. Milestone 4 needs them, so the tie-offs were replaced by a wiring of all
fifteen into the `CORE : entity work.MEGA65_Core` instance.

**Only this one framework file changes.** `framework.vhd` does not instantiate the core -
`top_mega65-r6.vhd` instantiates `i_framework` (line 574) and `CORE` (line 757) separately and
wires them together - so there is nothing to thread through the framework itself.

Verified before writing any of this: **no sibling core does this**. Searching `f_motora`,
`f_rdata`, `f_index`, `f_track0` and `f_stepdir` across QL4M65, C64MEGA65 and AExp finds them
only in each project's own copy of the framework top levels and XDC constraints, never in any
`CORE/` directory. There was no precedent to copy, which is why `CORE/vhdl/floppy_phys.vhd` is
written from scratch.

Only the R6 top level is touched, because R6 is the only board this project builds for so far.
The same change will be needed in `top_mega65-r3/r4/r5.vhd` when other boards are added.

See `core/.research/PORTING-PLAN.md` section 4.2 for why the M1A memory subsystem redesign
did **not** require any framework or core file changes (it replaces `rtl/sdram.v`, excluded
wholesale from the build rather than modified, with two new `dualport_2clk_ram` instances in
`CORE/vhdl/main.vhd`/`mega65.vhd`, files the porter already owns per the Porting Guide, Part
III section 3.I.1).

### `M2M/vhdl/vdrives.vhd`: guarded the `img_mounted`/`cache_dirty`/`cache_flushing` CDC block against `VDNUM=0` (Vivado build fix, 2026-09-05)

**Symptom**: `ERROR: [Synth 8-6058] Synth Error: [XPM_CDC 5-4] WIDTH (0) is outside of valid
range of 1-1024` on `i_cdc_q2m_img_mounted` (an `xpm_cdc_array_single` instance,
`vdrives.vhd:237-250`), found on the first real Vivado build attempt of this project. CPC4MEGA65
has no floppy disk support yet (that's Milestone 2), so `globals.vhd` sets `C_VDNUM := 0` -
this is documented elsewhere in the Porting Guide as a supported, intentional configuration
("Milestone 1 del port del Amiga: C_VDNUM=0 ... "), but this specific CDC instance computes
its `WIDTH` generic as `3 * VDNUM`, which is exactly `0` when `VDNUM=0` - outside
`xpm_cdc_array_single`'s valid `WIDTH` range of 1-1024. The other two `xpm_cdc_array_single`
instances in the same file (`i_cdc_qnice2main`, fixed `WIDTH=35`; `i_cdc_main2qnice`,
`WIDTH = 1 + VDNUM`, minimum 1) don't have this problem.

**Fix**: wrapped the `i_cdc_q2m_img_mounted` instantiation in `if VDNUM > 0 generate ...
end generate` - when `VDNUM=0` there is nothing to synchronize anyway (every signal this CDC
touches is already a null-range `std_logic_vector(VDNUM-1 downto 0)` in that case), so
skipping the instance entirely is correct, not just a workaround for the width check.

**Why QL4M65/C64MEGA65/AExp never hit this**: verified by diffing this file against all three
projects' own copies (all cloned locally under `learning_cores/`) - none of them has the
`cache_dirty_o`/`cache_flushing_o` synchronization block (`i_cdc_q2m_img_mounted` and its
`WIDTH => 3 * VDNUM`) at all. It's a newer addition to upstream M2M, added after those three
projects pinned their own copy of `vdrives.vhd` and never updated it since. QL4M65 and AExp
both currently ship with `C_VDNUM = 0` too (confirmed in their own `globals.vhd`) - so this
isn't a case of them handling the edge case correctly, they simply never had the code that
has the bug. CPC4MEGA65 is (as far as this project has checked) the first of the four to
build against the current upstream `vdrives.vhd`, hence the first to hit it. Worth reporting
upstream at some point (not done yet, this is local-only per the user's "no GitHub yet" rule).

**Status since Milestone 2 (2026-09-06)**: with `C_VDNUM := 2` this guard is no longer
exercised - the `VDNUM=0` path it protects is now dead code in this project. It is kept
deliberately: the upstream bug is real and still unreported, and dropping the guard would
mean re-discovering it if the core ever goes back to `VDNUM=0` (or if another port copies
this framework tree). It is simply no longer on our critical path.

When updating from a newer upstream `vdrives.vhd`: re-check whether this has been fixed
upstream (search for `3 * VDNUM` near an `xpm_cdc_array_single` generic map); if the fix is
already there, drop this exception and remove the `generate` wrapper we added. If not, keep
the guard.


### `M2M/rom/shell.asm`: `FLUSH_CACHE` no mata el core cuando la unidad no tiene fichero (Milestone 4, 2026-09-20)

Etiqueta en el codigo: `M2M-EXCEPTION flush-no-file`.

**El fallo del framework.** `FLUSH_CACHE` comprobaba el manejador de fichero asi:

    MOVE    HNDL_VD_FILES, R1
    ADD     R0, R1
    MOVE    @R1, R1                 ; R1: image-file handle
    ...
    CMP     0, R1
    RBRA    _FC_PREP, !Z
    MOVE    ERR_FATAL_FZERO, R8
    RBRA    FATAL, 1

Pero `HNDL_VD_FILES` es un array de **punteros a bloques `FAT32$FDH_STRUCT_SIZE`
reservados estaticamente** (`shell_vars.asm`), y `VD_INIT` los inicializa por **doble
indireccion** (`vdrives.asm:23-28`): lo que pone a cero es el primer campo de la
estructura, `FDH_DEVICE`, no el puntero.

O sea que `R1` **nunca vale cero** y esa guarda no puede dispararse jamas. Es codigo
muerto. Con la unidad sin montar, `f32_fseek` se lanza sobre un manejador que nunca se
abrio, con el numero de cluster a 0, y el Shell muere con `ERR_FATAL_SEEK` y el codigo
`0xEE17` = `FAT32$ERR_ILLEGAL_CLUS`.

**Como nos aparecio.** Desde M4031 se puede leer un disquete fisico **sin montar ninguna
imagen**: el core llena el buffer de montaje directamente. Si despues el CPC escribe algo,
`HANDLE_DRV_WR` lo sirve sin problema (no usa manejador) y marca la cache sucia; dos
segundos despues `FLUSH_CACHE` intenta volcarla a un fichero que no existe y tumba la
maquina. Le paso al usuario con un `SAVE"HOLA.BAS"`.

**El arreglo.** Comprobar `@R1` (el campo `FDH_DEVICE`) en vez de `R1`, y si no hay fichero
abierto **saltarse el volcado** en vez de provocar un error fatal: se salta a `_FC_DONE`,
que marca la cache como limpia y vuelve por la salida normal. Marcarla limpia es necesario;
si no, el Shell reintentaria el volcado indefinidamente.

**Por que no es fatal.** Que la cache se ensucie sin fichero detras es una situacion
legitima en cuanto el core puede llenar el buffer por su cuenta. La respuesta correcta es
no volcar nada, no matar la maquina.

**Alcance.** Afecta a CUALQUIER core de M2M cuyo lado del core pueda ensuciar la cache de
una unidad virtual sin imagen montada. Pendiente de reportar aguas arriba junto con el
`ROSM_SAVE` (ese ya arreglado por sy2002 en `bcb34f4`, traido a nuestro arbol y verificado
identico byte a byte al de arriba).

**Al actualizar desde un M2M mas nuevo**: comprobar si la guarda ya mira `@R1`. Si es asi,
quitar esta excepcion.
QNICE
-----

No changes.

### `M2M/rom/shell.asm`: rodaja de tiempo para el firmware del core en `HANDLE_IO` (Milestone 4, 2026-09-20)

Etiqueta en el codigo: `M2M-EXCEPTION core-io-hook`.

**Que se anade.** Una sola linea al principio de `HANDLE_IO`:

    _HANDLE_IO_0    RSUB    HANDLE_CORE_IO, 1

`HANDLE_CORE_IO` pasa a ser una llamada obligatoria al firmware del core, del mismo rango
que `SUBMENU_SUMMARY` o `PREP_START`: el framework la llama, el core la implementa.

**Por que hace falta.** El framework tiene ganchos para que el core reaccione a lo que hace
el USUARIO (seleccionar una opcion, montar una imagen, abrir un submenu), pero ninguno para
que reaccione a lo que hace el PROPIO CORE. Y eso es justo lo que pide una accion larga:

  * el usuario marca "Read disk now" y el core se pone a leer los 40 tracks,
  * 26 segundos despues el core termina,
  * y el bit del menu **sigue puesto**, porque los bits del menu los escribe el Shell y el
    core solo los lee.

Sin este gancho hay que desmarcar a mano antes de poder volver a lanzar la misma accion, y
mientras tanto el motor de la disquetera sigue girando: para el core, la operacion no ha
terminado. Con acciones destructivas en el menu (FORMAT, COPY) eso no es solo incomodo.

**Por que en `HANDLE_IO` y no en el bucle principal.** `HANDLE_IO` lo llama el bucle
principal del Shell **y ademas todos los bucles de espera bloqueantes** que hay dentro del
OSD, del explorador de ficheros y del montaje. Colgarse del bucle principal dejaria al core
sin atender justo cuando el usuario esta con el menu abierto, que es cuando mas falta hace.
Va al principio y despues de la deteccion de cambio de tarjeta, asi que `SD_CHANGED` esta
fresco.

**Contrato que cumple `HANDLE_CORE_IO`** (`CORE/m2m-rom/m2m-rom.asm`):

  * preserva todos los registros (`SYSCALL(enter/leave)`),
  * vuelve rapido: esto es multitarea cooperativa, no un hilo. La ruta comun -sin cambio de
    estado y sin nada pendiente- sale sin tocar nada,
  * puede cambiar la ventana RAMROM, que es lo que necesita para leer el dispositivo de
    estado del core.

**Idea y contrato tomados de AExp**, que tiene una excepcion equivalente. No es un invento
nuestro: es un hueco real del framework que a otro port le hizo falta tapar igual.

**Para upstream.** Esto deberia ser un gancho del framework, no un parche. Va a la lista de
cosas que contarle a sy2002, junto con `flush-no-file` y con que el fichero de ajustes
guarda los bits de ACCION igual que los de configuracion (ver `PREP_START` en
`CORE/m2m-rom/m2m-rom.asm`): cualquier core con una accion destructiva en el menu la
ejecuta al arrancar si se guardo marcada.

### `M2M/vhdl/top_mega65-r3.vhd`: las mismas patillas de la disquetera que ya llevaba el R6 (Milestone 4, 2026-09-21)

Etiqueta en el codigo: `CPC4MEGA65 M4056`.

**Que se cambia.** Exactamente lo mismo que la excepcion del R6, un ano de builds despues:

  * se quitan las diez ataduras a inactivo que trae la plantilla (`f_density_o <= '1'`,
    `f_motora_o <= '1'` ... `f_wgate_o <= '1'`),
  * y las quince senales `f_*` se conectan al port map de `CORE`.

**Como aparecio.** La regla del proyecto era compilar **solo para R6** hasta la release, asi que
cuando M4 cableo la disquetera se cableo un solo top. La primera sintesis de R3, ya para la
prerelease, murio en seco:

    ERROR: [Synth 8-9486] formal port 'f_index_i' has no actual or default value
                          [M2M/vhdl/top_mega65-r3.vhd:878]

Que fallara asi es lo correcto y conviene dejarlo dicho: los puertos de `CORE` **no tienen valor
por defecto**, y por eso el error es de elaboracion. Si los tuvieran, el R3 habria compilado
limpio, habria arrancado, y la disquetera no habria movido un dedo - y eso lo habria descubierto
el tester, no nosotros.

**Lo que no hizo falta tocar, y podia haber sido un problema serio.** El `MEGA65-R3.xdc` **ya
declaraba las quince patillas**, y en las MISMAS posiciones de encapsulado que el del R6 (M2 para
`F_INDEX`, M5 para `F_MOTEA`, P1 para `F_RDATA1`, N2 para `F_TRCK0`, N3 para `F_WGATE`...). O sea
que el conector de disquetera es el mismo en las dos placas y no hubo que deducir ni inventar
nada del hardware. Si hubieran diferido, esto no se arregla leyendo codigo: haria falta el
esquematico de la placa.

**Estado.** Compila con WNS +0,203 ns y WHS **+0,003 ns**. El WNS es holgado; el WHS son TRES
picosegundos, el margen mas estrecho de todo el proyecto. Es hold, no setup, asi que no se
arregla bajando frecuencia: o ruto bien o no. Vivado dice que si. Queda anotado porque si el
tester de R3 reporta algo intermitente, este es el PRIMER sitio donde mirar, no el ultimo.

**Sin probar en hardware.** Todo lo que esta verificado contra un CPC 6128 real se verifico en un
R6. En R3 la disquetera no la ha movido nadie todavia.

### `VERSIONS.md` -> `doc/m2m/VERSIONS.md`: movido de sitio, no modificado (publicacion de la 1.0, 2026-09-24)

Es el historial de versiones DEL FRAMEWORK, y venia en la raiz de la plantilla. Al
publicar el repositorio quedaba en la raiz junto a nuestro `CHANGELOG.md`, empezando por
"Version 2.0.1 - February 22, 2025" y hablando de un issue del core del C64: cualquiera
lo leia como el historial de versiones del CPC. El contenido no se toca ni una coma; solo
cambia a la carpeta donde ya estan los demas documentos del framework, que es donde el
lector ya sabe de quien es lo que esta leyendo.

### `M2M/MEGA65-R3.xdc` y `M2M/MEGA65-R6.xdc`: pblock de la HyperRAM (Milestone 5, 2026-12-09)

**Que**: se anade el `pblock_i_hyperram` (`SLICE_X0Y200:SLICE_X7Y224`), copiado literalmente de
la rama `develop` de MiSTer2MEGA65 (commit `a005873`, "Fix HyperRAM receive timing on MEGA65
R3-R6"), que todavia no esta en ninguna release (sera la V2.1.0).

**Por que**: el camino critico de todas nuestras builds de M5 era el de la HyperRAM del framework
(`hr_rwds`, restriccion de 2 ns), con WNS de solo +0,035 ns en M5021. Upstream explica que sin el
pblock la FIFO de recepcion puede quedar lejos del banco de E/S y ese retardo maximo se incumple.

**Al actualizar M2M**: cuando salga la V2.1.0 este cambio ya vendra incluido; basta con no
duplicarlo.

### `M2M/QNICE` (submodulo): de `2eb27dd` a `5ccb507` (Milestone 5, 2026-12-09)

El mismo commit que fija la rama `develop` de MiSTer2MEGA65. Trae los arreglos de la biblioteca
FAT32 del monitor (fin de la cadena de clusters, comprobacion de desbordamiento de direccion de
sector, y la escritura del buffer de sector antes de rellenarlo, que corrompia en silencio una
escritura en curso al abrir un fichero o directorio). Lo demas son pruebas, emulador y targets de
QNICE standalone que el framework no usa. El firmware del Shell se reensambla en cada build
(`synth_pre.tcl`), asi que no hay ROM que regenerar a mano.

### `CORE/Amstrad_MiSTer/rtl/u765/u765.sv`: unidad fisica (Milestone 5, M5100, 2026-12-09)

**Que**: la unidad elegida como disquetera fisica (`ph_en`, `ph_drv`) deja de pasar por la imagen
EDSK y por la SD. Cada sector se pide por (C,H,R,N) a `fdc_phys.vhd` y la orden **se queda
esperando** la respuesta (estado nuevo `COMMAND_PH_WAIT`, el 45, al final del enum para no mover
la numeracion que lee el diagnostico). Etiqueta en el codigo: `CPC4MEGA65 M5100`.

- **Puertos nuevos** `ph_*`: peticion por conmutacion (`ph_req` cambia, el resto estable con
  el; la respuesta esta cuando `ph_done == ph_req`), operacion (leer, escribir, READ ID, un ID de
  FORMAT), C/H/R/N, cara, marca de borrado, GPL y relleno de FORMAT, cilindro presente (`ph_pcn`,
  la cabeza lo sigue), ST2:ST1 de vuelta, marca F8 leida, el ID de READ ID, y el puerto de bytes
  (`ph_addr` = `buff_addr`, `ph_q` un ciclo despues; `ph_we`/`ph_wd` para escribir).
- **Lectura** (`EXEC1` -> `PH_WAIT` -> `EXEC6`): sin `EXEC2..5` (busqueda en la imagen, peticion
  de bloque). Errores reales: MA/ND/WC y demas terminan sin datos; DE+DD entrega los datos y el
  error sale en `EXEC8`, como en un uPD765. Datos borrados: CM en ST2; SK los salta.
- **Escritura**: los bytes del CPC van al buffer de `fdc_phys`; al acabar el sector, `PH_WAIT`
  hasta que esta grabado. Nada queda pendiente.
- **Multisector**: `EXEC8` vuelve a `EXEC1` (no a `EXEC2`). Con MT solo cambia el bit 0 de H (el
  original hace `~i_h`, que invierte los 8 bits; se deja asi para la unidad de imagen).
- **FORMAT**: se guardan GPL y D (antes se tiraban) y la cara (`hds <= din[2]`, que el original
  no guardaba: ahora el ST0 la refleja tambien para la unidad de imagen). Cada ID va a la unidad
  fisica; el ultimo graba la pista. Protegido: NW sin fase de ejecucion. Sin disquete: NR.
- **SETUP / READ ID / FORMAT sin disquete**: ST0 = 48h (NR), como un uPD765 real, solo para la
  fisica. La de imagen conserva su 40h/05h.
- **SENSE DRIVE STATUS**: WP = la pestana real; pista 0 y "dos caras" sin depender de una imagen.
- **SEEK**: la fisica admite los cilindros 0..83.
- La recarga de Track-Info (`seek_state` 3) y la busqueda de sector (`sector_search_state`) no
  arrancan nunca para la unidad fisica (`ph_is`). `sector_ram` no se escribe con sus bytes.

**Verificado** con `sim/tb_u765_phys.sv` (xsim, el u765.sv real contra un Z80 que manda ordenes
como AMSDOS y un modelo de la unidad fisica): 24 comprobaciones, incluida la unidad de imagen
sin cambios.

**Al actualizar el u765 de MiSTer**: rehacer a mano; los cambios son locales a los estados
citados.

### `M2M/vhdl/av_pipeline/crop.vhd`: el recorte de "HDMI: Zoom-in" con las medidas del CPC (v1.2, M5105, 2026-12-12)

**Que**: las constantes del recorte. El framework las trae con las medidas del C64 (320x200 y sus
bordes) escritas a mano. Ahora son las del CPC: la zona visible que deja `blankgen` en
`rtl/crt_filter.v` mide 768x273 a 16 MHz, y el papel (640x200, con el CRTC como lo programa el
firmware del 6128: R4=38, R6=25, R7=30) empieza 60 puntos a la derecha del borde izquierdo y 40
lineas por debajo del borde de arriba. El zoom deja todo el ancho y 4 lineas de borde encima y
debajo del papel: 768x208, que es 1,75:1 y llena una salida 16:9 estirandola menos de un 2%.
Etiqueta en el codigo: `CPC4MEGA65 (v1.2, M5105)`.

**Por que**: con las medidas del C64, el recorte se quedaba con la esquina superior izquierda de
la pantalla del CPC (puntos 19 a 366 de 768, lineas 31 a 238 de 273) y Zoom-in mostraba como una
cuarta parte de la imagen, estirada. Pasaba desde la 1.0.

**Junto con esto**, en `CORE/vhdl/mega65.vhd` (nuestro) Zoom-in solo se aplica en 720p: en los
modos 576p la salida es 4:3 y los 768x208 saldrian estirados en vertical.

**Verificado** con `.research/tb_crop.vhd` (GHDL: la temporizacion del CPC contra `crop.vhd`): sin zoom
273 lineas de 768 puntos; con zoom 208 lineas (36 a 243 de la zona visible) de 768.

**Al actualizar M2M**: si `crop.vhd` sigue con constantes fijas, volver a poner estas. Si pasa a
tener generics, darselos desde el core y quitar esta excepcion.

Cambios de la 1.4, la 1.5 y la 1.6 (anadidos el 2026-12-21, tras la auditoria de la 1.6)
--------------------------------------------------------------------------------------

Las entradas de arriba llegan a la 1.2. Estas cubren lo que faltaba: dos cambios del framework
que ya estaban en el codigo con la etiqueta `M2M-UPSTREAM` y los cambios del submodulo para el
CPC+ (rama `cpc4mega65` de `dfernande132/Amstrad_MiSTer`, commits def43ed a 4025ee8 sobre
3a34c98). En el submodulo, todo lo del CPC+ esta filtrado por `plus_mode`: con el modelo 464,
664 o 6128 el comportamiento es el original, salvo el reset de R7 del AY (abajo).

### `M2M/rom/menu.asm`, `options.asm`, `sysdef.asm`, `strings.asm` y `optm_deps.asm` (nuevo): lineas de menu dependientes (osm-deps, framework fase B, 2026-09-20)

**Que**: las lineas del menu pueden depender de otra (`OPTM_DEP`/`OPTM_DEP2` en `config.vhd`,
formato de dependencias 2, numero magico 0x2DEF). Una linea dependiente solo se ve mientras el
grupo "madre" tiene elegido uno de los elementos de una mascara de 4 bits. Es solo una capa de
visibilidad: cada linea conserva su bit de `osm_control`, su byte en el fichero de configuracion
y su valor por defecto. `optm_deps.asm` trae las cuatro rutinas de C64MEGA65 (su issue #229) tal
cual; `OPTM_STRUCTSIZE` pasa de 19 a 20; `strings.asm` anade los cinco errores fatales del
validador. Etiqueta en el codigo: `M2M-UPSTREAM osm-deps`.

**Por que**: el menu de la disquetera interna (M4) y el de modelos (M8) necesitan lineas que
solo tienen sentido con cierta opcion elegida.

**Seguridad**: si `config.vhd` no devuelve 0x2DEF, el sondeo lo desactiva y el menu se comporta
como el original. La rutina `OPTM_LIVE_TEXT` (`M2M-UPSTREAM live-text`, menu.asm) se trajo pero
no se llama desde ningun sitio.

**Al actualizar M2M**: si upstream ya trae osm-deps (C64MEGA65 y M2M develop van en esa
direccion), quedarse con su version y comprobar que `config.vhd` sigue dando el mismo formato.
Si no, volver a aplicar estos ficheros. Ojo con `MENU_HEAP_SIZE`: con la estructura de 20
palabras el menu actual deja unas 155 palabras libres.

### `M2M/rom/shell.asm`: Espacio descarga un fichero CRT/ROM cargado (crtrom-unload, v1.4, M7002, 2026-12-13)

**Que**: en `HANDLE_MOUNTING`, en modo CRT/ROM, la tecla Espacio (`OPTM_KEY_SELALT`) sobre una
linea con fichero cargado lo descarga: borra la marca de `CRTROM_MAN_LDF`, escribe IDLE en el
CSR STATUS del dispositivo y redibuja el menu con "<Load>". Return, o Espacio en una linea vacia,
abren el navegador como antes. Etiqueta: `M2M-UPSTREAM crtrom-unload (CPC4MEGA65)`.

**Por que**: sin esto no habia forma de quitar una cinta, una instantanea, una ROM o un
cartucho sin apagar. Que significa IDLE lo decide cada dispositivo (`cpc_roms`, `cpc_tape`,
`cpc_sna`, `cpc_cart`): volver a la ROM de serie, parar la cinta, etc.

**Al actualizar M2M**: volver a poner este bloque al principio de la rama CRT/ROM de
`HANDLE_MOUNTING`. Es candidato a proponerlo a upstream.

### `rtl/Amstrad_motherboard.v`: puertos del ASIC del CPC+ (v1.5, M9 y M9205)

**Que**:
- Entradas `plus_mode` y `plus_unlocked`, que pasan al Gate Array; salidas `ga_pen` y `ga_disp`
  (pluma y "pixel de pantalla") para la paleta de 12 bits y los sprites de `cpc_plus.vhd`.
- Salidas que el ASIC necesita ver: `ga_int` (contador de 52 lineas), `crtc_hsync`,
  `crtc_vsync`, `crtc_row` (VC), `crtc_ra` (RC), `crtc_in_adj`.
- Entradas que el ASIC pone: `plus_splt`, `plus_ssa`, `plus_vscroll` (al CRTC, y `ra_eff` suma
  el scroll vertical a RA en la direccion de video), `plus_int`, `plus_ga_int_off` (con PRI
  distinto de 0 la interrupcion del GA no llega al Z80), y `plus_psg_we/reg/data` (DMA al AY).
- `int_n = (INT_n | plus_ga_int_off) & ~plus_int & ~irq`.
- `wait_n = (... | no_wait) & ~plus_wait`: un fallo de la cache de paginas para al Z80 incluso
  en modo rapido. Desde la 1.6 `main.vhd` conecta aqui `plus_wait or dan_wait` (Dandanator).
- MMU: `romen_n | plus_mode` (M9205). En el 6128+ las ROM las coloca el ASIC, que puede llevar
  la baja a &4000 o &8000; si la MMU viera el ROMEN del Gate Array, con la ROM baja activa
  leeria la RAM de &0000-&3FFF en otro sitio (Burnin' Rubber se colgaba al empezar).

**Al actualizar**: volver a anadir los puertos y las cuatro expresiones. Con `plus_mode = 0`,
`plus_int = 0` y `plus_ga_int_off = 0` todo queda como el original.

### `rtl/GA40010/ga40010.sv` y `rtl/GA40010/video.sv`: modo Plus, pluma y DISP (v1.5, M9)

**Que**:
- Puertos `PLUS`, `PLUS_UNLOCKED`, `PEN` (6 bits: blank y codigo de color) y `DISP`.
- En modo Plus, tintas identidad (`inkr_eff[k] = k`, borde = 16): el GA dice que pluma pinta y
  la paleta de 12 bits la pone `cpc_plus.vhd`.
- `ctrl_en` no se activa con el ASIC desbloqueado y D[5] = 1: esas escrituras (`101xxxxx`) son
  RMR2, del ASIC, y no deben cambiar el modo ni las ROM del GA.
- `video.sv`: registro `PEN` en el mismo proceso que RED/GREEN/BLUE y `DISP` = `u1008`
  retrasado dos `cen_16`, para que quede alineado con `PEN`.

**Nota**: `PEN` entra en un registro con reset asincrono `FORCE_BLANK`, que es combinacional
(`HCNTLT28 | HSYNC_I`); el patron ya existia en upstream para RGB. No ha dado problemas.

### `rtl/UM6845R.v`: pantalla partida, contadores y scroll vertical del CPC+ (v1.5, M9; v1.6, M10003)

**Que**:
- Puertos `PLUS`, `SPLT`, `SSA`, `ROW` (VC), `IN_ADJ` y `VSCROLL`.
- Pantalla partida: al acabar la linea `{VC[4:0], RC[2:0]} == SPLT` (SPLT distinto de 0, fuera
  del ajuste vertical) el puntero de fila pasa a SSA.
- En modo Plus, la direccion R12/R13 solo se recarga al empezar la pantalla (como el tipo 0;
  `CRTC1_reload` lleva `~PLUS`), y desde M10003 el puntero de fila avanza cuando la linea ya
  desplazada (`RA + VSCROLL`) llega a R9, para que la fila cambie antes de que el scroll devuelva
  RA a 0 (Sonic).

**Limitacion conocida**: `crtc_type` sigue fijo a 1 en `main.vhd`; en modo Plus esto es "tipo 1
con los parches de arriba", no un tipo 3 completo. Con R9 menor que 7 y VSCROLL distinto de 0, la
condicion del puntero de fila puede cumplirse en varias lineas de la misma fila (pendiente).

### `rtl/YM2149.sv`: R7 a 0 en el reset y escritura directa del DMA (v1.5, M9 y M9204)

**Que**:
- Reset: se quita `ymreg[7] <= '1`; todos los registros vuelven a 0, como dice el datasheet del
  AY. Con R7 = FF el puerto A quedaba como salida y leer R14 daba 00: los cartuchos del CPC+, que
  leen el teclado sin programar R7, veian todas las teclas pulsadas (intro de Pang). **Este cambio
  si afecta a los modelos clasicos**, y es una mejora: el fork de renaudguerin hizo el mismo
  arreglo por su cuenta.
- Puertos `DMA_WE`, `DMA_REG`, `DMA_DATA`: el DMA del CPC+ escribe en un registro sin tocar el
  registro elegido por la CPU. Tiene prioridad sobre `BDIR`; si escribe R13, reinicia la envolvente.

**Licencia**: `YM2149.sv` es de MikeJ con una clausula de estilo BSD que pide reproducir su aviso
de copyright tambien en la forma sintetizada. El aviso esta en `AUTHORS`.
