----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Configuration data for the Shell
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2023 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity config is
port (
   clk_i       : in std_logic;

   -- bits 27 .. 12:    select configuration data block; called "Selector" hereafter
   -- bits 11 downto 0: address the up to 4k the configuration data
   address_i   : in std_logic_vector(27 downto 0);

   -- config data
   data_o      : out std_logic_vector(15 downto 0)
);
end entity config;

architecture beh of config is

--------------------------------------------------------------------------------------------------------------------
-- String and character constants (specific for the Anikki-16x16 font)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant CHR_LINE_1  : character := character'val(196);
constant CHR_LINE_5  : string := CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1 & CHR_LINE_1;
constant CHR_LINE_10 : string := CHR_LINE_5 & CHR_LINE_5;
constant CHR_LINE_50 : string := CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10 & CHR_LINE_10;

--------------------------------------------------------------------------------------------------------------------
-- Welcome and Help Screens (Selectors 0x1000 .. 0x1FFF)
--------------------------------------------------------------------------------------------------------------------

-- define the amount of WHS array elements: between 1 and 16
constant WHS_RECORDS   : natural := 1;   -- M4059: solo la pantalla de bienvenida

-- define the maximum amount of pages per WHS array element: between 1 and 256
-- (this is necessary because Vivado does not support unconstrained arrays in a record)
constant WHS_MAX_PAGES : natural := 3;

 -- !!! DO NOT TOUCH !!!
constant SEL_WHS           : std_logic_vector(15 downto 0) := x"1000";
type WHS_INDEX_TYPE is array (0 to WHS_MAX_PAGES - 1) of natural;
type WHS_RECORD_TYPE is record
   page_count  : natural;
   page_start  : WHS_INDEX_TYPE;
   page_length : WHS_INDEX_TYPE;
end record;
type WHS_RECORD_ARRAY_TYPE is array (0 to WHS_RECORDS - 1) of WHS_RECORD_TYPE;

-- START YOUR CONFIGURATION BELOW THIS LINE

-- Define all your screens as string constants. They will be synthesized as ROMs.
-- You can name these string constants as you want to, as long as you make them part of the WHS array (see below).
--
-- WHS array position 0 is defined as the "Welcome Screen" as controled by WELCOME_ACTIVE and WELCOME_AT_RESET.
-- If you are not using a Welcome Screen but only Help menu items, then you need to leave WHS array pos. 0 empty.
--
-- WHS array position 1 and onwards is for all the Option Menu items tagged as "Help": The first one in the
-- Options menu is WHS array pos. 1, the second one in the menu is WHS array pos. 2 and so on.
--
-- Maximum 16 WHS array positions: The selector's bits 11 downto 8 select the WHS array position; 0=Welcome Screen
-- That means a maximum of 15 menu items in the Options menu can be tagged as "Help"
-- The selector's bits 7 downto 0 are selecting the page within the WHS array, so maximum 256 pages per Welcome Screen or Help menu item
--
-- Within a selector's address range, address 0 is the beginning of the string itself, while address 0xFFF of the 4k
-- window contains the amount of pages, so each zero-terminated string can be up to 4095 bytes = 4094 characters long.

