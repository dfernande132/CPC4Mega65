----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Global constants
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.qnice_tools.all;
use work.video_modes_pkg.all;

package globals is

----------------------------------------------------------------------------------------------------------
-- QNICE Firmware
----------------------------------------------------------------------------------------------------------

-- QNICE Firmware: Use the regular QNICE "operating system" called "Monitor" while developing and
-- debugging the firmware/ROM itself. If you are using the M2M ROM (the "Shell") as provided by the
-- framework, then always use the release version of the M2M firmware: QNICE_FIRMWARE_M2M
--
-- Hint: You need to run QNICE/tools/make-toolchain.sh to obtain "monitor.rom" and
-- you need to run CORE/m2m-rom/make_rom.sh to obtain the .rom file
constant QNICE_FIRMWARE_MONITOR   : string  := "../../../M2M/QNICE/monitor/monitor.rom";    -- debug/development
constant QNICE_FIRMWARE_M2M       : string  := "../../../CORE/m2m-rom/m2m-rom.rom";         -- release

-- Select firmware here
constant QNICE_FIRMWARE           : string  := QNICE_FIRMWARE_M2M;

----------------------------------------------------------------------------------------------------------
-- Clock Speed(s)
--
-- Important: Make sure that you use very exact numbers - down to the actual Hertz - because some cores
-- rely on these exact numbers. By default M2M supports one core clock speed. In case you need more,
-- then add all the clocks speeds here by adding more constants.
----------------------------------------------------------------------------------------------------------

-- CPC4MEGA65: clk_sys del core original es 64MHz (rtl/pll/pll_0002.v, wizard Altera PLL v17.0,
-- referencia 50MHz -> 64MHz). Ver core/.research/PORTING-PLAN.md seccion 3.
constant CORE_CLK_SPEED       : natural := 64_000_000;

-- System clock speed (crystal that is driving the FPGA) and QNICE clock speed
-- !!! Do not touch !!!
constant BOARD_CLK_SPEED      : natural := 100_000_000;
constant QNICE_CLK_SPEED      : natural := 50_000_000;   -- a change here has dependencies in qnice_globals.vhd

----------------------------------------------------------------------------------------------------------
-- Video Mode
----------------------------------------------------------------------------------------------------------

