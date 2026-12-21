----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.7, auditoria R5): indices de las lineas del menu (OSM)
--
-- Hasta la v1.6 estaban al principio de mega65.vhd. Son el numero de linea (base 0) de
-- OPTM_ITEMS en config.vhd y el bit de qnice/main_osm_control_i que esa linea controla.
--
-- Comprobacion automatica: cada linea de OPTM_ITEMS que controla algo lleva en su comentario
-- "<- C_MENU_XXX". CORE/m2m-rom/heap_check.py (lo llama synth_pre.tcl antes de sintetizar)
-- cruza esas marcas con las constantes de aqui y para la build si alguna no cuadra. Asi un
-- menu reordenado no deja FORMAT WHOLE DISK en la linea de otra opcion.
--
-- make_rom.sh lee las lineas "constant C_MENU_" de este fichero (desde la columna 0) para
-- generar osm_const.asm (CPC_OSM_*) para el firmware: no cambiar el formato.
--
-- Historia de los desplazamientos (de mega65.vhd):
----------------------------------------------------------------------------------

package menu_pkg is

-- CPC4MEGA65 (M1B003): numeros de linea (base 0) del menu de config.vhd/OPTM_ITEMS. Nada
-- comprueba automaticamente que sigan cuadrando - si se reordena el menu, hay que reajustar
-- esto a mano (Video Pipeline wiki S3.4: "el foot-gun mas comun de este fichero").
-- CPC4MEGA65 (M1B006): solo modos de 50Hz (maquina PAL), y ademas ninguno con H_PIXELS < 720,
-- porque hdmi_shift = H_PIXELS - VGA_DX se mete en un 'natural' y se iria a negativo - ver el
-- comentario largo en config.vhd/OPTM_ITEMS.
-- CPC4MEGA65 (M2): +3 respecto a M1B006, por las tres lineas nuevas (Drive A:, Drive B: y
-- separador) al principio de OPTM_ITEMS. Justo el reajuste manual del que avisa la wiki.
-- CPC4MEGA65 (M3): +2 mas, por "Swap joystick ports" y su separador.
-- CPC4MEGA65 (M4A): +1 mas, por "Floppy: motor test".
-- CPC4MEGA65 (M4032): la disquetera fisica se muda a un submenu, asi que todo lo suyo baja y
-- "Swap joystick ports" queda por detras. Comprobado con el script de indices del scratchpad,
-- que cruza cada constante con el TEXTO de la linea que direcciona.
-- v1.4: Tape:/Snapshot: (lineas 6 y 7) entran en el menu principal, la disquetera baja +2,
-- y el submenu de ROMs (lineas 20..41) empuja todo lo demas +22 (+24 en total), mas la
-- linea nueva "Tape sound" (44) detras de "Swap joystick ports".
-- v1.5 (M8): el submenu "Model" (lineas 9..17) entra delante de la disquetera: todo lo de
-- debajo baja +9.
-- v1.5 (M9): la linea "Cartridge:%s" (8) entra detras de Snapshot: todo lo de debajo +1.
constant C_MENU_MODEL_6128     : natural := 13;    -- radio: modelo (por defecto)
constant C_MENU_MODEL_664      : natural := 14;
constant C_MENU_MODEL_464      : natural := 15;
constant C_MENU_MODEL_464DDI   : natural := 16;    -- 464 con la disquetera DDI-1 (AMSDOS)
-- M9203: "CPC 6128 Plus" ocupa la linea 17, que era una linea en blanco: nada se mueve.
constant C_MENU_MODEL_PLUS     : natural := 17;
constant C_MENU_FLOPPY_OFF     : natural := 22;    -- radio: la disquetera no se usa
constant C_MENU_FLOPPY_A       : natural := 23;
constant C_MENU_FLOPPY_B       : natural := 24;
constant C_MENU_FLOPPY_FMT     : natural := 26;
constant C_MENU_FLOPPY_COPY    : natural := 27;   -- M4034: copiar la imagen de la OTRA unidad al disquete
-- M5101 (v1.2): fuera C_MENU_FLOPPY_DUMP (y su linea, 17, con el separador): todo lo que venia
-- detras baja 2. La linea 35 nueva es solo texto (la version) y no tiene constante.
constant C_MENU_FLIP_JOYS      : natural := 53;
constant C_MENU_TAPE_SOUND     : natural := 54;   -- v1.4
constant C_MENU_HDMI_16_9_50   : natural := 59;
constant C_MENU_HDMI_4_3_50    : natural := 60;
constant C_MENU_HDMI_5_4_50    : natural := 61;
constant C_MENU_CRT_EMULATION  : natural := 65;
constant C_MENU_HDMI_ZOOM      : natural := 66;
constant C_MENU_IMPROVE_AUDIO  : natural := 67;
-- M5013: MENU 1.1. OPTM_SIZE 37. Desaparecen "Read disk now", "WRITE BACK TO DISK", "Auto
-- write-back" y el submenu de pruebas de M5. El firmware (m2m-rom.asm) todavia referencia
-- CPC_OSM_FLOPPY_TEST y CPC_OSM_FLOPPY_WB, que make_rom.sh genera a partir de ESTAS constantes:
-- se dejan como ALIAS de FMT y COPY, para que desmarcar "la accion que ya no existe" sea
-- desmarcar una que si existe y no haga dano (nunca se activan: ningun bit del core las pone).
-- NO LEER con main_osm_control_i: valen lo mismo que FMT/COPY.
constant C_MENU_FLOPPY_TEST    : natural := 26;   -- alias de FMT (solo para el firmware)
constant C_MENU_FLOPPY_WB      : natural := 27;   -- alias de COPY (solo para el firmware)

end package menu_pkg;
