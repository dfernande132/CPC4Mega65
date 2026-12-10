---------------------------------------------------------------------------------------------------------
-- CPC4MEGA65 - Milestone 4, fase B2b-ii: construccion de la imagen .DSK en el buffer
--
-- Va escribiendo en el buffer de imagen de M2 una imagen .DSK equivalente al disquete fisico,
-- segun se va leyendo. El u765 y toda la cadena de M2 no se enteran de que el origen es un
-- disco real en vez de un fichero de la SD: ven una imagen normal.
--
-- GEOMETRIA, que cuadra exactamente con el formato DATA del CPC:
--   256 (info de disco) + 40 x (256 info de pista + 9 x 512 datos) = 194.816 bytes
-- que es justo el tamano de un .dsk estandar del CPC.
--
-- POR QUE NO HAY BUFFER DE PISTA INTERMEDIO: cada sector se escribe directamente en su sitio
-- final, calculando la direccion a partir de su identificador (ranura 0..8). El bloque de
-- informacion de pista se escribe al TERMINAR la pista, cuando ya se conoce la lista de
-- sectores, en una direccion que se conoce desde el principio. Efecto util de calcular la
-- direccion por identificador: si un sector falla el CRC y se relee en la vuelta siguiente,
-- sobrescribe exactamente el mismo sitio - es idempotente, sin logica extra.
--
-- Lo que el u765 lee de verdad de estas cabeceras (comprobado en rtl/u765/u765.sv:424-453):
--   byte 0x00      "M" (o "E" para extendido) - solo mira esa primera letra
--   byte 0x30      numero de pistas
--   byte 0x31      numero de caras
--   byte 0x33      tamano de pista en unidades de 256 bytes (0x13 = 19 -> 4864 bytes)
-- y despues, por pista, el bloque "Track-Info" para saber que sectores hay.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
---------------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity floppy_dsk is
   generic (
      G_TRACKS       : natural := 40;
      G_SECTORS      : natural := 9;       -- por pista, en formato DATA del CPC
      G_SECSIZE      : natural := 512;
      G_CLK_HZ       : natural := 64_000_000   -- M4019: para el contador de milisegundos
   );
   port (
      clk_i          : in  std_logic;
      rst_i          : in  std_logic;

      -- Control desde floppy_scan
      start_i        : in  std_logic;                     -- pulso: empieza una imagen nueva
      track_i        : in  std_logic_vector(6 downto 0);  -- pista que se esta leyendo AHORA
      track_done_i   : in  std_logic;                     -- pulso: pista terminada
      -- M4021: la pista a la que corresponde ese pulso. NO es track_i: cuando el pulso llega,
      -- el contador de floppy_scan ya se ha incrementado en el mismo flanco. Usar track_i aqui
      -- escribia cada cabecera en la ranura de la pista SIGUIENTE, dejaba la pista 0 sin
      -- cabecera y tiraba la de la 39 fuera de la imagen.
      done_track_i   : in  std_logic_vector(6 downto 0);
      sect_count_i   : in  std_logic_vector(4 downto 0);  -- sectores validos de esa pista

      -- Flujo de datos desde floppy_mfm
      data_byte_i    : in  std_logic_vector(7 downto 0);
      data_valid_i   : in  std_logic;
      data_offset_i  : in  std_logic_vector(10 downto 0);
      sec_slot_i     : in  std_logic_vector(4 downto 0);
      sec_ok_i       : in  std_logic;
      id_track_i     : in  std_logic_vector(7 downto 0);
      id_side_i      : in  std_logic_vector(7 downto 0);
      id_sector_i    : in  std_logic_vector(7 downto 0);
      id_size_i      : in  std_logic_vector(7 downto 0);

      -- Puerto de escritura del buffer de imagen (puerto B, libre desde M2)
      buf_addr_o     : out std_logic_vector(17 downto 0);
      buf_data_o     : out std_logic_vector(7 downto 0);
      buf_we_o       : out std_logic;

      -- Tamano final de la imagen, para anunciarla al montarla
      img_size_o     : out std_logic_vector(31 downto 0);
      busy_o         : out std_logic;

      -- M4019 TELEMETRIA. Se escribe DENTRO de las zonas no usadas de las cabeceras del
      -- propio .DSK, asi que el volcado a la SD sirve a la vez de diagnostico y de imagen
      -- verificable, y la imagen sigue siendo un .DSK valido que el u765 lee igual.
      --   * cabecera de disco, 0x34..0x47: telemetria global (los bytes 0x34.. solo los usa
      --     el formato EDSK para su tabla de tamanos por pista, y nosotros generamos "MV")
      --   * cabecera de pista, 0x60..0x6B: telemetria de esa pista (la lista de sectores
      --     ocupa 0x18..0x5F con 9 sectores, o sea que de 0x60 en adelante esta libre)
      -- Ver la tabla completa en la cabecera de la arquitectura.
      finish_i       : in  std_logic;                     -- pulso: recorrido terminado
      tlm_seen_i     : in  std_logic_vector(31 downto 0); -- IDs vistos en la pista
      tlm_revs_i     : in  std_logic_vector(3 downto 0);  -- vueltas consumidas
      tlm_idcrc_i    : in  std_logic_vector(15 downto 0); -- CRC de ID fallidos
      tlm_dtcrc_i    : in  std_logic_vector(15 downto 0); -- CRC de datos fallidos
      tlm_badtrk_i   : in  std_logic_vector(4 downto 0);
      tlm_poscode_i  : in  std_logic_vector(4 downto 0);
      tlm_flags_i    : in  std_logic_vector(7 downto 0);
      tlm_pllcells_i : in  std_logic_vector(15 downto 0);   -- M4024
      tlm_runts_i    : in  std_logic_vector(15 downto 0);   -- M4025
      tlm_u765_i     : in  std_logic_vector(15 downto 0);   -- M4028: estado interno del u765
      -- M4026: telemetria del FORMATEO, arrastrada hasta la siguiente lectura
      tlm_wgate_i    : in  std_logic_vector(31 downto 0);
      tlm_wdata_i    : in  std_logic_vector(31 downto 0);
      -- M4033: mapa de pistas que el CPC ha ESCRITO en la imagen desde la ultima lectura
      -- fisica. Lo construye main.vhd a partir de las peticiones de escritura del u765.
      -- Paso 1 de la reescritura por pistas: de momento SOLO SE MIDE, no se escribe nada.
      tlm_dirty_i    : in  std_logic_vector(39 downto 0);
      -- M4034: flancos de escritura del u765 SIN filtrar, y motivo del ultimo rechazo del
      -- copiador. El primero separa 'no hubo ninguna escritura' de 'hubo pero las mapee mal',
      -- que en M4033 eran indistinguibles. El segundo sale por aqui porque durante una copia
      -- este modulo no corre: se lee haciendo una LECTURA despues.
      tlm_wredge_i   : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_cperr_i    : in  std_logic_vector(3 downto 0)  := (others => '0');
      tlm_cptrk_i    : in  std_logic_vector(7 downto 0)  := (others => '0');
      -- M4036: el hueco mas largo entre dos escrituras consecutivas del u765 (ms) y cuantas
      -- veces se disparo el volcado automatico. El primero es el SUELO del plazo de espera:
      -- por debajo de el, el automatico salta a mitad de una operacion del CPC.
      tlm_gapmax_i   : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_fires_i    : in  std_logic_vector(7 downto 0)  := (others => '0');
      tlm_blk_i      : in  std_logic_vector(7 downto 0)  := (others => '0');
      -- M4038: por que se cerro la puerta de escritura (ver floppy_write)
      tlm_abort_i    : in  std_logic_vector(7 downto 0)  := (others => '0');
      tlm_idxend_i   : in  std_logic_vector(7 downto 0)  := (others => '0');
      tlm_stopst_i   : in  std_logic_vector(7 downto 0)  := (others => '0');
      tlm_wgmax_i    : in  std_logic_vector(31 downto 0) := (others => '0');
      -- M4039: indices vistos con WGATE abierto, y los que la ventana ciega ha rechazado
      tlm_idxwr_i    : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_blind_i    : in  std_logic_vector(15 downto 0) := (others => '0');
      -- M4052: rechazos por no ver el indice = no habia disquete dentro. Ocupa el byte 11 del
      -- bloque global, que estaba reservado a cero desde M4019.
      tlm_noidx_i    : in  std_logic_vector(7 downto 0) := (others => '0');
      -- M4058: la base de tiempo rotacional con la que se tomo ESTE volcado. Sin esto, un .dsk
      -- guardado no dice a que velocidad giraba el disco emulado, y el experimento consiste
      -- precisamente en cambiarla.
      tlm_cycles_i   : in  std_logic_vector(15 downto 0) := x"0FA0";

      -- CPC4MEGA65 M5001: LA MASCARA DE PETICION POR CAMBIO DE PISTA (fase 0 del Milestone 5).
      --
      -- Son cinco registros nuevos en 0x78..0x80 del bloque global, y este modulo se toca SOLO
      -- para publicarlos: la logica entera vive en main.vhd (mask_proc). Se documenta aqui
      -- porque el mapa de telemetria es un contrato versionado -la version sube a 0x09- y quien
      -- lea un volcado antiguo tiene que poder saber que estos bytes no existian.
      --
      -- QUE MIDE CADA UNO:
      --   tlm_trkchg  cambios de pista vistos por la mascara. Es la cuenta de vueltas de disco
      --               que costaria la lectura bajo demanda de M5, y ademas es el UNICO
      --               instrumento que ve a los trackloaders: el analisis del directorio CP/M
      --               dice que Prince de Perse toca 1 pista, y ocupa el disco entero.
      --   tlm_maskms  milisegundos totales retenidos. Contra el cronometro dice si el
      --               instrumento esta actuando de verdad (leccion de M4023: "identico" es
      --               tambien la firma de "no se aplico ningun cambio").
      --   tlm_maskmx  la retencion mas larga, en ms.
      --   tlm_lbabad  traducciones LBA->pista que no convergieron. TIENE QUE SER 0; si no lo
      --               es, la traduccion esta mal y no hay que creerse nada de lo demas.
      --   tlm_dlycfg  el retardo configurado en ESTE volcado. No es opcional: sin el, dentro de
      --               un mes un .dsk de esta tanda es indistinguible de uno normal. Mismo
      --               criterio que tlm_cycles_i de M4058.
      tlm_trkchg_i   : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_maskms_i   : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_maskmx_i   : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_lbabad_i   : in  std_logic_vector(15 downto 0) := (others => '0');
      tlm_dlycfg_i   : in  std_logic_vector(1 downto 0)  := "00";
      -- M5006 (mapa v0x0A), 0x81..0x86: contadores del relleno perezoso.
--   tlm_lzreq   pistas pedidas a la lectura fisica por la mascara
--   tlm_lzfail  pistas que NO quedaron cargadas (tope de tiempo o lectura incompleta)
--   tlm_lzmax   la espera mas larga de una peticion, en ms
tlm_lzreq_i    : in  std_logic_vector(15 downto 0) := (others => '0');
tlm_lzfail_i   : in  std_logic_vector(15 downto 0) := (others => '0');
tlm_lzmax_i    : in  std_logic_vector(15 downto 0) := (others => '0');
-- M5009b, 0x87..0x8A: eventos de "disquete cambiado" vistos por /DSKCHG, e invalidaciones
-- totales de ok_map. Diagnostico de la perdida de escrituras en modo live.
-- M5018: instantaneo y anillo de eventos del diagnostico (bytes 87..197 del bloque: 0x8B..0xF9; NO pasar de 0xFF: el 0x100 es la Track-Info de la pista 0).
tlm_ext_i      : in  std_logic_vector(967 downto 0) := (others => '0');
tlm_dchg_i     : in  std_logic_vector(15 downto 0) := (others => '0');
tlm_okclr_i    : in  std_logic_vector(15 downto 0) := (others => '0');
-- M5001: escribe SOLO el bloque de telemetria, sin recorrer el disco. Ver DS_IDLE.
      tlm_req_i      : in  std_logic := '0';

      -- CPC4MEGA65 M5005: ARRANQUE SIN BORRAR, para el modo una pista de M5.
      --
      -- start_i hace DOS cosas: borra el buffer entero (DS_CLEAR) y pone la maquina a
      -- trabajar. En modo una pista solo queremos la segunda, porque el resto de la imagen
      -- tiene que sobrevivir.
      --
      -- EL FALLO QUE ESTO ARREGLA: la fase 1 se construyo simplemente NO emitiendo start_i,
      -- y asi floppy_dsk se quedaba en DS_IDLE ignorando todos los bytes que le llegaban. La
      -- mecanica leia la pista -se oia- pero nadie recogia los datos, y el volcado salia con
      -- trk_written = 0 y el mapa vacio. Medido en hardware, build M5004.
      --
      -- Con one_start_i se entra directamente a DS_RUN: no se borra nada, no se reescribe la
      -- cabecera de disco, y NO se toca el nonce ni los contadores acumulados.
      one_start_i    : in  std_logic := '0';

      -- CPC4MEGA65 M5003: INVALIDAR EL MAPA DE PISTAS LEIDAS (invariante I6 del diseno).
      --
      -- Hasta ahora ok_map solo se borraba al empezar un recorrido completo (start_i), y eso
      -- bastaba porque el buffer se llenaba entero de una vez. Con la lectura por pistas de M5
      -- deja de bastar: hay operaciones que cambian el DISQUETE por fuera del u765 y dejan el
      -- buffer describiendo un disco que ya no existe.
      --
      -- El escenario, que sale de una observacion del usuario ("yo formateo con la M4 y me
      -- deja el disco formateado"): se leen unas pistas, se formatea el disquete desde el
      -- menu, el buffer sigue marcandolas presentes CON EL CONTENIDO ANTIGUO, el CPC escribe
      -- en una, y la reescritura por pistas RESTAURA datos viejos sobre un disco recien
      -- formateado. Hoy es inocuo; con relleno perezoso deja de serlo.
      --
      -- Lo dispara main.vhd en tres casos: cambio de disquete (/DSKCHG), fin de FORMAT WHOLE
      -- DISK y fin de COPY IMAGE TO DISK.
      ok_clr_i       : in  std_logic := '0';

      tlm_starts_i   : in  std_logic_vector(7 downto 0);
      tlm_refus_i    : in  std_logic_vector(7 downto 0);

      -- BUILD DE CONTROL C1: cuantos bytes de DATOS se han llegado a depositar en el buffer.
      -- Es el eslabon sin validar de toda la cadena: sabemos que la lectura MFM es exacta
      -- (el CRC de 512 bytes cuadra 9 veces por pista en 40 pistas) y sabemos que el firmware
      -- sirve los bloques DESDE el buffer (shell.asm:997, HANDLE_DRV_RD), pero nunca se ha
      -- comprobado que los bytes lleguen de uno a otro.
      --
      -- RESULTADO EN HARDWARE (C1, build M4012, 2026-09-13): codigo 5. Los bytes SI llegan al
      -- buffer y en cantidad, asi que el camino nucleo -> puerto B de la RAM de montaje queda
      -- validado. El 5 no era una anomalia: el recorrido hace siempre un minimo de dos vueltas
      -- por pista y floppy_mfm sacaba los datos en CADA decodificacion, o sea 2 x 40 x 9 x 512
      -- = 368.640. (La prediccion de "esperado 4" que se dio al usuario era incorrecta por no
      -- contar la relectura; el rango de la tabla si lo contemplaba.)
      --
      -- M4013: al escribir cada ranura UNA sola vez (ver floppy_mfm.vhd, campo 10) la cuenta
      -- baja a ~184.320 = 40 x 9 x 512. Ahora el codigo sirve de comprobacion del arreglo:
      --   1 = practicamente nada (<1.000)     -> no llega nada al buffer
      --   2 = 1.000 .. 50.000                 -> llega una fraccion
      --   3 = 50.000 .. 150.000               -> faltan sectores
      --   4 = 150.000 .. 250.000              -> ESPERADO a partir de M4013
      --   5 = mas de 250.000                  -> se sigue escribiendo por duplicado
      wr_code_o      : out std_logic_vector(4 downto 0);

      -- M4035: el mapa de pistas leidas enteras sale tambien FUERA del volcado, porque es el
      -- permiso de escritura de la reescritura por pistas: sin el no hay forma de negarse a
      -- regrabar una pista cuyo contenido verdadero no tenemos.
      ok_map_o       : out std_logic_vector(G_TRACKS - 1 downto 0)
   );
end floppy_dsk;

architecture beh of floppy_dsk is

   constant C_TRACK_SIZE : natural := 256 + G_SECTORS * G_SECSIZE;      -- 4864
   constant C_IMG_SIZE   : natural := 256 + G_TRACKS * C_TRACK_SIZE;    -- 194816

   -- CUIDADO CON "unsigned * natural" EN numeric_std. Esta definido como
   -- L * TO_UNSIGNED(R, L'LENGTH), o sea que el entero se convierte al ancho del OTRO operando.
   -- Aqui track_i son 7 bits, y TO_UNSIGNED(4864, 7) se desborda: 4864 mod 128 = 0, asi que
   -- "unsigned(track_i) * C_TRACK_SIZE" valia CERO para todas las pistas y las 40 se escribian
   -- unas encima de otras en la zona de la pista 0. El sintoma era un disco que se leia sin
   -- errores pero salia vacio: el directorio caia sobre datos sin usar, que en un disquete del
   -- CPC estan rellenos de 0xE5, justo el patron de "entrada de directorio libre".
   -- Por eso aqui se multiplica SIEMPRE por una constante con ancho explicito.
   constant C_TRKSZ_U    : unsigned(12 downto 0) := to_unsigned(C_TRACK_SIZE, 13);

   -- Cabecera del bloque de informacion de disco. Los 34 primeros bytes son la firma que
   -- identifica el fichero; el resto de la cabecera va a cero salvo los campos que se rellenan.
   type t_rom is array (natural range <>) of std_logic_vector(7 downto 0);
   constant C_DISK_SIG : t_rom(0 to 33) := (
      x"4D", x"56", x"20", x"2D", x"20", x"43", x"50", x"43",   -- "MV - CPC"
      x"45", x"4D", x"55", x"20", x"44", x"69", x"73", x"6B",   -- "EMU Disk"
      x"2D", x"46", x"69", x"6C", x"65", x"0D", x"0A", x"44",   -- "-File\r\nD"
      x"69", x"73", x"6B", x"2D", x"49", x"6E", x"66", x"6F",   -- "isk-Info"
      x"0D", x"0A");                                            -- "\r\n"

   constant C_TRACK_SIG : t_rom(0 to 11) := (
      x"54", x"72", x"61", x"63", x"6B", x"2D",                 -- "Track-"
      x"49", x"6E", x"66", x"6F", x"0D", x"0A");                -- "Info\r\n"

   -- DS_CLEAR borra la imagen entera a 0xE5 antes de empezar. Dos motivos:
   --   1. CORRECCION: el buffer viene con la imagen .dsk que el Shell cargo antes, y cualquier
   --      zona que no lleguemos a escribir conservaria ESOS datos. El resultado es una mezcla
   --      de dos discos, que es justo lo que se vio en hardware: entradas de directorio con
   --      nombres que no estaban en el disquete fisico y tamanos inflados.
   --   2. DIAGNOSTICO: 0xE5 es el relleno de formateo del CPC, o sea "espacio libre". Lo que no
   --      escribamos se ve como vacio en vez de como datos de otro disco, que es mucho mas
   --      facil de interpretar.
   -- Cuesta 194.816 ciclos = 3 ms. Nada al lado de los segundos que tarda leer el disco.
   type t_state is (DS_IDLE, DS_CLEAR, DS_DISKHDR, DS_RUN, DS_TRKHDR, DS_TLM);
   signal state     : t_state := DS_IDLE;

   -- M4019: telemetria. La leccion viene del core del Amiga (learning_cores/AExp-dev-hw-fdd):
   -- llevan un dispositivo de diagnostico de 29 KB con mapa de registros versionado y volcados
   -- de campo, y descubrieron que SIETE volcados que creian distintos eran en realidad DOS
   -- observaciones repetidas. De ahi el nonce y el tiempo de actividad: dos volcados nunca
   -- pueden confundirse en silencio. Nosotros veniamos contando destellos de un LED.
   constant C_MS_DIV  : natural := G_CLK_HZ / 1000;
   signal ms_div      : natural range 0 to C_MS_DIV - 1 := 0;
   signal uptime_ms   : unsigned(31 downto 0) := (others => '0');
   signal nonce       : unsigned(7 downto 0) := (others => '0');
   signal trk_written : unsigned(7 downto 0) := (others => '0');

    -- M4033: mapa de pistas LEIDAS BIEN en este recorrido (los 9 sectores).
    signal ok_map      : std_logic_vector(G_TRACKS - 1 downto 0) := (others => '0');
   signal fin_pend    : std_logic := '0';
   signal fin_d       : std_logic := '0';   -- finish_i es un NIVEL, no un pulso

   -- Valores latcheados al cerrar la pista: para cuando se escribe su cabecera, floppy_mfm
   -- ya puede haber arrancado la pista siguiente.
   signal t_seen      : std_logic_vector(31 downto 0) := (others => '0');
   signal t_revs      : std_logic_vector(3 downto 0)  := (others => '0');
   signal t_idcrc     : std_logic_vector(15 downto 0) := (others => '0');
   signal t_dtcrc     : std_logic_vector(15 downto 0) := (others => '0');
   signal t_track     : std_logic_vector(6 downto 0)  := (others => '0');

   constant C_TLM_SIG : t_rom(0 to 5) := (x"43", x"50", x"43", x"54", x"4C", x"4D");  -- "CPCTLM"

   signal hdr_idx   : unsigned(8 downto 0) := (others => '0');   -- 0..255 dentro de la cabecera
   signal trk_base  : unsigned(17 downto 0) := (others => '0');  -- inicio del bloque de la pista
   signal sect_cnt  : unsigned(4 downto 0) := (others => '0');

   -- Lista de identificadores de la pista en curso: C,H,R,N por ranura. Son 9 x 4 bytes = 36,
   -- asi que van en registros y no en memoria.
   type t_ids is array (0 to 8) of std_logic_vector(7 downto 0);
   signal id_c_arr, id_h_arr, id_r_arr, id_n_arr : t_ids := (others => (others => '0'));

   signal wr_count  : unsigned(19 downto 0) := (others => '0');
   signal clr_addr  : unsigned(17 downto 0) := (others => '0');
   signal addr_r    : unsigned(17 downto 0) := (others => '0');
   signal data_r    : std_logic_vector(7 downto 0) := (others => '0');
   signal we_r      : std_logic := '0';

begin

   buf_addr_o <= std_logic_vector(addr_r);
   buf_data_o <= data_r;
   buf_we_o   <= we_r;
   img_size_o <= std_logic_vector(to_unsigned(C_IMG_SIZE, 32));
   busy_o     <= '0' when state = DS_IDLE else '1';
   wr_code_o  <= "00001" when wr_count <   1000 else
                 "00010" when wr_count <  50000 else
                 "00011" when wr_count < 150000 else
                 "00100" when wr_count < 250000 else
                 "00101";
   ok_map_o   <= ok_map;   -- M4035

   -- M4019: reloj de milisegundos libre desde el arranque. Va aparte del FSM a proposito:
   -- tiene que seguir corriendo entre recorridos para que dos volcados nunca den la misma hora.
   uptime_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if ms_div = C_MS_DIV - 1 then
            ms_div    <= 0;
            uptime_ms <= uptime_ms + 1;
         else
            ms_div <= ms_div + 1;
         end if;
      end if;
   end process uptime_proc;

   main_proc : process (clk_i)
      -- M4057: 0 to 31, NO 0 to 15. sec_slot_i son CINCO bits y la asignacion ocurre ANTES de
      -- la guarda 'if slot < G_SECTORS', asi que el rango tiene que aguantar todo lo que quepa
      -- en el puerto, no solo lo que la guarda deja pasar.
      --
      -- Se podia violar YA ANTES de M4057: la ranura salia de 'R(3..0) - 1', y un sector con el
      -- nibble bajo a cero -el R=0x00 de Ocean Dynamite 4- daba -1, que en cinco bits es 31.
      --
      -- Es EXACTAMENTE el fallo que documenta el comentario de aqui abajo sobre 'fld' (M4029),
      -- en la misma declaracion y dos lineas mas abajo. Tercera vez en este fichero.
      variable slot : integer range 0 to 31;
      variable fld  : integer range 0 to 7;
      -- M4029: ERA 0 to 31 Y EL BLOQUE YA LLEGA A 35. Al desbordarse, los indices 32..35
      -- envolvian a 0..3 y devolvian las letras de "CPCTLM" en vez de los contadores:
      --   0x54 "formateos arrancados" leia 'C' = 67
      --   0x55 "rechazados"           leia 'P' = 80
      --   0x56/0x57 estado del u765   leian 'C','T' = 0x5443
      -- O sea que esos cuatro bytes eran BASURA en M4026..M4028, y de ahi el bit alto que no
      -- cuadraba. Los demas campos (hasta 0x53) si estaban dentro de rango y son validos.
      -- Leccion: un instrumento tambien necesita comprobarse, y aqui el aviso estaba delante
      -- (un bit declarado constante a cero salia a uno) y se tardo en tirar del hilo.
      -- M4040: 0 a 127, no a 63. El bloque global llega ya al indice 65 y los indices 64 y 65
      -- envolvian a 0 y 1, devolviendo las letras de "CPCTLM" (0x43 = 67, 0x50 = 80). Es
      -- EXACTAMENTE el desbordamiento de M4029, en el mismo fichero y con la misma variable,
      -- por ampliar la telemetria sin ensanchar el indice. Con 127 hay sitio para el doble.
      variable tix  : integer range 0 to 255;
   begin
      if rising_edge(clk_i) then
         we_r <= '0';

         -- M4019: el recorrido terminado puede llegar mientras se escribe la cabecera de la
         -- ultima pista, asi que se retiene hasta volver a DS_RUN. Por FLANCO: scan_done es
         -- un nivel que se queda alto, y por nivel reescribiriamos el bloque en bucle.
         fin_d <= finish_i;
         if finish_i = '1' and fin_d = '0' then
            fin_pend <= '1';
         end if;

         if rst_i = '1' then
            state   <= DS_IDLE;
            hdr_idx <= (others => '0');
         else
            -- M5003: la invalidacion va FUERA del case y antes que el, para que valga sea
            -- cual sea el estado. Si estuviera dentro de DS_IDLE, un /DSKCHG llegado a mitad
            -- de un recorrido se perderia - y ese es justo el momento en que mas importa.
            if ok_clr_i = '1' then
               ok_map <= (others => '0');
            end if;

            case state is

               when DS_IDLE =>
                  if start_i = '1' then
                     clr_addr    <= (others => '0');
                     wr_count    <= (others => '0');
                     nonce       <= nonce + 1;          -- M4019: cada recorrido, uno nuevo
                     trk_written <= (others => '0');
                     ok_map      <= (others => '0');   -- M4033
                     fin_pend    <= '0';
                     state       <= DS_CLEAR;
                  -- M5005: modo una pista. A DS_RUN directamente: ni DS_CLEAR (que borraria
                  -- la imagen) ni DS_DISKHDR (que reescribiria la cabecera de disco). Los
                  -- contadores NO se reinician: ok_map tiene que acumular las pistas que se
                  -- vayan leyendo, que es justo para lo que sirve.
                  elsif one_start_i = '1' then
                     fin_pend <= '0';
                     state    <= DS_RUN;
                  -- CPC4MEGA65 M5001: ESCRIBIR SOLO EL BLOQUE DE TELEMETRIA, SIN RECORRIDO.
                  --
                  -- Hasta ahora DS_TLM solo se alcanzaba al TERMINAR una lectura de las 40
                  -- pistas, asi que la telemetria solo salia del core si habia un disquete
                  -- fisico dentro y se leia entero. Para la fase 0 de M5 eso no vale: el
                  -- experimento se hace con una imagen de la SD y sin tocar la disquetera, y
                  -- los contadores de la mascara (main.vhd) se quedarian sin camino de salida.
                  --
                  -- Con tlm_req_i se escriben los 77 bytes del bloque global sobre la cabecera
                  -- del buffer y nada mas: no se borra la imagen (DS_CLEAR no corre), no se
                  -- toca ninguna pista y el nonce SI avanza, que es lo que permite distinguir
                  -- dos volcados seguidos.
                  --
                  -- CUIDADO: estampa 0x34..0x80 de la cabecera. En un .dsk "MV" estandar esa
                  -- zona no se usa, pero en un EDSK es la tabla de tamanos por pista y lo deja
                  -- inservible - es el dano 2 que M4031 documenta en main.vhd. Usar DSK
                  -- estandar y copias desechables.
                  elsif tlm_req_i = '1' then
                     nonce   <= nonce + 1;
                     hdr_idx <= (others => '0');
                     state   <= DS_TLM;
                  end if;

               when DS_CLEAR =>
                  addr_r <= clr_addr;
                  data_r <= x"E5";
                  we_r   <= '1';
                  if clr_addr = C_IMG_SIZE - 1 then
                     hdr_idx <= (others => '0');
                     state   <= DS_DISKHDR;
                  else
                     clr_addr <= clr_addr + 1;
                  end if;

               -- Bloque de informacion de disco: 256 bytes, uno por ciclo
               when DS_DISKHDR =>
                  addr_r <= resize(hdr_idx, 18);
                  we_r   <= '1';
                  if hdr_idx < 34 then
                     data_r <= C_DISK_SIG(to_integer(hdr_idx));
                  elsif hdr_idx = 16#30# then
                     data_r <= std_logic_vector(to_unsigned(G_TRACKS, 8));
                  elsif hdr_idx = 16#31# then
                     data_r <= x"01";                                    -- una cara
                  elsif hdr_idx = 16#33# then
                     -- Tamano de pista en unidades de 256 bytes: 4864 / 256 = 19
                     data_r <= std_logic_vector(to_unsigned(C_TRACK_SIZE / 256, 8));
                  else
                     data_r <= x"00";
                  end if;

                  if hdr_idx = 255 then
                     state <= DS_RUN;
                  else
                     hdr_idx <= hdr_idx + 1;
                  end if;

               -- Mientras se lee una pista: cada byte de datos va directo a su sitio final, y
               -- se van apuntando los identificadores segun se confirman los sectores.
               when DS_RUN =>
                  if data_valid_i = '1' then
                     slot := to_integer(unsigned(sec_slot_i));
                     if slot < G_SECTORS then
                        -- base de la pista + 256 de su cabecera + ranura*512 + posicion
                        addr_r <= resize(
                           to_unsigned(512, 18) +
                           resize(unsigned(track_i) * C_TRKSZ_U, 18) +
                           to_unsigned(slot * G_SECSIZE, 18) +
                           unsigned(data_offset_i), 18);
                        data_r <= data_byte_i;
                        we_r   <= '1';
                        if wr_count /= 1048575 then
                           wr_count <= wr_count + 1;
                        end if;
                     end if;
                  end if;

                  if sec_ok_i = '1' then
                     slot := to_integer(unsigned(sec_slot_i));
                     if slot < G_SECTORS then
                        id_c_arr(slot) <= id_track_i;
                        id_h_arr(slot) <= id_side_i;
                        id_r_arr(slot) <= id_sector_i;
                        id_n_arr(slot) <= id_size_i;
                     end if;
                  end if;

                  if track_done_i = '1' then
                     trk_base <= resize(to_unsigned(256, 18) +
                                        resize(unsigned(done_track_i) * C_TRKSZ_U, 18), 18);
                     sect_cnt <= unsigned(sect_count_i);
                     -- M4019: latchear la telemetria AQUI. Cuando se escriba la cabecera,
                     -- floppy_mfm ya puede haber reiniciado sus contadores para la pista
                     -- siguiente, asi que leerlos alli daria ceros.
                     t_seen   <= tlm_seen_i;
                     t_revs   <= tlm_revs_i;
                     t_idcrc  <= tlm_idcrc_i;
                     t_dtcrc  <= tlm_dtcrc_i;
                     t_track  <= done_track_i;   -- M4021
                      -- M4033: pista completa = los G_SECTORS sectores con CRC bueno. Es el
                      -- permiso de escritura de la reescritura por pistas: una pista que no se
                      -- pudo leer entera no se puede reescribir, porque la imagen no tiene su
                      -- contenido verdadero y la grabariamos con huecos.
                      if unsigned(sect_count_i) = G_SECTORS and
                         unsigned(done_track_i) < G_TRACKS then
                         ok_map(to_integer(unsigned(done_track_i))) <= '1';
                      end if;
                     hdr_idx  <= (others => '0');
                     state    <= DS_TRKHDR;
                  elsif fin_pend = '1' then
                     -- M4019: recorrido terminado -> reescribir el bloque global
                     fin_pend <= '0';
                     hdr_idx  <= (others => '0');
                     state    <= DS_TLM;
                  -- M5007: en modo live floppy_dsk NUNCA vuelve a DS_IDLE (se queda en DS_RUN
                  -- esperando la pista siguiente), asi que tlm_req_i se perdia y el volcado
                  -- salia SIN bloque de telemetria (medido en hardware, M5006). Mismo
                  -- efecto que en DS_IDLE; DS_TLM acaba en DS_IDLE y la siguiente pista pedida
                  -- vuelve a DS_RUN con one_start_i.
                  elsif tlm_req_i = '1' then
                     nonce   <= nonce + 1;
                     hdr_idx <= (others => '0');
                     state   <= DS_TLM;
                  end if;

               -- Bloque de informacion de pista: 256 bytes. Se escribe al final porque hasta
               -- aqui no se sabe que sectores tiene la pista.
               when DS_TRKHDR =>
                  addr_r <= trk_base + resize(hdr_idx, 18);
                  we_r   <= '1';
                  if hdr_idx < 12 then
                     data_r <= C_TRACK_SIG(to_integer(hdr_idx));
                  elsif hdr_idx = 16#10# then
                     data_r <= "0" & t_track;                            -- M4021: la pista real
                  elsif hdr_idx = 16#11# then
                     data_r <= x"00";                                    -- cara 0
                  elsif hdr_idx = 16#14# then
                     data_r <= x"02";                                    -- N=2, sectores de 512
                  elsif hdr_idx = 16#15# then
                     data_r <= "000" & std_logic_vector(sect_cnt);
                  elsif hdr_idx = 16#16# then
                     data_r <= x"4E";                                    -- GAP#3, valor habitual
                  elsif hdr_idx = 16#17# then
                     data_r <= x"E5";                                    -- byte de relleno
                  elsif hdr_idx >= 16#18# and hdr_idx < 16#18# + G_SECTORS * 8 then
                     -- Lista de sectores: 8 bytes por sector (C,H,R,N,ST1,ST2,sin usar x2)
                     slot := to_integer(hdr_idx - 16#18#) / 8;
                     fld  := to_integer(hdr_idx - 16#18#) mod 8;
                     -- M4016: los bytes 6-7 llevan la LONGITUD REAL del sector, en little
                     -- endian. En un .DSK estandar no se usan (ahi la longitud sale de N), y
                     -- por eso estaban a cero - pero si la imagen que el usuario tiene
                     -- montada es un EDSK, u765 pone image_edsk=1 al montarla, ese flag NO se
                     -- recalcula al invalidar la cache de pista, y entonces la longitud sale
                     -- EXCLUSIVAMENTE de estos dos bytes (u765.sv:701 vs 722-724):
                     --    if (!image_edsk) sector_length <= 16'h80 << tinfo_data[2:0];
                     --    6: if (image_edsk) sector_length[7:0]  <= tinfo_data;
                     --       if (image_edsk) sector_length[15:8] <= tinfo_data;
                     -- Con ceros, todos los sectores median 0 -> "Read fail" tras reintentar,
                     -- que es exactamente lo que dio M4015 con un EDSK montado (Bruce Lee) y
                     -- no daba con una imagen estandar. Rellenarlos hace que nuestra cabecera
                     -- sea valida leida de las dos maneras, sin depender de que flag tenga
                     -- puesto el u765.
                     case fld is
                        when 0      => data_r <= id_c_arr(slot);
                        when 1      => data_r <= id_h_arr(slot);
                        when 2      => data_r <= id_r_arr(slot);
                        when 3      => data_r <= id_n_arr(slot);
                        when 6      => data_r <= std_logic_vector(to_unsigned(G_SECSIZE mod 256, 8));
                        when 7      => data_r <= std_logic_vector(to_unsigned(G_SECSIZE / 256, 8));
                        when others => data_r <= x"00";   -- ST1/ST2 a cero = sin errores
                     end case;

                  -- M4019: telemetria de esta pista, en 0x60..0x6B (libre: la lista de 9
                  -- sectores acaba en 0x5F). Todo little endian.
                  elsif hdr_idx >= 16#60# and hdr_idx <= 16#6B# then
                     tix := to_integer(hdr_idx - 16#60#);
                     case tix is
                        when 0      => data_r <= t_seen(7 downto 0);
                        when 1      => data_r <= t_seen(15 downto 8);
                        when 2      => data_r <= t_seen(23 downto 16);
                        when 3      => data_r <= t_seen(31 downto 24);
                        when 4      => data_r <= "0000" & t_revs;
                        when 5      => data_r <= "000" & std_logic_vector(sect_cnt);
                        when 6      => data_r <= t_idcrc(7 downto 0);
                        when 7      => data_r <= t_idcrc(15 downto 8);
                        when 8      => data_r <= t_dtcrc(7 downto 0);
                        when 9      => data_r <= t_dtcrc(15 downto 8);
                        when 10     => data_r <= "0" & t_track;
                        when others => data_r <= x"00";
                     end case;
                  else
                     data_r <= x"00";
                  end if;

                  if hdr_idx = 255 then
                     -- M4013: limpiar la lista de identificadores antes de la pista siguiente.
                     -- Si una pista da menos de 9 sectores, las ranuras que no se rellenen
                     -- conservarian los identificadores de la pista ANTERIOR y acabarian
                     -- escritos en su bloque de informacion como si fueran suyos. A 0x00 el
                     -- u765 ve un sector invalido, que es la verdad, en vez de uno plausible
                     -- pero de otra pista.
                     id_c_arr <= (others => (others => '0'));
                     id_h_arr <= (others => (others => '0'));
                     id_r_arr <= (others => (others => '0'));
                     id_n_arr    <= (others => (others => '0'));
                     trk_written <= trk_written + 1;     -- M4019
                     state       <= DS_RUN;
                  else
                     hdr_idx <= hdr_idx + 1;
                  end if;

               -- M4019: bloque global, reescrito sobre 0x34..0x47 de la cabecera de disco al
               -- terminar el recorrido. En un .DSK "MV" estandar esos bytes no se usan (la
               -- tabla de tamanos por pista de 0x34 en adelante es cosa del EDSK), asi que la
               -- imagen sigue siendo perfectamente valida.
               when DS_TLM =>
                  addr_r <= resize(to_unsigned(16#34#, 18) + resize(hdr_idx, 18), 18);
                  we_r   <= '1';
                  tix    := to_integer(hdr_idx);
                  case tix is
                     when 0 to 5 => data_r <= C_TLM_SIG(tix);          -- "CPCTLM"
                     when 6      => data_r <= x"0A";                   -- version del mapa (M5006)
                     when 7      => data_r <= std_logic_vector(nonce);
                     when 8      => data_r <= std_logic_vector(wr_count(7 downto 0));
                     when 9      => data_r <= std_logic_vector(wr_count(15 downto 8));
                     when 10     => data_r <= "0000" & std_logic_vector(wr_count(19 downto 16));
                     when 11     => data_r <= tlm_noidx_i;             -- M4052: sin disquete
                     when 12     => data_r <= std_logic_vector(trk_written);
                     when 13     => data_r <= "000" & tlm_badtrk_i;
                     when 14     => data_r <= tlm_flags_i;
                     when 15     => data_r <= "000" & tlm_poscode_i;
                     when 16     => data_r <= std_logic_vector(uptime_ms(7 downto 0));
                     when 17     => data_r <= std_logic_vector(uptime_ms(15 downto 8));
                     when 18     => data_r <= std_logic_vector(uptime_ms(23 downto 16));
                     when 19     => data_r <= std_logic_vector(uptime_ms(31 downto 24));
                     -- M4024: celdas emitidas por el DPLL. Cero con el DPLL encendido
                     -- significa que la opcion no llega al separador.
                     when 20     => data_r <= tlm_pllcells_i(7 downto 0);
                     when 21     => data_r <= tlm_pllcells_i(15 downto 8);
                     -- M4025: flancos espurios rechazados. Si sale 0, la hipotesis del
                     -- pulso espurio esta muerta.
                     when 22     => data_r <= tlm_runts_i(7 downto 0);
                     when 23     => data_r <= tlm_runts_i(15 downto 8);
                     -- M4026: formateo. 0x4C..0x53 los dos contadores de 32 bits.
                     when 24     => data_r <= tlm_wgate_i(7 downto 0);
                     when 25     => data_r <= tlm_wgate_i(15 downto 8);
                     when 26     => data_r <= tlm_wgate_i(23 downto 16);
                     when 27     => data_r <= tlm_wgate_i(31 downto 24);
                     when 28     => data_r <= tlm_wdata_i(7 downto 0);
                     when 29     => data_r <= tlm_wdata_i(15 downto 8);
                     when 30     => data_r <= tlm_wdata_i(23 downto 16);
                     when 31     => data_r <= tlm_wdata_i(31 downto 24);
                     when 32     => data_r <= tlm_starts_i;
                     when 33     => data_r <= tlm_refus_i;
                     -- M4028: estado del u765 en 0x56..0x57, fotografiado 3 s despues de
                     -- terminar el recorrido para que este ya asentado.
                     when 34     => data_r <= tlm_u765_i(7 downto 0);
                     when 35     => data_r <= tlm_u765_i(15 downto 8);
                      -- M4033, paso 1 de la reescritura por pistas: los dos mapas de 40 bits
                      -- que deciden que se podra regrabar y que no. SOLO SE MIDEN, aqui no se
                      -- escribe todavia ni un bit en el disquete.
                      --   0x58..0x5C  pistas ESCRITAS por el CPC desde la ultima lectura
                      --   0x5D..0x61  pistas LEIDAS ENTERAS en esa lectura
                      -- La interseccion de los dos es el conjunto regrabable; una pista sucia
                      -- que NO este en el segundo mapa hay que negarse a escribirla.
                      when 36     => data_r <= tlm_dirty_i( 7 downto  0);
                      when 37     => data_r <= tlm_dirty_i(15 downto  8);
                      when 38     => data_r <= tlm_dirty_i(23 downto 16);
                      when 39     => data_r <= tlm_dirty_i(31 downto 24);
                      when 40     => data_r <= tlm_dirty_i(39 downto 32);
                      when 41     => data_r <= ok_map( 7 downto  0);
                      when 42     => data_r <= ok_map(15 downto  8);
                      when 43     => data_r <= ok_map(23 downto 16);
                      when 44     => data_r <= ok_map(31 downto 24);
                      when 45     => data_r <= ok_map(39 downto 32);
                      -- M4034, 0x62..0x65
                      when 46     => data_r <= tlm_wredge_i(7 downto 0);
                      when 47     => data_r <= tlm_wredge_i(15 downto 8);
                      when 48     => data_r <= "0000" & tlm_cperr_i;
                      when 49     => data_r <= tlm_cptrk_i;
                      -- M4036, 0x66..0x69
                      when 50     => data_r <= tlm_gapmax_i(7 downto 0);
                      when 51     => data_r <= tlm_gapmax_i(15 downto 8);
                      when 52     => data_r <= tlm_fires_i;
                      when 53     => data_r <= tlm_blk_i;
                      -- M4038, 0x6A..0x71
                      when 54     => data_r <= tlm_abort_i;
                      when 55     => data_r <= tlm_idxend_i;
                      when 56     => data_r <= tlm_stopst_i;
                      when 57     => data_r <= x"00";
                      when 58     => data_r <= tlm_wgmax_i( 7 downto  0);
                      when 59     => data_r <= tlm_wgmax_i(15 downto  8);
                      when 60     => data_r <= tlm_wgmax_i(23 downto 16);
                      when 61     => data_r <= tlm_wgmax_i(31 downto 24);
                      -- M4039, 0x72..0x75
                      when 62     => data_r <= tlm_idxwr_i( 7 downto 0);
                      when 63     => data_r <= tlm_idxwr_i(15 downto 8);
                      when 64     => data_r <= tlm_blind_i( 7 downto 0);
                      when 65     => data_r <= tlm_blind_i(15 downto 8);
                     when 66     => data_r <= tlm_cycles_i( 7 downto 0);   -- M4058
                     when 67     => data_r <= tlm_cycles_i(15 downto 8);
                     -- M5001, 0x78..0x80: la mascara de peticion (ver los puertos arriba).
                     -- Un volcado con version de mapa < 0x09 NO tiene estos bytes.
                     when 68     => data_r <= tlm_trkchg_i( 7 downto 0);
                     when 69     => data_r <= tlm_trkchg_i(15 downto 8);
                     when 70     => data_r <= tlm_maskms_i( 7 downto 0);
                     when 71     => data_r <= tlm_maskms_i(15 downto 8);
                     when 72     => data_r <= tlm_maskmx_i( 7 downto 0);
                     when 73     => data_r <= tlm_maskmx_i(15 downto 8);
                     when 74     => data_r <= tlm_lbabad_i( 7 downto 0);
                     when 75     => data_r <= tlm_lbabad_i(15 downto 8);
                     when 76     => data_r <= "000000" & tlm_dlycfg_i;
                     -- M5006, 0x81..0x86
                     when 77     => data_r <= tlm_lzreq_i(7 downto 0);
                     when 78     => data_r <= tlm_lzreq_i(15 downto 8);
                     when 79     => data_r <= tlm_lzfail_i(7 downto 0);
                     when 80     => data_r <= tlm_lzfail_i(15 downto 8);
                     when 81     => data_r <= tlm_lzmax_i(7 downto 0);
                     when 82     => data_r <= tlm_lzmax_i(15 downto 8);
                     when 83     => data_r <= tlm_dchg_i(7 downto 0);     -- M5009b
                     when 84     => data_r <= tlm_dchg_i(15 downto 8);
                     when 85     => data_r <= tlm_okclr_i(7 downto 0);
                     when 86     => data_r <= tlm_okclr_i(15 downto 8);
                     when 87 to 197 =>
                        -- M5018: diagnostico en vivo (ver main.vhd, trace_proc)
                        data_r <= tlm_ext_i((tix - 87) * 8 + 7 downto (tix - 87) * 8);
                     when others => data_r <= x"00";
                  end case;

                  if hdr_idx = 197 then
                     -- M4024: volver a REPOSO, no a DS_RUN. Si no, una segunda lectura no
                     -- vuelve a pasar por DS_IDLE: no se limpia la imagen, no se renueva el
                     -- nonce y los contadores se acumulan. El volcado B de M4023 salio con
                     -- 80 pistas y el doble de bytes justo por esto.
                     state <= DS_IDLE;
                  else
                     hdr_idx <= hdr_idx + 1;
                  end if;

            end case;
         end if;
      end if;
   end process main_proc;

end architecture beh;