-- Rendering constants (in pixels)
--    VGA_*   size of the core's target output post scandoubler
--    If in doubt, use twice the values found in this link:
--    https://mister-devel.github.io/MkDocs_MiSTer/advanced/nativeres/#arcade-core-default-native-resolutions
-- CPC4MEGA65: VGA_DX/VGA_DY son el LIENZO DEL OSM (rejilla de caracteres CHARS_DX x CHARS_DY
-- que el firmware usa para menu/navegador/ayuda), NO el area activa de video que mide el
-- framework. Un mismo global alimenta los DOS pipelines (analogico y digital), asi que no se
-- puede "apuntar" al tamaño analogico sin romper el digital.
--
-- *** VGA_DX ESTA CLAVADO A 720 - NO SUBIRLO ***
-- digital_pipeline.vhd:250 hace  hdmi_shift <= hdmi_video_mode.H_PIXELS - VGA_DX  y lo mete
-- en video_overlay.vhd:28,  vga_cfg_shift_i : in natural.  Con VGA_DX=768 y el modo HDMI
-- 576p (H_PIXELS=720) eso da -48 en un natural: violacion de rango, OSM de HDMI roto. AExp
-- documenta exactamente esta trampa en su propio globals.vhd, y C64MEGA65 llega a 720 por el
-- mismo sitio ("we need to go for 720x540 so that in the 5:4 and 4:3 modes everything looks
-- correctly") aunque su lienzo analogico real sea 768x540.
--
-- Para referencia, el raster REAL de este core (derivado de rtl/crt_filter.v, bloque
-- "blankgen", que es quien genera HBLANK/VBLANK porque usamos sync_filter='1'; sus contadores
-- corren a CE_4 = phi_en_n = 4MHz):
--   - Ancho activo = END_HBORDER(241) - BEGIN_HBORDER(49) = 192 ticks de 4MHz = 48us
--                    -> a 16MHz de video_ce_o = 768 pixeles
--   - Alto activo  = END_VBORDER(37*8+6=302) - BEGIN_VBORDER(4*8-2=30) = 272 lineas
--   => nativo 768x272 (los 640x200 del modo 2 mas ~4 caracteres de borde por lado),
--      lienzo analogico post-scandoubler 768x544.
-- El desajuste entre ese 768 real y el 720 de aqui es el mismo que tiene AExp (su analogico
-- real es ~754x574 y tambien deja VGA_DX en 720): la colocacion del OSM analogico se resuelve
-- en el camino analogico, no tocando esta constante.
--
-- VGA_DY si se ajusta al alto real del lienzo analogico (272*2=544), igual que hace C64MEGA65
-- con su 540 en vez del 576 de la plantilla: no hay ningun "shift" vertical equivalente en el
-- pipeline digital, asi que aqui no aplica la restriccion de arriba. 544/16 = 34 filas exactas.
constant VGA_DX               : natural := 720;
constant VGA_DY               : natural := 544;

--    FONT_*  size of one OSM character
constant FONT_FILE            : string  := "../font/Anikki-16x16-m2m.rom";
constant FONT_DX              : natural := 16;
constant FONT_DY              : natural := 16;

-- Constants for the OSM screen memory
constant CHARS_DX             : natural := VGA_DX / FONT_DX;
constant CHARS_DY             : natural := VGA_DY / FONT_DY;
constant CHAR_MEM_SIZE        : natural := CHARS_DX * CHARS_DY;
constant VRAM_ADDR_WIDTH      : natural := f_log2(CHAR_MEM_SIZE);

----------------------------------------------------------------------------------------------------------
-- HyperRAM memory map (in units of 4kW)
----------------------------------------------------------------------------------------------------------

constant C_HMAP_M2M           : std_logic_vector(15 downto 0) := x"0000";     -- Reserved for the M2M framework
constant C_HMAP_DEMO          : std_logic_vector(15 downto 0) := x"0200";     -- Start address reserved for core
-- CPC4MEGA65 (v1.4, M7): la cinta (.CDT) ocupa la zona del core entera: de 4 MB a 8 MB. Lo de
-- abajo es del framework (el escalador de HDMI). cpc_tape.vhd la direcciona por palabras de 16
-- bits: 0x0200 ventanas de 4 kW = palabra 0x200000.
constant C_HMAP_TAPE          : std_logic_vector(15 downto 0) := x"0200";
-- CPC4MEGA65 (v1.5, M9): desde M9 la cinta se queda en 3 MB (4 a 7 MB) y el ultimo MEGA (7 a 8 MB)
-- es del cartucho .CPR (cpc_cart.vhd): 0x0380 ventanas de 4 kW = palabra 0x380000.
constant C_HMAP_CART          : std_logic_vector(15 downto 0) := x"0380";
-- M9203: los ultimos 256 KB de ese MEGA son del cartucho de sistema del 6128 Plus (el de juego se
-- queda con 768 KB): 0x03E0 ventanas de 4 kW = palabra 0x3E0000 = 7,75 MB.
constant C_HMAP_SYSCART       : std_logic_vector(15 downto 0) := x"03E0";

----------------------------------------------------------------------------------------------------------
-- CPC4MEGA65: device IDs de QNICE especificos del core
--
-- Ver core/.research/PORTING-PLAN.md secciones 4.2 (ROMs) y 9.6 (disquetera). Las direcciones
-- de dispositivo empiezan en 0x0100 porque 0x0000-0x00FF estan reservadas al framework.
-- Este bloque va ANTES de la seccion de vdrives a proposito: C_VD_DEVICE y C_VD_BUFFER se
-- construyen con estos nombres, y ademas mega65.vhd los usa como etiquetas de un "case", lo
-- que en VHDL exige constantes con nombre (un elemento indexado de C_VD_BUFFER no vale).
----------------------------------------------------------------------------------------------------------

constant C_DEV_CPC_ROM_OS        : std_logic_vector(15 downto 0) := x"0100";  -- ROM baja (firmware/OS), 16KB
constant C_DEV_CPC_VDRIVES       : std_logic_vector(15 downto 0) := x"0102";  -- vdrives.vhd (gestion de unidades)
constant C_DEV_CPC_MOUNT_A       : std_logic_vector(15 downto 0) := x"0103";  -- buffer de imagen de la unidad A:
constant C_DEV_CPC_MOUNT_B       : std_logic_vector(15 downto 0) := x"0104";  -- buffer de imagen de la unidad B:
   constant C_DEV_CPC_STATUS     : std_logic_vector(15 downto 0) := x"0106";  -- M4045: estado del core para el firmware
-- CPC4MEGA65 (v1.4): instantaneas y cinta (Milestone 7), ver cpc_sna.vhd y cpc_tape.vhd
constant C_DEV_CPC_SNA           : std_logic_vector(15 downto 0) := x"0107";  -- .SNA, directo a la RAM del CPC
constant C_DEV_CPC_TAPE          : std_logic_vector(15 downto 0) := x"0108";  -- .CDT, a la HyperRAM
-- CPC4MEGA65 (v1.5, M9): cartucho .CPR del CPC+. Lo atiende cpc_cart.vhd (en mega65.vhd): el fichero
-- entero va a la HyperRAM (C_HMAP_CART) y la BRAM de 256 KB de los bancos de ROM alta hace de cache de
-- 16 paginas (cpc_plus.vhd). Hasta 512 KB (decision de Dani).
constant C_DEV_CPC_CART          : std_logic_vector(15 downto 0) := x"0109";
-- M9203: cartucho de sistema del 6128 Plus, cargado al arrancar si existe (modelo "CPC 6128 Plus")
constant C_DEV_CPC_SYSCART       : std_logic_vector(15 downto 0) := x"010A";
-- CPC4MEGA65 (v1.6): ROM del Dandanator (512 KB en bruto). Tambien la atiende cpc_cart.vhd, en la
-- zona de la HyperRAM del cartucho (no pueden estar los dos), y la cache es cpc_dan.vhd.
constant C_DEV_CPC_DAN           : std_logic_vector(15 downto 0) := x"010B";
-- CPC4MEGA65 (v1.4, M6): los 16 bancos de ROM alta, uno por dispositivo, 0x0110 + banco. Los
-- dispositivos 0x0101 (BASIC) y 0x0105 (AMSDOS) de la v1.2 son ahora los bancos 0 y 7. mega65.vhd
-- reconoce el rango entero por los 12 bits altos (C_DEV_CPC_ROM_BANK_HI).
constant C_DEV_CPC_ROM_BANK_HI   : std_logic_vector(11 downto 0) := x"011";
constant C_DEV_CPC_ROM_B0        : std_logic_vector(15 downto 0) := x"0110";  -- BASIC
constant C_DEV_CPC_ROM_B1        : std_logic_vector(15 downto 0) := x"0111";
constant C_DEV_CPC_ROM_B2        : std_logic_vector(15 downto 0) := x"0112";
constant C_DEV_CPC_ROM_B3        : std_logic_vector(15 downto 0) := x"0113";
constant C_DEV_CPC_ROM_B4        : std_logic_vector(15 downto 0) := x"0114";
constant C_DEV_CPC_ROM_B5        : std_logic_vector(15 downto 0) := x"0115";
constant C_DEV_CPC_ROM_B6        : std_logic_vector(15 downto 0) := x"0116";
constant C_DEV_CPC_ROM_B7        : std_logic_vector(15 downto 0) := x"0117";  -- AMSDOS
constant C_DEV_CPC_ROM_B8        : std_logic_vector(15 downto 0) := x"0118";
constant C_DEV_CPC_ROM_B9        : std_logic_vector(15 downto 0) := x"0119";
constant C_DEV_CPC_ROM_B10       : std_logic_vector(15 downto 0) := x"011A";
constant C_DEV_CPC_ROM_B11       : std_logic_vector(15 downto 0) := x"011B";
constant C_DEV_CPC_ROM_B12       : std_logic_vector(15 downto 0) := x"011C";
constant C_DEV_CPC_ROM_B13       : std_logic_vector(15 downto 0) := x"011D";
constant C_DEV_CPC_ROM_B14       : std_logic_vector(15 downto 0) := x"011E";
constant C_DEV_CPC_ROM_B15       : std_logic_vector(15 downto 0) := x"011F";
-- CPC4MEGA65 (v1.5, M8): las ROMs de serie de los otros modelos (ver cpc_roms.vhd). Solo las
-- escribe la carga automatica del arranque (no tienen linea en el menu ni CSR); mega65.vhd las
-- reconoce por los 12 bits altos y el nibble bajo es la ranura 17 + n de cpc_roms.vhd.
constant C_DEV_CPC_ROM_MODEL_HI  : std_logic_vector(11 downto 0) := x"012";
constant C_DEV_CPC_ROM_OS464     : std_logic_vector(15 downto 0) := x"0120";  -- OS 1.0
constant C_DEV_CPC_ROM_BAS464    : std_logic_vector(15 downto 0) := x"0121";  -- BASIC 1.0
constant C_DEV_CPC_ROM_OS664     : std_logic_vector(15 downto 0) := x"0122";  -- OS 1.1 del 664
constant C_DEV_CPC_ROM_BAS664    : std_logic_vector(15 downto 0) := x"0123";  -- BASIC 1.1 del 664

----------------------------------------------------------------------------------------------------------
-- Virtual Drive Management System
----------------------------------------------------------------------------------------------------------

-- CPC4MEGA65 M2: dos unidades de disquete, las mismas dos que modela rtl/u765/u765.sv
-- (sus puertos ready/motor/sd_rd/sd_wr son de 2 bits: unidad 0 = A:, unidad 1 = B:).
-- main.vhd lleva un assert que falla si esto deja de ser 2.
type vd_buf_array is array(natural range <>) of std_logic_vector;
   -- CPC4MEGA65 M4058 (EXPERIMENTO): base de tiempo rotacional del u765, en cuentas por ms.
   --
   -- El u765 NO es un controlador por imagen: es un FDC ROTACIONAL cuyo backend es una imagen.
   -- Temporiza un byte cada 32 us y modela una vuelta de 205 ms, y espera a que el sector pase
   -- por debajo de la cabeza antes de servirlo. Eso significa que AMSDOS lleva desde M2
   -- tragando latencias de hasta una vuelta entera, en hardware y con juegos reales.
   --
   -- OJO CON LA ARITMETICA, que ya me equivoque una vez: ce_u765 son 8 MHz, pero el u765
   -- MULTIPLEXA las dos unidades (u765.sv:464-473) y cada una recibe un incremento uno de cada
   -- dos pulsos. La base efectiva es 4 MHz, luego 4000 cuentas = 1 ms de verdad.
   --
   -- 4000 = disco real, 300 RPM, vuelta de 205 ms. Es el valor por defecto del u765 y el que
   --        usa el core de MiSTer.
   -- 8000 = TEST DE ESTRES: 150 RPM, vuelta de 410 ms, byte cada 64 us, y el seek tambien al
   --        doble de lento porque i_steptimer usa la misma constante. Es el DOBLE de la
   --        latencia que el Milestone 5 llegaria a necesitar leyendo un disquete de verdad.
   --        Si el CPC carga igual, la incognita de M5 queda cerrada sin escribir RTL.
   -- MEDIDO EN HARDWARE (M4058, 21/09/2026): con 8000 el CPC CARGA IGUAL DE BIEN, solo mas
   -- lento. Bruce Lee tarda 53 s en vez de 31. O sea que AMSDOS aguanta una latencia rotacional
   -- de 410 ms, el DOBLE de lo que el Milestone 5 llegaria a necesitar leyendo un disquete real.
   -- La razon 53/31 = 1,71 y no 2,0 separa ademas las dos mitades de la carga: 22 s dependen del
   -- disco y 9 s de la maquina. La parte de disco escalo exactamente x2, que es lo que confirma
   -- que esta constante hace lo que creemos.
   constant C_U765_CYCLES        : natural := 4000;   -- velocidad real. NO tocar sin motivo.

constant C_VDNUM              : natural := 2;
constant C_VD_DEVICE          : std_logic_vector(15 downto 0) := C_DEV_CPC_VDRIVES;
constant C_VD_BUFFER          : vd_buf_array := (  C_DEV_CPC_MOUNT_A,
                                                   C_DEV_CPC_MOUNT_B,
                                                   x"EEEE");   -- terminar siempre con x"EEEE"

----------------------------------------------------------------------------------------------------------
-- System for handling simulated cartridges and ROM loaders
----------------------------------------------------------------------------------------------------------

type crtrom_buf_array is array(natural range<>) of std_logic_vector;
constant ENDSTR : character := character'val(0);

-- Cartridges and ROMs can be stored into QNICE devices, HyperRAM and SDRAM
constant C_CRTROMTYPE_DEVICE     : std_logic_vector(15 downto 0) := x"0000";
constant C_CRTROMTYPE_HYPERRAM   : std_logic_vector(15 downto 0) := x"0001";
constant C_CRTROMTYPE_SDRAM      : std_logic_vector(15 downto 0) := x"0002";           -- @TODO/RESERVED for future R4 boards

-- Types of automatically loaded ROMs:
-- If a mandatory file is missing, then the core outputs the missing file and goes fatal
constant C_CRTROMTYPE_MANDATORY  : std_logic_vector(15 downto 0) := x"0003";
constant C_CRTROMTYPE_OPTIONAL   : std_logic_vector(15 downto 0) := x"0004";


-- CPC4MEGA65 (v1.4): cargas manuales desde el menu (OPTM_G_LOAD_ROM en config.vhd). El ORDEN
-- importa: la primera linea del menu con OPTM_G_LOAD_ROM es la carga 0, la segunda la 1, etc.
-- Cinta y instantanea van en el menu principal; la ROM baja y los 16 bancos, en el submenu ROMs.
-- Todas son dispositivos propios (C_CRTROMTYPE_DEVICE): el tipo HYPERRAM del framework no sirve,
-- porque el Shell escribe el CSR en la ventana 0xFFFF del dispositivo y para la HyperRAM eso
-- seria una direccion de memoria mas, sin nadie que conteste. Por eso cpc_tape.vhd hace de
-- dispositivo y es el quien escribe en la HyperRAM (igual que el C64MEGA65 con los .CRT).
constant C_CRTROMS_MAN_NUM       : natural := 21;
constant C_CRTROMS_MAN           : crtrom_buf_array := (
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_TAPE,      --  0 Tape
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_SNA,       --  1 Snapshot
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_CART,      --  2 Cartridge (v1.5, M9)
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_DAN,       --  3 Dandanator (v1.6)
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_OS,    --  4 OS (ROM baja)
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B0,    --  5 ROM 0 (BASIC)
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B1,    --  6
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B2,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B3,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B4,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B5,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B6,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B7,    -- 12 ROM 7 (AMSDOS)
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B8,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B9,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B10,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B11,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B12,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B13,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B14,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B15,   -- 20 ROM 15
   x"EEEE");

-- CPC4MEGA65 M2: los device IDs (C_DEV_CPC_*) se declaran mas arriba, antes de la seccion de
-- vdrives, porque C_VD_DEVICE/C_VD_BUFFER los necesitan.

-- ROMs cargadas automaticamente por el Shell antes de arrancar el core.
-- OS, BASIC y AMSDOS son C_CRTROMTYPE_MANDATORY: sin firmware el CPC no arranca, igual que
-- kick.rom en el port de Amiga.
--
-- CPC4MEGA65 M2: se anade AMSDOS. No es opcional: los comandos de disco del CPC (|A, |B, |CPM,
-- CAT, RUN"...", LOAD/SAVE a disco) NO viven ni en el OS ni en el BASIC - son RSX que aporta la
-- ROM de AMSDOS, que en el CPC6128 real va integrada como ROM ALTA banco 7 (Amstrad.sv:341-344:
-- "2,6 -> 9'h107"). Con MANDATORY el Shell dice claramente que fichero falta.
--
-- CPC4MEGA65 (v1.4, M6): las ranuras libres se recuerdan entre encendidos con ficheros de nombre
-- fijo, OPCIONALES: /cpc4mega65/romNN.rom (NN = 01..06, 08..15) va al banco NN si existe, y si
-- no existe no pasa nada (el Shell lo anota en el log y sigue). El firmware de M2M no recuerda
-- los ficheros cargados desde el menu, y guardarlo en el fichero de ajustes es justo el
-- problema de los bits de accion que el ROADMAP quiere evitar. Una ranura solo se declara al
-- CPC (rom_map) si de verdad se le ha escrito algo: ver cpc_roms.vhd.
constant CPC_ROM_OS                    : string := "/cpc4mega65/os6128.rom" & ENDSTR;
constant CPC_ROM_B0                    : string := "/cpc4mega65/basic6128.rom" & ENDSTR;
constant CPC_ROM_B7                    : string := "/cpc4mega65/amsdos.rom" & ENDSTR;
constant CPC_ROM_B1                    : string := "/cpc4mega65/rom01.rom" & ENDSTR;
constant CPC_ROM_B2                    : string := "/cpc4mega65/rom02.rom" & ENDSTR;
constant CPC_ROM_B3                    : string := "/cpc4mega65/rom03.rom" & ENDSTR;
constant CPC_ROM_B4                    : string := "/cpc4mega65/rom04.rom" & ENDSTR;
constant CPC_ROM_B5                    : string := "/cpc4mega65/rom05.rom" & ENDSTR;
constant CPC_ROM_B6                    : string := "/cpc4mega65/rom06.rom" & ENDSTR;
constant CPC_ROM_B8                    : string := "/cpc4mega65/rom08.rom" & ENDSTR;
constant CPC_ROM_B9                    : string := "/cpc4mega65/rom09.rom" & ENDSTR;
constant CPC_ROM_B10                   : string := "/cpc4mega65/rom10.rom" & ENDSTR;
constant CPC_ROM_B11                   : string := "/cpc4mega65/rom11.rom" & ENDSTR;
constant CPC_ROM_B12                   : string := "/cpc4mega65/rom12.rom" & ENDSTR;
constant CPC_ROM_B13                   : string := "/cpc4mega65/rom13.rom" & ENDSTR;
constant CPC_ROM_B14                   : string := "/cpc4mega65/rom14.rom" & ENDSTR;
constant CPC_ROM_B15                   : string := "/cpc4mega65/rom15.rom" & ENDSTR;
-- CPC4MEGA65 (v1.5, M8): ROMs de los modelos 464 y 664, OPCIONALES. Si faltan, ese modelo
-- arranca con la ROM del 6128 en su lugar (cpc_roms.vhd), igual que hacia la v1.4.
constant CPC_ROM_OS464                 : string := "/cpc4mega65/os464.rom" & ENDSTR;
constant CPC_ROM_BAS464                : string := "/cpc4mega65/basic464.rom" & ENDSTR;
constant CPC_ROM_OS664                 : string := "/cpc4mega65/os664.rom" & ENDSTR;
constant CPC_ROM_BAS664                : string := "/cpc4mega65/basic664.rom" & ENDSTR;
-- M9203: cartucho de sistema del 6128 Plus (modelo "CPC 6128 Plus"), OPCIONAL
constant CPC_CART_SYS                  : string := "/cpc4mega65/system_plus.cpr" & ENDSTR;

constant CPC_ROM_OS_START              : std_logic_vector(15 downto 0) := x"0000";
constant CPC_ROM_B0_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length, 16));
constant CPC_ROM_B7_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length, 16));
constant CPC_ROM_B1_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length, 16));
constant CPC_ROM_B2_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length, 16));
constant CPC_ROM_B3_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length, 16));
constant CPC_ROM_B4_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length, 16));
constant CPC_ROM_B5_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length, 16));
constant CPC_ROM_B6_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length, 16));
constant CPC_ROM_B8_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length, 16));
constant CPC_ROM_B9_START              : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length, 16));
constant CPC_ROM_B10_START             : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length, 16));
constant CPC_ROM_B11_START             : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length + CPC_ROM_B10'length, 16));
constant CPC_ROM_B12_START             : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length + CPC_ROM_B10'length + CPC_ROM_B11'length, 16));
constant CPC_ROM_B13_START             : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length + CPC_ROM_B10'length + CPC_ROM_B11'length + CPC_ROM_B12'length, 16));
constant CPC_ROM_B14_START             : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length + CPC_ROM_B10'length + CPC_ROM_B11'length + CPC_ROM_B12'length + CPC_ROM_B13'length, 16));
constant CPC_ROM_B15_START             : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length + CPC_ROM_B10'length + CPC_ROM_B11'length + CPC_ROM_B12'length + CPC_ROM_B13'length + CPC_ROM_B14'length, 16));