-- CPC4MEGA65: texto al estilo del de QL4M65 (learning_cores/QL4M65/CORE/vhdl/config.vhd) -
-- mismo formato pedido por el usuario. "Status" lleva el numero de build de la ultima
-- compilacion real (ej. "M1B003") en vez de un numero de version publicada (todavia no hay
-- release, ver DECISIONES.md) - actualizar esta linea en cada build nueva, a peticion del
-- usuario (2026-09-05), sin que eso cuente como una compilacion aparte: se actualiza junto
-- con cualquier otro cambio que ya vaya a compilarse.
constant SCR_WELCOME : string :=

   "Amstrad CPC for MEGA65 (CPC4MEGA65)\n" &
   "Developed by dfsantos (2026)\n\n\n" &
   -- Convencion de numeracion: M<milestone><3 digitos>, la misma que QL4M65 (p.ej. "M1004").
   -- Las builds de M1 salieron como M1B00x porque se les pego la letra de las subfases
   -- M1A/M1B del plan; a partir de aqui se sigue la convencion buena.
   -- M4060: para una RELEASE el numero de build no dice nada al usuario -cuenta compilaciones,
   -- incluidas las que salieron mal- asi que la pantalla pasa a "v1.0 (M4061)". El build queda
   -- entre parentesis porque sigue siendo lo que identifica el codigo exacto en DECISIONES.md y
   -- en el CHANGELOG si alguien reporta algo.
   --
   -- Los .cor publicados son M4059 MAS este cambio de cadena: una linea de texto en la ROM, sin
   -- efecto funcional. Se anota aqui para que la equivalencia quede escrita y no supuesta.
   -- v1.4: primera build de M6 (ROMs) + M7 (cinta y snapshots). Numero de build M7001: la
   -- release toma el del ultimo milestone que entra. M7002: Espacio descarga cinta, SNA y ROMs.
   -- v1.5: M8001 = modelos 464 / 664 / 6128 (Milestone 8). M9101 = CPC 6128+ fase 1 (cartucho).
   -- M9102 = cartuchos de hasta 512 KB (HyperRAM + cache de paginas).
   -- M9201 = sprites, interrupciones, scroll, pantalla partida y DMA del CPC+; boton 2 del joystick.
   -- M9203 = modelo "CPC 6128 Plus" con el cartucho de sistema cargado al arrancar.
   -- M9204 = el AY arranca con R7 = 0 (los cartuchos veian todas las teclas pulsadas).
   -- M9202 = DCSR bit 7 = el ultimo reconocimiento fue raster; PRI al empezar el HSYNC.
   -- v1.6: M10001 = ROMs del Dandanator (CPC Dandanator Mini, 512 KB).
   -- M10002 = el relleno de la cache del Dandanator ya no se cancela (cpc_cart.vhd).
   -- M10003 = Sonic: PAUSE de N lineas, opcodes DMA combinables, scroll vertical que avanza la fila.
   -- M10004 = release v1.6: menu "V1.6", build R6 reproducible desde el repo.
   -- v1.7: M17001 = arreglos de la auditoria de la 1.6 (A1, A2, A3, A4) y reestructuracion (R2, R4, R5, R9).
   -- M17002 = REPEAT del DMA del CPC+: N vueltas (probado en un CPC+ real).
   -- M17003 = teclado: = + * libra sin Shift, Shift+: ; = [ ], MEGA+: ; = { }, flecha izq = \ (Shift: `),
   --          Shift + flecha arriba = |, MEGA + RETURN = Enter pequeno. Ninguna tecla del CPC sin tecla.
   "Status: v1.7 (M17003)\n\n" &

   "Based on MiSTer-devel/Amstrad_MiSTer\n" &
   "Powered by MiSTer2MEGA65,\n" &
   "done by sy2002 and MJoergen\n\n" &

   "CPC Core includes:\n" &
   " - PAL video\n" &
   " - CPC 6128, 664 and 464 models\n" &
   " - CPC 6128+ cartridges (.CPR)\n" &
   " - Dandanator ROMs (512 KB)\n" &
   " - Keyboard\n" &
   " - Disk drives A: and B: (.DSK)\n" &
   " - MEGA65 internal floppy as a\n" &
   "   real CPC drive\n" &
   " - Tapes (.CDT) and snapshots (.SNA)\n" &
   " - Loadable OS and ROMs 0-15\n" &
   " - Joystick\n\n" &

   "    Press Space to continue.\n\n\n";

-- M4059: AQUI HABIA TRES PANTALLAS DE AYUDA CON EL LOREM IPSUM DE LA PLANTILLA M2M.
--
-- Decian 'Demo Core for MEGA65 Version 1' y 'MiSTer port 2022 by YOU'. No eran alcanzables
-- -ninguna linea del menu lleva OPTM_G_HELP- asi que ningun usuario las vio nunca, pero
-- ocupaban ROM y eran una trampa para el dia que se anadiera un item de ayuda: habria
-- aparecido texto de relleno en la cara del usuario sin que nadie hubiera tocado nada.
--
-- Para volver a tener ayuda: escribir las pantallas aqui, subir WHS_RECORDS, anadir su entrada
-- al array WHS de abajo, y marcar la linea de menu correspondiente con OPTM_G_HELP.

constant WHS_DATA : string := SCR_WELCOME;

-- The WHS array needs the start address of each page. As a best practice: Just define some constants, that you can name for example
-- just like you named the string constants and then add _START. Use the 'length attribute of VHDL to add up all previous strings
-- so that the Synthesis tool can calculate the start addresses: Your first string starts at zero, your next one at the address which
-- is equal to the length of the first one, your next one at the address which is equal to the sum of the previous ones, and so on.
constant SCR_WELCOME_START : natural := 0;

-- Fill the WHS array with page start addresses and the length of each page.
-- Make sure that array element 0 is always your Welcome page. If you don't use a welcome page, fill everything with zeros.
-- M4059: el indice va NOMBRADO ("0 =>") y no es estilo. Con WHS_RECORDS = 1 este array tiene un
-- solo elemento, y en VHDL un agregado de UN elemento con asociacion posicional es ambiguo: el
-- analizador no sabe si los parentesis exteriores son el agregado o un simple agrupamiento.
-- Nombrando el indice desaparece la ambiguedad.
constant WHS : WHS_RECORD_ARRAY_TYPE := (
   --- Welcome Screen
   0 => (page_count    => 1,
         page_start    => (SCR_WELCOME_START,  0, 0),
         page_length   => (SCR_WELCOME'length, 0, 0))
);

--------------------------------------------------------------------------------------------------------------------
-- Set start folder for file browser and specify config file for menu persistence (Selectors 0x0100 and 0x0101)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant SEL_DIR_START     : std_logic_vector(15 downto 0) := x"0100";
constant SEL_CFG_FILE      : std_logic_vector(15 downto 0) := x"0101";

-- START YOUR CONFIGURATION BELOW THIS LINE

-- CPC4MEGA65: mismo directorio que usan las ROMs auto-cargadas en globals.vhd
-- (C_CRTROMS_AUTO_NAMES, "/cpc4mega65/...").
constant DIR_START         : string := "/cpc4mega65";
constant CFG_FILE          : string := "/cpc4mega65/m2mcfg";

--------------------------------------------------------------------------------------------------------------------
-- General configuration settings: Reset, Pause, OSD behavior, Ascal, etc. (Selector 0x0110)
--------------------------------------------------------------------------------------------------------------------

constant SEL_GENERAL       : std_logic_vector(15 downto 0) := x"0110";  -- !!! DO NOT TOUCH !!!

-- START YOUR CONFIGURATION BELOW THIS LINE

-- at a minimum, keep the reset line active for this amount of "QNICE loops" (see gencfg.asm).
-- "0" means: deactivate this feature
constant RESET_COUNTER     : natural := 100;

-- put the core in PAUSE state if any OSD opens
constant OPTM_PAUSE        : boolean := false;

-- show the welcome screen in general
constant WELCOME_ACTIVE    : boolean := true;

-- shall the welcome screen also be shown after the core is reset?
-- (only relevant if WELCOME_ACTIVE is true)
constant WELCOME_AT_RESET  : boolean := true;

-- keyboard and joystick connection during reset and OSD
constant KEYBOARD_AT_RESET : boolean := false;
constant JOY_1_AT_RESET    : boolean := false;
constant JOY_2_AT_RESET    : boolean := false;

constant KEYBOARD_AT_OSD   : boolean := false;
constant JOY_1_AT_OSD      : boolean := false;
constant JOY_2_AT_OSD      : boolean := false;

-- Avalon Scaler settings (see ascal.vhd, used for HDMI output only)
-- 0=set ascal mode (via QNICE's ascal_mode_o) to the value of the config.vhd constant ASCAL_MODE
-- 1=do nothing, leave ascal mode alone, custom QNICE assembly code can still change it via M2M$ASCAL_MODE
--               and QNICE's CSR will be set to not automatically sync ascal_mode_i
-- 2=keep ascal mode in sync with the QNICE input register ascal_mode_i:
--   use this if you want to control the ascal mode for example via the Options menu
--   where you would wire the output of certain options menu bits with ascal_mode_i
constant ASCAL_USAGE       : natural := 2;
constant ASCAL_MODE        : natural := 0;   -- see ascal.vhd for the meaning of this value

-- Save on-screen-display settings if the file specified by CFG_FILE exists and if it has
-- the length of OPTM_SIZE bytes. If the first byte of the file has the value 0xFF then it
-- is considered as "default", i.e. the menu items specified by OPTM_G_STDSEL are selected.
-- If the file does not exists, then settings are not saved and OPTM_G_STDSEL always denotes the standard settings.
constant SAVE_SETTINGS     : boolean := true;

-- Delay in ms between the last write request to a virtual drive from the core and the start of the
-- cache flushing (i.e. writing to the SD card). Since every new write from the core invalidates the cache,
-- and therefore leads to a completely new writing of the cache (flushing), this constant prevents thrashing.
-- The default is 2 seconds (2000 ms). Should be reasonable for many systems, but if you have a very fast
-- or very slow system, you might need to change this constant.
--
-- Constraint (@TODO): Currently we have only one constant for all virtual drives, i.e. the delay is
-- the same for all virtual drives. This might be absolutely OK; future will tell. If we need to have
-- more flexibility: vdrives.vhd already supports one delay per virtual drive. All what would need
-- to be done in such a case is: Enhance config.vhd to have more constants plus enhance the initialization
-- routine VD_INIT in vdrives.asm (tagged by @TODO) to store different values in the appropriate registers.
constant VD_ANTI_THRASHING_DELAY : natural := 2000;

-- Amount of bytes saved in one iteration of the background saving (buffer flushing) process
-- Constraint (@TODO): Similar constraint as in VD_ANTI_THRASHING_DELAY: Only one value for all drives.
-- shell.asm and shell_vars.asm already supports distinct values per drive; config.vhd and VD_INIT would
-- needs to be updated in case we would need this feature in future
constant VD_ITERATION_SIZE       : natural := 100;

--------------------------------------------------------------------------------------------------------------------
-- Name and version of the core  (Selector 0x0200)
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!!
constant SEL_CORENAME      : std_logic_vector(15 downto 0) := x"0200";

-- START YOUR CONFIGURATION BELOW THIS LINE

-- Currently this is only used in the debug console. Use the welcome screen and the
-- help system to display the name and version of your core to the end user
constant CORENAME          : string := "CPC4MEGA65 M1";

--------------------------------------------------------------------------------------------------------------------
-- "Help" menu / Options menu  (Selectors 0x0300 .. 0x0312): DO NOT TOUCH
--------------------------------------------------------------------------------------------------------------------

-- !!! DO NOT TOUCH !!! Selectors for accessing the menu configuration data
constant SEL_OPTM_ITEMS       : std_logic_vector(15 downto 0) := x"0300";
constant SEL_OPTM_GROUPS      : std_logic_vector(15 downto 0) := x"0301";
constant SEL_OPTM_STDSEL      : std_logic_vector(15 downto 0) := x"0302";
constant SEL_OPTM_LINES       : std_logic_vector(15 downto 0) := x"0303";
constant SEL_OPTM_START       : std_logic_vector(15 downto 0) := x"0304";
constant SEL_OPTM_ICOUNT      : std_logic_vector(15 downto 0) := x"0305";
constant SEL_OPTM_MOUNT_DRV   : std_logic_vector(15 downto 0) := x"0306";
constant SEL_OPTM_SINGLESEL   : std_logic_vector(15 downto 0) := x"0307";
constant SEL_OPTM_MOUNT_STR   : std_logic_vector(15 downto 0) := x"0308";
constant SEL_OPTM_DIMENSIONS  : std_logic_vector(15 downto 0) := x"0309";
constant SEL_OPTM_SAVING_STR  : std_logic_vector(15 downto 0) := x"030A";
constant SEL_OPTM_HELP        : std_logic_vector(15 downto 0) := x"0310";
constant SEL_OPTM_CRTROM      : std_logic_vector(15 downto 0) := x"0311";
constant SEL_OPTM_CRTROM_STR  : std_logic_vector(15 downto 0) := x"0312";
   constant SEL_OPTM_DEPS        : std_logic_vector(15 downto 0) := x"0313";   -- M2M-UPSTREAM osm-deps

-- !!! DO NOT TOUCH !!! Configuration constants for OPTM_GROUPS (shell.asm and menu.asm expect them to be like this)
constant OPTM_G_TEXT       : integer := 16#00000#;         -- text that cannot be selected
constant OPTM_G_CLOSE      : integer := 16#000FF#;        -- menu items that closes menu
constant OPTM_G_STDSEL     : integer := 16#00100#;        -- item within a group that is selected by default
constant OPTM_G_LINE       : integer := 16#00200#;        -- draw a line at this position
constant OPTM_G_START      : integer := 16#00400#;        -- selector / cursor position after startup (only use once!)
                                                          -- 16#00800# is used in OPTM_G_MOUNT_DRV (OPTM_G_SINGLESEL)
constant OPTM_G_HEADLINE   : integer := 16#01000#;        -- like OPTM_G_TEXT but will be shown in a brigher color
                                                          -- 16#02000# is used in OPTM_G_HELP (plus OPTM_G_SINGLESEL)
                                                          -- 16#04000# is used in OPTM_G_SUBMENU
constant OPTM_G_SINGLESEL  : integer := 16#08000#;        -- single select item
constant OPTM_G_MOUNT_DRV  : integer := 16#08800#;        -- line item means: mount drive; first occurance = drive 0, second = drive 1, ...
constant OPTM_G_HELP       : integer := 16#0A000#;        -- line item means: help screen; first occurance = WHS(1), second = WHS(2), ...
constant OPTM_G_SUBMENU    : integer := 16#0C000#;        -- starts/ends a section that is treated as submenu
constant OPTM_G_LOAD_ROM   : integer := 16#18000#;        -- line item means: load ROM; first occurance = rom 0, second = rom 1, ...

-- M2M-UPSTREAM osm-deps: linea DEPENDIENTE. Solo se dibuja mientras este seleccionado uno de
-- los items de un grupo 'madre', indicados por una mascara de 4 bits. Bit 29.
constant OPTM_G_DEPENDENT  : integer := 16#20000000#;

-- OPTM_DEP(madre, item)          visible mientras el item de esa madre este seleccionado
-- OPTM_DEP2(madre, item_a, item_b)  visible con cualquiera de los dos
--
-- Se suman a la entrada de OPTM_GROUPS de la linea, igual que OPTM_G_STDSEL y compania.
function OPTM_DEP(mother : natural; item : natural) return natural is
begin
   return OPTM_G_DEPENDENT + ((2 ** item) * 16#02000000#) + (mother * 16#00020000#);
end function OPTM_DEP;
function OPTM_DEP2(mother : natural; item_a : natural; item_b : natural) return natural is
begin
   return OPTM_G_DEPENDENT + ((2 ** item_a + 2 ** item_b) * 16#02000000#) + (mother * 16#00020000#);
end function OPTM_DEP2;

constant OPTM_GTC          : natural := 30;   -- M2M-UPSTREAM osm-deps: era 17. El marcador de
                                             -- linea dependiente es el bit 29, asi que el vector
                                             -- tiene que llegar hasta ahi. Maximo 30: con 31 se
                                             -- desborda el rango entero de la expresion de abajo.
                                             -- Ensancharlo es TRANSPARENTE: cada rama existente del
                                             -- decodificador indexa los bits 0..16 sin cambios.

-- @TODO/REMINDER: If we added in future more configuration constants that are not meant to be saved in the
-- configuration file, such as OPTM_G_MOUNT_DRV and OPTM_G_LOAD_ROM, then we need to make sure that we
-- also extend _ROSMS_4A and _ROSMC_NEXTBIT in options.asm accordingly.
-- Also: Right now OPTM_G_SUBMENU cannot have a "selected" state (and therefore cannot be saved in the config file)
-- and therefore _ROSMS_4A and _ROSMC_NEXTBIT are not yet handling the situation. If we decided to change that in future,
-- we would need to define the right semantics everywhere.

--------------------------------------------------------------------------------------------------------------------
-- "Help" menu / Options menu: START YOUR CONFIGURATION BELOW THIS LINE
--------------------------------------------------------------------------------------------------------------------

-- Strings with which %s will be replaced in case the menu item is of type OPTM_G_MOUNT_DRV
constant OPTM_S_MOUNT      : string := "<Mount Drive>";     -- no disk image mounted, yet
constant OPTM_S_CRTROM     : string := "<Load>";            -- no ROM loaded, yet
constant OPTM_S_SAVING     : string := "<Saving>";          -- the internal write cache is dirty and not yet written back to the SD card

-- Size of menu and menu items
-- CAUTION: 1. End each line (also the last one) with a \n and make sure empty lines / separator lines are only consisting of a "\n"
--             Do use a lower case \n. If you forget one of them or if you use upper case, you will run into undefined behavior.
--          2. Start each line that contains an actual menu item (multi- or single-select) with a Space character,
--             otherwise you will experience visual glitches.
-- M5013 (menu 1.1): OPTM_SIZE = 37. NO PUEDE VALER 40: la v1.0 mide 40 y el firmware solo acepta
-- el fichero de ajustes si mide exactamente OPTM_SIZE bytes. Con el mismo tamano, quien actualice de
-- la v1.0 cargaria SU fichero viejo sobre un menu distinto, con cada opcion en otro sitio.
-- Con 37 el fichero viejo simplemente no se encuentra y se arranca con los valores por defecto.
-- Las builds de prueba de M5 usaron 49, 50 y 53 por el mismo motivo.
-- M5101 (v1.2): OPTM_SIZE = 36 (fuera Dump diagnostics y su separador, entra la linea de la
-- version). Mismo motivo que arriba: NO puede volver a valer 37 ni 40, o un fichero m2mcfg de la
-- 1.1 o de la 1.0 (que el firmware solo comprueba por TAMANO) se cargaria sobre este menu con
-- cada bit en otra linea. Con 36 el viejo se ignora y se arranca con los valores por defecto; la
-- release lleva su m2mcfg nuevo de 36 bytes.
-- v1.4: OPTM_SIZE = 61 (cinta, snapshot y submenu de ROMs). Tampoco coincide con ninguno de
-- los anteriores (36, 37, 40, 49, 50, 53), asi que un m2mcfg viejo se ignora. La release lleva
-- su m2mcfg nuevo de 61 bytes.
-- v1.5: OPTM_SIZE = 70 (submenu del modelo, 9 lineas). Tampoco coincide con ninguno de los
-- anteriores, asi que un m2mcfg de la 1.4 se ignora; la release lleva su m2mcfg nuevo de 70 bytes.
-- v1.5 (M9): OPTM_SIZE = 71 (linea "Cartridge" del CPC+). Las builds M8 usaban 70: un m2mcfg de
-- esas pruebas se ignora; la release lleva su m2mcfg nuevo de 71 bytes.
constant OPTM_SIZE         : natural := 71;  -- amount of items including empty lines:
                                             -- needs to be equal to the number of lines in OPTM_ITEMS and amount of items in OPTM_GROUPS
                                             -- IMPORTANT: If SAVE_SETTINGS is true and OPTM_SIZE changes: Make sure to re-generate and
                                             -- and re-distribute the config file. You can make a new one using M2M/tools/make_config.sh

-- Net size of the Options menu on the screen in characters (excluding the frame, which is hardcoded to two characters)
-- Without submenus: Use OPTM_SIZE as height, otherwise count how large the actually visible main menu is.
constant OPTM_DX           : natural := 23;
constant OPTM_DY           : natural := 23;  -- v1.5 M9: +1 por "Cartridge:%s"  -- v1.5: +1 por la linea "Model: %s" del menu principal  -- v1.4: el menu principal (21 lineas visibles) y el
                                             -- submenu de ROMs (21: lineas 21..41) son los mas altos.  -- M4044: 40 lineas menos las 15 del submenu de
                                             -- disquetera, las 7 del de HDMI y las 2 gemelas que
                                             -- NUNCA se ven a la vez. OPTM_DY cuenta lineas
                                             -- SIMULTANEAMENTE visibles, no estructurales.
                                             -- del submenu de disquetera y las 7 del de HDMI.

-- CPC4MEGA65 (M1B003): menu propio. El de la plantilla traia tres items "Drive X/Y/Z" con el
-- atributo OPTM_G_MOUNT_DRV, y con C_VDNUM=0 (sin disquetera hasta Milestone 2) el firmware
-- del Shell aborta con "FATAL ERROR: More menu items have the attribute OPTM_G_MOUNT_DRV than
-- there are virtual drives configured in globals.vhd using C_VDNUM" al abrir el OSD - visto en
-- hardware real con M1B002. Tambien se quitan los items de demo (Item A.1..A.4), que no
-- controlaban nada. Se conserva lo que si esta cableado de verdad en mega65.vhd: el submenu de
-- modos HDMI y los tres toggles (CRT emulation / Zoom-in / Audio improvements).
--
-- CPC4MEGA65 (M2): vuelven los items de montaje, ahora con disquetera de verdad detras
-- (C_VDNUM=2 en globals.vhd). El orden importa: la PRIMERA linea con OPTM_G_MOUNT_DRV es la
-- unidad 0 y la segunda la unidad 1, que es lo que el u765 ve como A: y B:. Al meter 3 lineas
-- al principio se han desplazado +3 todas las constantes C_MENU_* (v1.7: menu_pkg.vhd) (ver el aviso
-- de abajo): es exactamente el foot-gun que documenta la wiki.
--
-- AVISO (Video Pipeline wiki, S3.4 - "el foot-gun mas comun de este fichero"): las constantes
-- C_MENU_* (v1.7: menu_pkg.vhd) son numeros de linea de ESTE menu, empezando en 0, y nada comprueba
-- que sigan cuadrando al reordenar lineas. Si se toca este menu, hay que reajustarlas.
--
-- CPC4MEGA65 (M1B006): solo se ofrecen modos HDMI de 50Hz, por dos razones independientes:
--   1. El CPC es una maquina PAL de 50Hz - mismo criterio que AExp, que documenta "An OCS PAL
--      Amiga is a 50 Hz machine, so only 50 Hz HDMI modes are offered".
--   2. Los modos mas estrechos que VGA_DX son una MINA: digital_pipeline.vhd calcula
--      hdmi_shift = H_PIXELS - VGA_DX y lo mete en un puerto 'natural'. Con VGA_DX=720, el
--      modo "640x480 60 Hz" (H_PIXELS=640) da -80 -> violacion de rango, el mismo fallo que
--      casi se cuela en M1B004 al subir VGA_DX a 768. Quitando los modos de 60Hz desaparece
--      tambien el unico modo con H_PIXELS < 720.
constant OPTM_ITEMS        : string :=

   " Amstrad CPC\n"         &    -- 0   v1.5: ya no es solo el 6128
   "\n"                     &    -- 1
   " Drive A:%s\n"          &    -- 2   <- unidad 0 del u765 (primera linea OPTM_G_MOUNT_DRV)
   " Drive A:INTERNAL\n"    &    -- 3   gemela de TEXTO de la linea 2
   " Drive B:%s\n"          &    -- 4   <- unidad 1 del u765
   " Drive B:INTERNAL\n"    &    -- 5   gemela de TEXTO de la linea 4
   -- v1.4 (M7): cinta y snapshot. Son OPTM_G_LOAD_ROM: el ORDEN de las lineas LOAD_ROM es el
   -- indice en C_CRTROMS_MAN de globals.vhd (0 = cinta, 1 = snapshot, 2 = cartucho, 3 = Dandanator,
   -- 4 = OS, 5.. = ROMs altas).
   " Tape:%s\n"             &    -- 6   <- LOAD_ROM 0 (C_DEV_CPC_TAPE)
   " Snapshot:%s\n"         &    -- 7   <- LOAD_ROM 1 (C_DEV_CPC_SNA)
   " Cartridge:%s\n"        &    -- 8   <- LOAD_ROM 2 (C_DEV_CPC_CART, v1.5 M9: .CPR del CPC+)
   -- v1.6: la linea del Dandanator ocupa la que era la separacion (9): asi no se mueve ninguna
   -- otra linea y el m2mcfg de la 1.5 (71 lineas) sigue valiendo.
   " Dandanator:%s\n"       &    -- 9   <- LOAD_ROM 3 (C_DEV_CPC_DAN, ROM de 512 KB)
   -- v1.5 (M8): submenu del modelo. El "%s" lo resuelve el framework con el item elegido del
   -- grupo (igual que el de la disquetera): "Model: CPC 6128". Cambiar de modelo reinicia el
   -- CPC (main.vhd, model_rst_cnt). Todo lo de debajo baja 9 lineas (C_MENU_* en menu_pkg.vhd).
   -- v1.5 (M9): y una mas por la linea del cartucho.
   " Model: %s\n"           &    -- 10   submenu modelo: inicio
   " Model (CPC resets)\n"  &    -- 11
   "\n"                     &    -- 12
   " CPC 6128\n"            &    -- 13  <- C_MENU_MODEL_6128 (por defecto)
   " CPC 664\n"             &    -- 14  <- C_MENU_MODEL_664
   " CPC 464\n"             &    -- 15  <- C_MENU_MODEL_464
   " CPC 464+DDI-1\n"       &    -- 16  <- C_MENU_MODEL_464DDI (464 con su disquetera: AMSDOS)
   " CPC 6128 Plus\n"       &    -- 17  <- C_MENU_MODEL_PLUS (M9203: 6128 + /cpc4mega65/system_plus.cpr)
   " Back to main menu\n"   &    -- 18  submenu modelo: fin
   -- M4032: todo lo de la disquetera fisica pasa a un SUBMENU.
   --
   -- Por que: "FORMAT WHOLE DISK !!" destruye un disquete entero y estaba en el menu
   -- principal, al lado de cosas inocuas como el cambio de puertos de joystick. Ahora hay que
   -- entrar a proposito, igual que en el submenu de HDMI, y aqui esta mucho mas justificado.
   --
   -- CONTIGUIDAD OBLIGATORIA: un bloque de submenu va seguido desde su cabecera hasta su
   -- cierre, sin reordenar. No es una preferencia de estilo - AExp lo intento y se lo refuto
   -- el hardware (fatal 0x001F al salir del submenu en R3): los bloques se definen por
   -- contiguidad y el bit i del menu esta atado posicionalmente a la linea i.
   --
   -- El "%s" de la cabecera lo resuelve SUBMENU_SUMMARY en nuestro propio firmware
   -- (CORE/m2m-rom/m2m-rom.asm), que hoy devuelve 0 = sin cadena propia; el framework
   -- muestra entonces el item seleccionado del grupo del submenu, que es justo lo que
   -- queremos: "Internal floppy: Drive A:".
   " Internal floppy: %s\n" &    -- 19  submenu: inicio
   " Internal floppy\n"     &    -- 20
   "\n"                     &    -- 21
   " Off\n"                 &    -- 22  <- C_MENU_FLOPPY_OFF (por defecto)
   " Drive A:\n"            &    -- 23  <- C_MENU_FLOPPY_A
   " Drive B:\n"            &    -- 24  <- C_MENU_FLOPPY_B
   "\n"                     &    -- 25
   " FORMAT WHOLE DISK !!\n" &   -- 26  <- C_MENU_FLOPPY_FMT (DESTRUYE EL DISQUETE ENTERO)
   " COPY IMAGE TO DISK !!\n" &  -- 27  <- C_MENU_FLOPPY_COPY (DESTRUYE EL DISQUETE ENTERO)
   "\n"                     &    -- 28
   " Back to main menu\n"   &    -- 29  submenu: fin
   -- v1.4 (M6): submenu de ROMs. La cabecera NO lleva "%s": con %s el framework buscaria el
   -- item seleccionado de un grupo del submenu, y aqui solo hay lineas LOAD_ROM, que nunca
   -- quedan seleccionadas -> fatal ERR_F_MENUNGRP (M2M/rom/options.asm, OPTM_CB_SHOW).
   -- Las ROMs que se cargan solas al arrancar (OS, BASIC, AMSDOS y las romNN.rom opcionales
   -- de /cpc4mega65) siguen mostrando "<Load>": el framework solo pone nombre a lo que se
   -- carga desde el menu.
   " ROMs\n"                &    -- 30  submenu ROMs: inicio
   " ROMs (reset on load)\n" &   -- 31
   "\n"                     &    -- 32
   " OS:%s\n"               &    -- 33  <- LOAD_ROM 4 (ROM baja: firmware)
   " ROM 0 BASIC:%s\n"      &    -- 34  <- LOAD_ROM 5 (banco alto 0)
   " ROM 1:%s\n"            &    -- 35
   " ROM 2:%s\n"            &    -- 36
   " ROM 3:%s\n"            &    -- 37
   " ROM 4:%s\n"            &    -- 38
   " ROM 5:%s\n"            &    -- 39
   " ROM 6:%s\n"            &    -- 40
   " ROM 7 AMSDOS:%s\n"     &    -- 41  <- LOAD_ROM 12 (banco alto 7)
   " ROM 8:%s\n"            &    -- 42
   " ROM 9:%s\n"            &    -- 43
   " ROM 10:%s\n"           &    -- 44
   " ROM 11:%s\n"           &    -- 45
   " ROM 12:%s\n"           &    -- 46
   " ROM 13:%s\n"           &    -- 47
   " ROM 14:%s\n"           &    -- 48
   " ROM 15:%s\n"           &    -- 49
   "\n"                     &    -- 50
   " Back to main menu\n"   &    -- 51  submenu ROMs: fin
   "\n"                     &    -- 52
   " Swap joystick ports\n" &    -- 53  <- C_MENU_FLIP_JOYS
   " Tape sound\n"          &    -- 54  <- C_MENU_TAPE_SOUND (v1.4)
   "\n"                     &    -- 55
   " HDMI: %s\n"            &    -- 56  submenu HDMI: inicio
   " HDMI Settings\n"       &    -- 57
   "\n"                     &    -- 58
   " 720p 50 Hz 16:9\n"     &    -- 59  <- C_MENU_HDMI_16_9_50
   " 576p 50 Hz 4:3\n"      &    -- 60  <- C_MENU_HDMI_4_3_50
   " 576p 50 Hz 5:4\n"      &    -- 61  <- C_MENU_HDMI_5_4_50
   "\n"                     &    -- 62
   " Back to main menu\n"   &    -- 63  submenu HDMI: fin
   "\n"                     &    -- 64
   " HDMI: CRT emulation\n" &    -- 65  <- C_MENU_CRT_EMULATION
   " HDMI: Zoom-in\n"       &    -- 66  <- C_MENU_HDMI_ZOOM
   " Audio improvements\n"  &    -- 67  <- C_MENU_IMPROVE_AUDIO
   "\n"                     &    -- 68
   " Close Menu\n"          &    -- 69
   " CPC4MEGA65 V1.7\n";         -- 69

-- define your own constants here and choose meaningful names
-- make sure that your first group uses the value 1 (0 means "no menu item", such as text and line),
-- and be aware that you can only have a maximum of 254 groups (255 means "Close Menu");
-- also make sure that your group numbers are monotonic increasing (e.g. 1, 2, 3, 4, ...)
-- single-select items and therefore also drive mount items need to have unique identifiers
-- CPC4MEGA65 (M2): cada unidad necesita su propio ID de grupo, aunque las dos sean del mismo
-- tipo (mismo criterio que C64MEGA65 con OPTM_G_MOUNT_8/OPTM_G_MOUNT_9). Los IDs tienen que
-- ser crecientes en el orden en que aparecen en el menu, y las unidades van las primeras, asi
-- que los grupos de video se han renumerado a partir del 3.
-- M4032: los IDs de grupo tienen que ser CRECIENTES en el orden en que aparecen en el menu,
-- y al meter la disquetera en un submenu "Swap joystick ports" queda por detras de ella.
constant OPTM_G_MOUNT_A    : integer := 1;
constant OPTM_G_MOUNT_B    : integer := 2;
-- v1.4: cinta, snapshot y las 17 ROMs. Cada linea LOAD_ROM necesita su propio ID (igual que
-- las unidades), y el firmware (FILTER_FILES en m2m-rom.asm) usa el ID para decidir que
-- extensiones ensena el navegador: make_rom.sh los exporta como CPC_GRP_*.
constant OPTM_G_TAPE       : integer := 3;
constant OPTM_G_SNA        : integer := 4;
constant OPTM_G_CART       : integer := 5;   -- v1.5 (M9): cartucho .CPR del CPC+
constant OPTM_G_DAN        : integer := 6;   -- v1.6: ROM del Dandanator (los de debajo +1)
constant OPTM_G_MODEL      : integer := 7;   -- v1.5 (M8): 6128 / 664 / 464 / 464+DDI-1 (radio)
constant OPTM_G_FLOPPY_TGT : integer := 8;   -- M4B/M4032: Off / Drive A: / Drive B: (radio)
constant OPTM_G_FLOPPY_FMT : integer := 9;   -- M4C1: la accion de FORMATEAR
constant OPTM_G_FLOPPY_CPY : integer := 10;   -- M4034: copiar la imagen de la OTRA unidad al disquete
constant OPTM_G_ROM_OS     : integer := 11;   -- ROM baja
constant OPTM_G_ROM_FIRST  : integer := 12;   -- banco alto 0; el banco n es 12 + n (hasta 27)
constant OPTM_G_ROM_LAST   : integer := 27;  -- banco alto 15
constant OPTM_G_FLIP_JOYS  : integer := 28;  -- M3
constant OPTM_G_TAPE_SND   : integer := 29;  -- v1.4: oir la cinta mientras carga
constant OPTM_G_HDMI       : integer := 30;
constant OPTM_G_CRT        : integer := 31;
constant OPTM_G_Zoom       : integer := 32;
constant OPTM_G_Audio      : integer := 33;
-- M5013: MENU 1.1. Desaparecen "Read disk now", "WRITE BACK TO DISK", "Auto write-back" y
-- todo el submenu de pruebas del Milestone 5: el modo live es el UNICO modo de la disquetera
-- y la reescritura es siempre automatica (el interruptor fisico de proteccion del disquete es
-- el 'apagado'). Los IDs de grupo se renumeran seguidos.

-- !!! DO NOT TOUCH !!!
type OPTM_GTYPE is array (0 to OPTM_SIZE - 1) of integer range 0 to 2**OPTM_GTC- 1;

-- define your menu groups: which menu items are belonging together to form a group?
-- where are separator lines? which items should be selected by default?
-- make sure that you have exactly the same amount of entries here than in OPTM_ITEMS and defined by OPTM_SIZE
constant OPTM_GROUPS       : OPTM_GTYPE := ( OPTM_G_TEXT + OPTM_G_HEADLINE,            --  0 Headline "Amstrad CPC"
                                             OPTM_G_LINE,                              --  1 Line

                                             OPTM_G_MOUNT_A + OPTM_G_MOUNT_DRV + OPTM_G_START + OPTM_DEP2(OPTM_G_FLOPPY_TGT, 0, 2),  --  2 Drive A: imagen
                                             OPTM_G_TEXT + OPTM_DEP(OPTM_G_FLOPPY_TGT, 1),  --  3 Drive A: es la disquetera
                                             OPTM_G_MOUNT_B + OPTM_G_MOUNT_DRV + OPTM_DEP2(OPTM_G_FLOPPY_TGT, 0, 1),  --  4 Drive B: imagen
                                             OPTM_G_TEXT + OPTM_DEP(OPTM_G_FLOPPY_TGT, 2),  --  5 Drive B: es la disquetera
                                             OPTM_G_TAPE + OPTM_G_LOAD_ROM,            --  6 Tape
                                             OPTM_G_SNA  + OPTM_G_LOAD_ROM,            --  7 Snapshot
                                             OPTM_G_CART + OPTM_G_LOAD_ROM,            --  8 Cartridge (v1.5, M9)
                                             OPTM_G_DAN  + OPTM_G_LOAD_ROM,            --  9 Dandanator (v1.6)

                                             OPTM_G_SUBMENU,                           -- 10 Model submenu: START
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,            -- 11 Headline "Model"
                                             OPTM_G_LINE,                              -- 12 Line
                                             OPTM_G_MODEL + OPTM_G_STDSEL,             -- 13 CPC 6128, por defecto
                                             OPTM_G_MODEL,                             -- 14 CPC 664
                                             OPTM_G_MODEL,                             -- 15 CPC 464
                                             OPTM_G_MODEL,                             -- 16 CPC 464 + DDI-1
                                             OPTM_G_MODEL,                             -- 17 CPC 6128 Plus (M9203)
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,            -- 18 Model submenu: END

                                             OPTM_G_SUBMENU,                           -- 19 Floppy submenu: START
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,            -- 20 Headline "Internal floppy"
                                             OPTM_G_LINE,                              -- 21 Line
                                             OPTM_G_FLOPPY_TGT + OPTM_G_STDSEL,        -- 22 Off, por defecto
                                             OPTM_G_FLOPPY_TGT,                        -- 23 Drive A:
                                             OPTM_G_FLOPPY_TGT,                        -- 24 Drive B:
                                             OPTM_G_LINE,                              -- 25 Line
                                             OPTM_G_FLOPPY_FMT + OPTM_G_SINGLESEL,     -- 26 FORMAT WHOLE DISK !!
                                             OPTM_G_FLOPPY_CPY + OPTM_G_SINGLESEL,     -- 27 COPY IMAGE TO DISK !!
                                             OPTM_G_LINE,                              -- 28 Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,            -- 29 Floppy submenu: END

                                             OPTM_G_SUBMENU,                           -- 30 ROMs submenu: START
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,            -- 31 Headline "ROMs"
                                             OPTM_G_LINE,                              -- 32 Line
                                             OPTM_G_ROM_OS + OPTM_G_LOAD_ROM,          -- 33 OS
                                             OPTM_G_ROM_FIRST +  0 + OPTM_G_LOAD_ROM,  -- 34 ROM 0 BASIC
                                             OPTM_G_ROM_FIRST +  1 + OPTM_G_LOAD_ROM,  -- 35 ROM 1
                                             OPTM_G_ROM_FIRST +  2 + OPTM_G_LOAD_ROM,  -- 36 ROM 2
                                             OPTM_G_ROM_FIRST +  3 + OPTM_G_LOAD_ROM,  -- 37 ROM 3
                                             OPTM_G_ROM_FIRST +  4 + OPTM_G_LOAD_ROM,  -- 38 ROM 4
                                             OPTM_G_ROM_FIRST +  5 + OPTM_G_LOAD_ROM,  -- 39 ROM 5
                                             OPTM_G_ROM_FIRST +  6 + OPTM_G_LOAD_ROM,  -- 40 ROM 6
                                             OPTM_G_ROM_FIRST +  7 + OPTM_G_LOAD_ROM,  -- 41 ROM 7 AMSDOS
                                             OPTM_G_ROM_FIRST +  8 + OPTM_G_LOAD_ROM,  -- 42 ROM 8
                                             OPTM_G_ROM_FIRST +  9 + OPTM_G_LOAD_ROM,  -- 43 ROM 9
                                             OPTM_G_ROM_FIRST + 10 + OPTM_G_LOAD_ROM,  -- 44 ROM 10
                                             OPTM_G_ROM_FIRST + 11 + OPTM_G_LOAD_ROM,  -- 45 ROM 11
                                             OPTM_G_ROM_FIRST + 12 + OPTM_G_LOAD_ROM,  -- 46 ROM 12
                                             OPTM_G_ROM_FIRST + 13 + OPTM_G_LOAD_ROM,  -- 47 ROM 13
                                             OPTM_G_ROM_FIRST + 14 + OPTM_G_LOAD_ROM,  -- 48 ROM 14
                                             OPTM_G_ROM_FIRST + 15 + OPTM_G_LOAD_ROM,  -- 49 ROM 15
                                             OPTM_G_LINE,                              -- 50 Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,            -- 51 ROMs submenu: END

                                             OPTM_G_LINE,                              -- 52 Line
                                             OPTM_G_FLIP_JOYS + OPTM_G_SINGLESEL,      -- 53 Swap joystick ports
                                             OPTM_G_TAPE_SND + OPTM_G_SINGLESEL + OPTM_G_STDSEL,  -- 54 Tape sound (por defecto si)
                                             OPTM_G_LINE,                              -- 55 Line

                                             OPTM_G_SUBMENU,                           -- 56 HDMI submenu: START ("HDMI: %s")
                                             OPTM_G_TEXT + OPTM_G_HEADLINE,            -- 57 Headline "HDMI Settings"
                                             OPTM_G_LINE,                              -- 58 Line
                                             OPTM_G_HDMI + OPTM_G_STDSEL,              -- 59 720p 50 Hz 16:9, por defecto
                                             OPTM_G_HDMI,                              -- 60 576p 50 Hz 4:3
                                             OPTM_G_HDMI,                              -- 61 576p 50 Hz 5:4
                                             OPTM_G_LINE,                              -- 62 Line
                                             OPTM_G_CLOSE + OPTM_G_SUBMENU,            -- 63 HDMI submenu: END

                                             OPTM_G_LINE,                              -- 64 Line
                                             OPTM_G_CRT     + OPTM_G_SINGLESEL,        -- 65 CRT emulation (on/off)
                                             OPTM_G_Zoom    + OPTM_G_SINGLESEL,        -- 66 Zoom-in (on/off)
                                             OPTM_G_Audio   + OPTM_G_SINGLESEL,        -- 67 Audio improvements (on/off)
                                             OPTM_G_LINE,                              -- 68 Line

                                             OPTM_G_CLOSE,                             -- 69 Close Menu
                                             OPTM_G_TEXT                               -- 70 "CPC4MEGA65 V1.7"
                                           );

--------------------------------------------------------------------------------------------------------------------
-- !!! CAUTION: M2M FRAMEWORK CODE !!! DO NOT TOUCH ANYTHING BELOW THIS LINE !!!
--------------------------------------------------------------------------------------------------------------------

--------------------------------------------------------------------------------------------------------------------
-- Address Decoding
--------------------------------------------------------------------------------------------------------------------

begin

addr_decode : process(clk_i)
   -- return ASCII value of given string at the position defined by index (zero-based)
   pure function str2data(str : string; index : integer) return std_logic_vector is
   variable strpos : integer;
   begin
      strpos := index + 1;
      if strpos <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(strpos)), 16));
      else
         return X"0000"; -- zero terminated strings
      end if;
   end function str2data;

   -- return the dimensions of the Options menu
   pure function getDXDY(dx, dy, index: natural) return std_logic_vector is
   begin
      case index is
         when 0 => return std_logic_vector(to_unsigned(dx + 2, 16));
         when 1 => return std_logic_vector(to_unsigned(dy + 2, 16));
         when others => return X"0000";
      end case;
   end function getDXDY;

   -- convert bool to std_logic_vector
   pure function bool2slv(b: boolean) return std_logic_vector is
   begin
      if b then
         return x"0001";
      else
         return x"0000";
      end if;
   end function bool2slv;

   -- return the General Configuration settings
   function getGenConf(index: natural) return std_logic_vector is
   begin
      case index is
         when 1      => return std_logic_vector(to_unsigned(RESET_COUNTER, 16));
         when 2      => return bool2slv(OPTM_PAUSE);
         when 3      => return bool2slv(WELCOME_ACTIVE);
         when 4      => return bool2slv(WELCOME_AT_RESET);
         when 5      => return bool2slv(KEYBOARD_AT_RESET);
         when 6      => return bool2slv(JOY_1_AT_RESET);
         when 7      => return bool2slv(JOY_2_AT_RESET);
         when 8      => return bool2slv(KEYBOARD_AT_OSD);
         when 9      => return bool2slv(JOY_1_AT_OSD);
         when 10     => return bool2slv(JOY_2_AT_OSD);
         when 11     => return std_logic_vector(to_unsigned(ASCAL_USAGE, 16));
         when 12     => return std_logic_vector(to_unsigned(ASCAL_MODE, 16));
         when 13     => return std_logic_vector(to_unsigned(VD_ANTI_THRASHING_DELAY, 16));
         when 14     => return std_logic_vector(to_unsigned(VD_ITERATION_SIZE, 16));
         when 15     => return bool2slv(SAVE_SETTINGS);
         when others => return x"0000";
      end case;
   end function getGenConf;

   variable index           : integer;
   variable whs_page_index  : integer;
   variable whs_array_index : integer;

begin

   if falling_edge(clk_i) then

      index := to_integer(unsigned(address_i(11 downto 0)));
      whs_page_index  := to_integer(unsigned(address_i(19 downto 12)));
      whs_array_index := to_integer(unsigned(address_i(23 downto 20)));

      data_o <= x"EEEE";

      -----------------------------------------------------------------------------------
      -- Welcome & Help System: upper 4 bits of address equal SEL_WHS' upper 4 bits
      -----------------------------------------------------------------------------------

      if address_i(27 downto 24) = SEL_WHS(15 downto 12) then

         if  whs_array_index < WHS_RECORDS then
            if index = 4095 then
               data_o <= std_logic_vector(to_unsigned(WHS(whs_array_index).page_count, 16));
            else
               if index < WHS(whs_array_index).page_length(whs_page_index) then
                  data_o <= str2data(WHS_DATA, WHS(whs_array_index).page_start(whs_page_index) + index);
               else
                  data_o <= (others => '0'); -- zero-terminated strings
               end if;
            end if;
         end if;

      -----------------------------------------------------------------------------------
      -- All other selectors, which are 16-bit values
      -----------------------------------------------------------------------------------

      else

         case address_i(27 downto 12) is
            when SEL_GENERAL           => data_o <= getGenConf(index);
            when SEL_DIR_START         => data_o <= str2data(DIR_START, index);
            when SEL_CFG_FILE          => data_o <= str2data(CFG_FILE, index);
            when SEL_CORENAME          => data_o <= str2data(CORENAME, index);
            when SEL_OPTM_ITEMS        => data_o <= str2data(OPTM_ITEMS, index);
            when SEL_OPTM_MOUNT_STR    => data_o <= str2data(OPTM_S_MOUNT, index);
            when SEL_OPTM_CRTROM_STR   => data_o <= str2data(OPTM_S_CRTROM, index);
            when SEL_OPTM_SAVING_STR   => data_o <= str2data(OPTM_S_SAVING, index);
            when SEL_OPTM_GROUPS       => data_o <= std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(15)) &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(14)) & "0" &
                                                    std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(12)) & "0000" &
                                                    std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(7 downto 0));
            when SEL_OPTM_STDSEL       => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(8));
            when SEL_OPTM_LINES        => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(9));
            when SEL_OPTM_START        => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(10));
            when SEL_OPTM_MOUNT_DRV    => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(11));
            when SEL_OPTM_HELP         => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(13));
            when SEL_OPTM_SINGLESEL    => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(15));
            when SEL_OPTM_CRTROM       => data_o <= x"000" & "000" & std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(16));
            when SEL_OPTM_ICOUNT       => data_o <= x"00" & std_logic_vector(to_unsigned(OPTM_SIZE, 8));
            when SEL_OPTM_DIMENSIONS   => data_o <= getDXDY(OPTM_DX, OPTM_DY, index);


            -- M2M-UPSTREAM osm-deps. El indice 4095 es el SONDEO: si no devuelve 0x2DEF, el
            -- framework considera que este core no sirve la funcion y deja todas las lineas
            -- visibles incondicionalmente, que es el comportamiento de siempre.
            -- Formato de cada palabra: bit 12 = la linea es dependiente, bits 11-8 = mascara de
            -- items de la madre, bits 7-0 = identificador del grupo madre.
            when SEL_OPTM_DEPS         => if index = 4095 then
                                             data_o <= x"2DEF";
                                          else
                                             data_o <= "000" &
                                                std_logic(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(29)) &
                                                std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(28 downto 25)) &
                                                std_logic_vector(to_unsigned(OPTM_GROUPS(index), OPTM_GTC)(24 downto 17));
                                          end if;
            when others                => null;
         end case;
      end if;
   end if;
end process;

end architecture beh;