constant CPC_ROM_LEN_B15                : natural := CPC_ROM_OS'length + CPC_ROM_B0'length + CPC_ROM_B7'length + CPC_ROM_B1'length + CPC_ROM_B2'length + CPC_ROM_B3'length + CPC_ROM_B4'length + CPC_ROM_B5'length + CPC_ROM_B6'length + CPC_ROM_B8'length + CPC_ROM_B9'length + CPC_ROM_B10'length + CPC_ROM_B11'length + CPC_ROM_B12'length + CPC_ROM_B13'length + CPC_ROM_B14'length + CPC_ROM_B15'length;
constant CPC_ROM_OS464_START           : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_LEN_B15, 16));
constant CPC_ROM_BAS464_START          : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_LEN_B15 + CPC_ROM_OS464'length, 16));
constant CPC_ROM_OS664_START           : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_LEN_B15 + CPC_ROM_OS464'length + CPC_ROM_BAS464'length, 16));
constant CPC_ROM_BAS664_START          : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_LEN_B15 + CPC_ROM_OS464'length + CPC_ROM_BAS464'length + CPC_ROM_OS664'length, 16));
constant CPC_CART_SYS_START            : std_logic_vector(15 downto 0) :=
   std_logic_vector(to_unsigned(CPC_ROM_LEN_B15 + CPC_ROM_OS464'length + CPC_ROM_BAS464'length + CPC_ROM_OS664'length + CPC_ROM_BAS664'length, 16));

constant C_CRTROMS_AUTO_NUM      : natural := 22;
constant C_CRTROMS_AUTO_NAMES    : string  :=
   CPC_ROM_OS &
   CPC_ROM_B0 &
   CPC_ROM_B7 &
   CPC_ROM_B1 &
   CPC_ROM_B2 &
   CPC_ROM_B3 &
   CPC_ROM_B4 &
   CPC_ROM_B5 &
   CPC_ROM_B6 &
   CPC_ROM_B8 &
   CPC_ROM_B9 &
   CPC_ROM_B10 &
   CPC_ROM_B11 &
   CPC_ROM_B12 &
   CPC_ROM_B13 &
   CPC_ROM_B14 &
   CPC_ROM_B15 &
   CPC_ROM_OS464 &
   CPC_ROM_BAS464 &
   CPC_ROM_OS664 &
   CPC_ROM_BAS664 &
   CPC_CART_SYS;
constant C_CRTROMS_AUTO          : crtrom_buf_array := (
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_OS,   C_CRTROMTYPE_MANDATORY, CPC_ROM_OS_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B0,   C_CRTROMTYPE_MANDATORY, CPC_ROM_B0_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B7,   C_CRTROMTYPE_MANDATORY, CPC_ROM_B7_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B1,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B1_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B2,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B2_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B3,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B3_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B4,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B4_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B5,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B5_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B6,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B6_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B8,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B8_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B9,   C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B9_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B10,  C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B10_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B11,  C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B11_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B12,  C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B12_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B13,  C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B13_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B14,  C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B14_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_B15,  C_CRTROMTYPE_OPTIONAL,  CPC_ROM_B15_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_OS464,  C_CRTROMTYPE_OPTIONAL, CPC_ROM_OS464_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_BAS464, C_CRTROMTYPE_OPTIONAL, CPC_ROM_BAS464_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_OS664,  C_CRTROMTYPE_OPTIONAL, CPC_ROM_OS664_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_ROM_BAS664, C_CRTROMTYPE_OPTIONAL, CPC_ROM_BAS664_START,
   C_CRTROMTYPE_DEVICE, C_DEV_CPC_SYSCART,    C_CRTROMTYPE_OPTIONAL, CPC_CART_SYS_START,
   x"EEEE");

----------------------------------------------------------------------------------------------------------
-- Audio filters
--
-- If you use audio filters, then you need to copy the correct values from the MiSTer core
-- that you are porting: sys/sys_top.v
----------------------------------------------------------------------------------------------------------

-- CPC4MEGA65: OJO, ESTOS VALORES SON LOS DEL C64 Y NO SE PUEDEN "ajustar" copiando.
--
-- La plantilla dice aqui arriba que hay que traerse los valores correctos del core de
-- MiSTer que se esta portando (sys/sys_top.v). En este caso NO HAY NADA QUE TRAER:
-- Amstrad_MiSTer no define ningun filtro de audio - cero coincidencias de flt_rate,
-- audio_flt o cx0 en todo el submodulo. La instruccion de la plantilla no se puede
-- seguir porque el core de origen no participa de este mecanismo.
--
-- Y esto SI es alcanzable por el usuario: av_pipeline.vhd:322-330 recibe estas
-- constantes y el menu tiene "Audio improvements". Marcarla aplica al AY-3-8912 del CPC
-- un paso bajo parametrizado para la etapa analogica del C64. No rompe nada -es un paso
-- bajo, no distorsiona- pero tampoco modela lo que dice modelar.
--
-- Hacerlo bien es diseño de filtro, no transcripcion: hace falta la respuesta real de la
-- etapa de salida del 6128 y derivar la IIR. Esta en el backlog y documentado como
-- limitacion conocida en el README. Mientras tanto se deja tal cual, a la vista.
constant audio_flt_rate : std_logic_vector(31 downto 0) := std_logic_vector(to_signed(7056000, 32));
constant audio_cx       : std_logic_vector(39 downto 0) := std_logic_vector(to_signed(4258969, 40));
constant audio_cx0      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(3, 8));
constant audio_cx1      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(2, 8));
constant audio_cx2      : std_logic_vector( 7 downto 0) := std_logic_vector(to_signed(1, 8));
constant audio_cy0      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-6216759, 24));
constant audio_cy1      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed( 6143386, 24));
constant audio_cy2      : std_logic_vector(23 downto 0) := std_logic_vector(to_signed(-2023767, 24));
constant audio_att      : std_logic_vector( 4 downto 0) := "00000";
constant audio_mix      : std_logic_vector( 1 downto 0) := "00"; -- 0 - no mix, 1 - 25%, 2 - 50%, 3 - 100% (mono)

end package globals;

