---------------------------------------------------------------------------------------------------------
-- CPC4MEGA65 - Milestone 4, fase B2b-i: recorrido del disco entero
--
-- Encadena floppy_phys (mecanica) y floppy_mfm (lectura) para recorrer las 40 pistas de un disco
-- con formato CPC y comprobar que TODAS se leen igual de bien que la pista 0. Todavia no
-- escribe nada en el buffer de imagen ni sintetiza el .DSK: esto valida la ultima pieza de
-- hardware que quedaba sin probar, la busqueda de pista.
--
-- Por que 40 pistas: el formato DATA del CPC son 40 pistas de una cara. La disquetera de 3,5"
-- del MEGA65 es de 80, pero AMSDOS pide las pistas 0..39 y la disquetera da un paso por pulso,
-- asi que los datos ocupan las pistas fisicas 0..39 y la mitad interior queda sin usar. No hay
-- doble paso que compensar.
--
-- Criterio de exito: las 40 pistas dan el mismo numero de sectores que la pista 0.
---------------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity floppy_scan is
   generic (
      G_TRACKS    : natural := 40;
      G_CLK_HZ    : natural := 64000000   -- M5006: para el watchdog del modo live
   );
   port (
      clk_i          : in  std_logic;
      rst_i          : in  std_logic;

      enable_i       : in  std_logic;

      -- Hacia floppy_phys
      phys_ready_i   : in  std_logic;
      phys_error_i   : in  std_logic;
      seek_track_o   : out std_logic_vector(6 downto 0);
      seek_start_o   : out std_logic;

      -- Hacia floppy_mfm
      mfm_restart_o  : out std_logic;
      -- M4022: sectores esperados por pista (la referencia que fija la pista 0). Vale 0 hasta
      -- que la pista 0 termina, que es justo lo que floppy_mfm necesita para no aplicar el
      -- criterio nuevo en la pista que establece la referencia.
      mfm_expect_o   : out std_logic_vector(4 downto 0);

      -- M4027: MODO FORMATEO. El mismo recorrido de 40 pistas que ya esta probado (pos_code=1
      -- en todas), pero en vez de leer cada pista se dispara el formateador y se espera a que
      -- termine. Reaprovechar el secuenciador de lectura en vez de escribir uno nuevo: la
      -- busqueda de pista es justo la parte delicada y esta es la version validada.
      --
      -- fmt_start_o es un PULSO por pista, no un nivel: floppy_write se rearma al soltarlo.
      -- Un rechazo (disquete protegido) ABORTA el recorrido entero en vez de colgarlo.
      fmt_mode_i     : in  std_logic := '0';
      fmt_start_o    : out std_logic;
      fmt_done_i     : in  std_logic := '0';
      fmt_refused_i  : in  std_logic := '0';
      -- M4034: MODO COPIA. Es el modo formateo con dos anadidos, porque lo que cambia no es el
      -- recorrido sino de donde salen los bytes:
      --   fmt_hold_i  '1' = todavia no arranques el escritor en esta pista (el que copia esta
      --               leyendo del buffer la cabecera de pista del .dsk para saber que IDs
      --               escribir). Sin esto habria que duplicar el secuenciador solo para meter
      --               un paso de preparacion por pista.
      --   trk_last_i  ultima pista del recorrido. Un .dsk de CPC puede tener 42 pistas, no 40.
      fmt_hold_i     : in  std_logic := '0';
      -- M4035: '1' = en esta pista no hay nada que escribir. La cabeza se coloca igual (el
      -- recorrido lineal es la parte validada) pero no se arranca el escritor, asi que WGATE
      -- no se abre. Es lo que permite reescribir SOLO las pistas sucias sin tener que darle al
      -- secuenciador una lista de pistas.
      fmt_skip_i     : in  std_logic := '0';
      trk_last_i     : in  std_logic_vector(6 downto 0) := std_logic_vector(to_unsigned(G_TRACKS - 1, 7));
      -- CPC4MEGA65 M4052: '1' = se han visto pulsos de indice hace poco, o sea HAY DISQUETE
      -- DENTRO y girando. Lo mide floppy_phys y hasta ahora solo servia para el color del LED.
      --
      -- Sin el, la unidad vacia era un cuelgue en los cuatro modos: nada de lo que mueve a
      -- floppy_mfm ni a floppy_write ocurre sin indice, asi que no habia mfm_done ni fmt_done,
      -- no habia scan_done, y por tanto tampoco el bit de estado que desde M4045 desmarca la
      -- opcion del menu. El motor se quedaba girando hasta que el usuario lo desmarcaba a mano.
      --
      -- El recalibrado no lo detecta: el sensor de pista 0 es mecanico y responde con la unidad
      -- vacia igual que llena, asi que phys_ready_i sube sin disquete.
      --
      -- Se mira DESPUES de phys_ready_i a proposito: hasta que el motor no ha arrancado no hay
      -- indices que ver y la respuesta seria que no hay disquete siempre.
      disk_in_i      : in  std_logic := '1';

      -- CPC4MEGA65 M5003: MODO UNA PISTA (fase 1 del Milestone 5).
      --
      -- Lee UNA pista concreta y termina, en vez de recorrer las 40. Es el ladrillo del
      -- relleno perezoso: cuando el u765 pida una pista que no este en el buffer, se leera
      -- asi y solo esa.
      --
      -- Reaprovecha el recorrido entero -recalibrado, busqueda, lectura, evaluacion- porque
      -- es la parte validada en hardware. Lo unico que cambia: se empieza en la pista pedida
      -- en vez de en la 0, y al terminarla se va a SC_DONE en lugar de avanzar.
      --
      -- NO EMITE dsk_start_o, Y ESO ES LO IMPORTANTE. Ese pulso hace que floppy_dsk borre el
      -- buffer entero a 0xE5 (DS_CLEAR), que es justo lo contrario de lo que queremos aqui:
      -- el resto de la imagen tiene que sobrevivir intacto. Asi el camino del recorrido
      -- completo se queda EXACTAMENTE como estaba - sin mover el borrado de sitio, que era el
      -- cambio con mas posibilidades de romper lo que ya funciona.
      one_trk_i      : in  std_logic := '0';                   -- '1' = modo una pista
      one_num_i      : in  std_logic_vector(6 downto 0) := (others => '0');

      -- CPC4MEGA65 M5006: MODO LIVE (fases 2-3 del Milestone 5, relleno perezoso).
      --
      -- Al arrancar hace lo mismo que el recorrido entero pero SOLO con la pista 0 (borra la
      -- imagen, escribe la cabecera de disco, lee la 0) y se queda esperando en SC_LIVE_IDLE
      -- con lz_rdy_o = '1'. A partir de ahi, cada pulso lz_req_i (con lz_trk_i) lee ESA pista
      -- -busqueda incluida- y vuelve a esperar, avisando con lz_done_o.
      --
      -- Quien pide es la mascara de main.vhd, cuando el u765 solicita un bloque de una pista
      -- que el mapa ok_map dice que no esta en el buffer.
      --
      -- Un watchdog (1,2 s) devuelve el secuenciador al reposo si una lectura no termina
      -- (disquete sacado, motor parado): sin el, un solo fallo dejaria el modo muerto para
      -- siempre. En ese caso NO se emite lz_done_o; la mascara lo ve por su propio tope.
      live_i         : in  std_logic := '0';
      -- M5007: '0' = floppy_phys tiene el motor PARADO (modo live, sin actividad). Al volver a
      -- encenderse recalibra a la pista 0, asi que hd_pos tiene que volver a 0 con el.
      phys_on_i      : in  std_logic := '1';
      -- M5008: '1' = reanudar el modo live tras una reescritura: NO borrar la imagen ni releer
      -- la pista 0, y quedarse esperando peticiones con la cabeza donde la dejo el recorrido.
      resume_i       : in  std_logic := '0';
      -- M5017: '1' (un pulso) = /DSKCHG ha detectado un cambio de disquete. Hay que DAR UN
      -- PASO de cabeza para que la linea se borre (ver cold_pend); si no, queda en "cambiado"
      -- para siempre, deja de haber flancos y el cambio siguiente ya no se detecta.
      dance_req_i    : in  std_logic := '0';
      lz_req_i      : in  std_logic := '0';
      lz_trk_i       : in  std_logic_vector(6 downto 0) := (others => '0');
      lz_rdy_o       : out std_logic;
      -- M5018: ACUSE de peticion. Pulso de un ciclo cuando SC_LIVE_IDLE acepta un lz_req_i. Sin el,
      -- una peticion que llegara en el MISMO ciclo en que el secuenciador arranca un baile se
      -- perdia sin que nadie lo supiera (la mascara esperaba 3,5 s). La mascara reintenta si no
      -- ve el acuse.
      lz_acc_o       : out std_logic;
      -- M5018: estado interno para el diagnostico (state, live_mode, one_mode, dance_only, cold_pend)
      dbg_o          : out std_logic_vector(7 downto 0);
      lz_done_o      : out std_logic;

      mfm_done_i     : in  std_logic;
      mfm_count_i    : in  std_logic_vector(4 downto 0);
      -- Numero de pista que viene ESCRITO en la cabecera de los sectores. Es la medida que
      -- dice si la cabeza esta donde creemos, independientemente de cuantos sectores se lean.
      mfm_id_track_i : in  std_logic_vector(7 downto 0);
      -- Numero de SECTOR leido. Distingue de que formato es la pista: el PC numera 1..9 y el
      -- CPC &C1..&C9. Es lo unico que separa "he formateado bien" de "no he escrito nada"
      -- cuando se formatea sobre un disco que ya tenia 9 sectores por pista.
      mfm_id_sector_i : in std_logic_vector(7 downto 0);

      -- Resultado del recorrido
      scan_done_o    : out std_logic;
      -- M4053: '1' = el recorrido termino porque la unidad estaba VACIA. Sin esto el final por
      -- unidad vacia es indistinguible de un final correcto: cero pistas malas, cero rechazos,
      -- o sea LED VERDE diciendo que todo ha ido bien cuando no se ha leido nada.
      no_disk_o      : out std_logic;
      -- Pistas cuyo recuento NO coincide con el de la pista 0. Cero = disco entero legible.
      bad_tracks_o   : out std_logic_vector(4 downto 0);
      -- Sectores por pista observados en la pista 0, que es la referencia
      sect_ref_o     : out std_logic_vector(4 downto 0);
      cur_track_o    : out std_logic_vector(6 downto 0);
      -- Hacia floppy_dsk: arranque de imagen nueva y fin de cada pista
      dsk_start_o    : out std_logic;
      -- M5005: arranque en modo una pista. Pone a floppy_dsk a trabajar SIN borrar la imagen.
      -- Sin este pulso se quedaba en DS_IDLE y descartaba los bytes de la pista leida: la
      -- mecanica sonaba y el volcado salia con el mapa vacio (medido en hardware, M5004).
      dsk_one_start_o : out std_logic;
      track_done_o   : out std_logic;
      -- M4021: la pista que ACABA de terminar, registrada junto con track_done_o.
      -- No vale usar track_o para esto: track_done_o esta registrado, asi que cuando el pulso
      -- llega a floppy_dsk la cuenta de pista YA se ha incrementado en el mismo flanco. El
      -- resultado era que cada cabecera de pista se escribia en la ranura de la SIGUIENTE, la
      -- pista 0 se quedaba sin cabecera y la de la 39 caia fuera de la imagen. Encontrado con
      -- el volcado de telemetria de M4020, no razonando.
      done_track_o   : out std_logic_vector(6 downto 0);
      -- Diagnostico de posicionamiento, pensado para contarse de un vistazo en el LED:
      --   1 = la cabeza esta EXACTAMENTE donde se le pide (id_c = pista pedida)
      --   2 = se mueve el DOBLE de lo pedido (id_c = 2 x pista pedida)
      --   3 = ninguna de las dos, hay que mirarlo de otra forma
      pos_code_o     : out std_logic_vector(4 downto 0);
      -- '1' = los sectores leidos llevan numeracion del CPC (&Cx)
      id_is_cpc_o    : out std_logic
   );
end floppy_scan;

architecture beh of floppy_scan is

   -- SC_READ_ARM existe para cerrar una carrera real: mfm_restart_o se registra, asi que
   -- floppy_mfm no baja su done_o hasta el ciclo siguiente. Sin este estado intermedio,
   -- SC_READ veia el done_o de la pista ANTERIOR, todavia alto, y daba la pista por leida al
   -- instante con el recuento viejo. Aqui se espera a ver done_o bajo antes de esperarlo alto.
   type t_state is (SC_IDLE, SC_WAIT_READY, SC_READ_ARM, SC_READ, SC_EVAL, SC_SEEK, SC_DONE,
                    SC_FMT_ARM, SC_FMT,    -- M4027
                    SC_LIVE_IDLE);         -- M5006
   signal state      : t_state := SC_IDLE;

   -- M5006: modo live
   -- 3 s: con el motor parado la primera pista cuesta arranque (1 s) + recalibrado + busqueda +
   -- una vuelta, o sea ~1,7 s. Con 1,2 s (M5006) ese caso abortaba siempre.
   constant C_LZ_WD  : natural := (G_CLK_HZ / 5) * 15;
   signal live_mode  : std_logic := '0';
   signal lz_rdy_r   : std_logic := '0';
   signal lz_done_r  : std_logic := '0';
   signal hd_pos     : unsigned(6 downto 0) := (others => '0');   -- pista donde esta la cabeza
   signal lz_wd      : natural range 0 to C_LZ_WD := 0;
   signal resume_r   : std_logic := '0';   -- M5008
   signal lz_acc_r   : std_logic := '0';   -- M5018

   -- M5009b: "BAILE" DE LIMPIEZA DE /DSKCHG. La linea de cambio de disquete solo se borra con
   -- un paso de cabeza con disco dentro, y floppy_phys NO da ninguno al recalibrar si la cabeza
   -- ya esta en la pista 0. En una sesion live que solo toca la pista 0 (CAT + SAVE) la linea se
   -- quedaba en "cambiado" para siempre, y main.vhd la tomaba como un disquete nuevo en cada
   -- subida de ready: vaciaba ok_map Y dirty_map -la escritura pendiente se perdia en silencio-.
   -- Tras cada arranque de la mecanica se da un paso a la pista 1 y se vuelve a la 0. Si el
   -- disquete se cambio con la mecanica parada, el evento ya se disparo en ese arranque (correcto)
   -- y el baile lo deja borrado para las siguientes subidas.
   --   cph: 0 = nada, 1 = ir a la pista 1, 2 = volver a la 0
   signal cold_pend  : std_logic := '1';
   signal dance_pend : std_logic := '0';   -- M5017: baile pedido por un cambio de disquete
   signal dance_only : std_logic := '0';   -- M5017: el baile en curso NO es de una lectura de pista
   signal cph        : natural range 0 to 2 := 0;
   signal done_trk_r : unsigned(6 downto 0) := (others => '0');   -- M4021

   -- Banderas de posicionamiento: empiezan a '1' y solo se caen si alguna pista las contradice
   signal pos_exact  : std_logic := '1';
   signal pos_double : std_logic := '1';
   signal id_cpc_r   : std_logic := '0';

   signal track      : unsigned(6 downto 0) := (others => '0');
   signal sect_ref   : unsigned(4 downto 0) := (others => '0');
   signal bad_cnt    : unsigned(4 downto 0) := (others => '0');
   signal restart_r  : std_logic := '0';
   signal seek_r     : std_logic := '0';
   signal done_r     : std_logic := '0';
   signal dsk_strt_r : std_logic := '0';
   signal one_strt_r : std_logic := '0';   -- M5005: arranque sin borrar
   signal trk_done_r : std_logic := '0';
   signal fmt_strt_r : std_logic := '0';   -- M4027
   signal img_strtd  : std_logic := '0';   -- M4052: ya se aviso de imagen nueva en este recorrido
   signal nodisk_r   : std_logic := '0';   -- M4053
   -- M5003: modo una pista. one_mode se engancha al arrancar para que el recorrido no cambie
   -- de naturaleza a mitad si el menu se desmarca; one_pos recuerda que ya se hizo la busqueda
   -- inicial, porque a SC_WAIT_READY se vuelve por cada pista y sin el se buscaria en bucle.
   signal one_mode   : std_logic := '0';
   signal one_pos    : std_logic := '0';

begin

   seek_track_o  <= std_logic_vector(to_unsigned(1, 7)) when cph = 1 else
                    std_logic_vector(to_unsigned(0, 7)) when cph = 2 else
                    std_logic_vector(track);
   seek_start_o  <= seek_r;
   mfm_restart_o <= restart_r;
   mfm_expect_o  <= std_logic_vector(sect_ref);
   scan_done_o   <= done_r;
   no_disk_o     <= nodisk_r;
   bad_tracks_o  <= std_logic_vector(bad_cnt);
   sect_ref_o    <= std_logic_vector(sect_ref);
   cur_track_o   <= std_logic_vector(track);
   id_is_cpc_o   <= id_cpc_r;
   dsk_start_o   <= dsk_strt_r;
   dsk_one_start_o <= one_strt_r;   -- M5005
   lz_rdy_o      <= lz_rdy_r;       -- M5006
   lz_acc_o      <= lz_acc_r;       -- M5018
   dbg_o         <= cold_pend & dance_only & one_mode & live_mode &
                    std_logic_vector(to_unsigned(t_state'pos(state), 4));
   lz_done_o     <= lz_done_r;
   done_track_o  <= std_logic_vector(done_trk_r);
   track_done_o  <= trk_done_r;
   fmt_start_o   <= fmt_strt_r;
   pos_code_o    <= "00001" when pos_exact  = '1' else
                    "00010" when pos_double = '1' else
                    "00011";

   fsm_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         restart_r  <= '0';
         seek_r     <= '0';
         dsk_strt_r <= '0';
         one_strt_r <= '0';   -- M5005: pulso de un ciclo
         trk_done_r <= '0';
         fmt_strt_r <= '0';
         lz_done_r  <= '0';   -- M5006: pulso de un ciclo
         lz_acc_r   <= '0';   -- M5018: pulso de un ciclo

         if rst_i = '1' or enable_i = '0' then
            live_mode  <= '0';      -- M5006
            lz_rdy_r   <= '0';
            -- M5008: hd_pos YA NO se pone a 0 aqui. El recorrido de reescritura reinicia este
            -- secuenciador con la cabeza donde esta, y arrancar por la pista 0 sin saberlo
            -- escribiria una pista cualquiera (el fallo de M4C1). Solo vuelve a 0 cuando la
            -- mecanica se para (phys_on_i), que es cuando recalibra.
            lz_wd      <= 0;
            -- M5017: cada reinicio del secuenciador (reset del CPC, recorrido de escritura,
            -- formateo...) acaba con un baile, que deja /DSKCHG limpio. Tras un reset hard sin
            -- apagar la linea podia estar en "cambiado" y el cambio siguiente ya no se veia.
            cold_pend  <= '1';
            dance_pend <= '0';
            dance_only <= '0';
            state      <= SC_IDLE;
            track      <= (others => '0');
            sect_ref   <= (others => '0');
            bad_cnt    <= (others => '0');
            done_r     <= '0';
            pos_exact  <= '1';
            pos_double <= '1';
            id_cpc_r   <= '0';
            img_strtd  <= '0';      -- M4052
            nodisk_r   <= '0';      -- M4053
            one_mode   <= '0';      -- M5003
            one_pos    <= '0';
         else
            case state is

               when SC_IDLE =>
                  -- floppy_phys arranca solo con enable_i: aqui se espera a que recalibre.
                  bad_cnt    <= (others => '0');
                  img_strtd  <= '0';         -- M4052
                  nodisk_r   <= '0';         -- M4053
                  -- M5003: la pista de partida. En el recorrido completo es la 0, como
                  -- siempre; en modo una pista, la pedida.
                  one_mode   <= one_trk_i;
                  one_pos    <= '0';
                  live_mode  <= live_i;      -- M5006: la pista 0 de partida es la de siempre
                  resume_r   <= resume_i and live_i;   -- M5008
                  if one_trk_i = '1' then
                     track   <= unsigned(one_num_i);
                  else
                     track   <= (others => '0');
                  end if;
                  state      <= SC_WAIT_READY;

               when SC_WAIT_READY =>
                  if phys_error_i = '1' then
                     state <= SC_DONE;          -- la mecanica no responde, no hay nada que leer
                  elsif phys_ready_i = '1' then
                     if disk_in_i = '0' and live_mode = '1' and (dance_only = '1' or one_mode = '1') then
                        -- M5018: SIN DISQUETE EN MODO LIVE YA ARRANCADO (lo han sacado, o se pide
                        -- una pista con la unidad vacia). NO es el fin del modo: SC_DONE es una
                        -- trampa de la que no se sale sin reiniciar. Se espera a que vuelva un
                        -- disquete, y el watchdog (3 s) abandona la espera y devuelve el
                        -- secuenciador a reposo, con lo que la mascara suelta la peticion.
                        null;
                     elsif disk_in_i = '0' then
                        -- M4052: unidad vacia. Se termina el recorrido AQUI, sin haber tocado
                        -- nada, para que scan_done desmarque la opcion y pare el motor.
                        nodisk_r <= '1';      -- M4053
                        state <= SC_DONE;
                     elsif live_mode = '1' and (cold_pend = '1' or dance_only = '1' or cph /= 0) then
                        -- M5009b: baile de limpieza de /DSKCHG (ver cold_pend).
                        if cph = 0 then
                           cold_pend  <= '0';
                           dance_pend <= '0';
                           cph        <= 1;
                           seek_r    <= '1';
                           state     <= SC_SEEK;
                        elsif cph = 1 then
                           cph       <= 2;
                           seek_r    <= '1';
                           state     <= SC_SEEK;
                        else
                           cph       <= 0;      -- vuelve a estar en la 0; sigue el camino normal
                           hd_pos    <= (others => '0');
                           if dance_only = '1' then
                              -- M5017: era un baile suelto (cambio de disquete): a reposo.
                              dance_only <= '0';
                              lz_rdy_r   <= '1';
                              lz_wd      <= 0;
                              state      <= SC_LIVE_IDLE;
                           end if;
                        end if;
                     elsif live_mode = '1' and resume_r = '1' then
                        -- M5008: reanudar tras una reescritura. Ya hay imagen y la cabeza esta
                        -- donde dice hd_pos: directo a esperar peticiones.
                        resume_r <= '0';
                        lz_rdy_r <= '1';
                        lz_wd    <= 0;
                        state    <= SC_LIVE_IDLE;
                     elsif track /= hd_pos and (one_mode = '0' or live_mode = '1') then
                        -- M5006: la cabeza se sigue a mano (hd_pos); se coloca en la pista
                        -- pedida antes de leerla. Se anota ya, al lanzar la busqueda.
                        -- M5008: tambien al EMPEZAR un recorrido (one_mode = 0) si la cabeza
                        -- no esta en la pista 0, que pasa tras una reescritura en modo live.
                        hd_pos <= track;
                        seek_r <= '1';
                        state  <= SC_SEEK;
                     elsif one_mode = '1' and one_pos = '0' and track /= 0 then
                        -- M5003: el recalibrado deja la cabeza en la pista 0. Antes de leer
                        -- hay que colocarla en la pedida, y una sola vez: a SC_WAIT_READY se
                        -- vuelve desde SC_SEEK y sin el pestillo se buscaria en bucle.
                        one_pos <= '1';
                        seek_r  <= '1';
                        state   <= SC_SEEK;
                     elsif fmt_mode_i = '1' then
                        -- M4034: en modo copia, el que copia necesita leer del buffer la
                        -- cabecera de pista ANTES de que se abra WGATE. Mientras la tiene
                        -- sujeta no se arranca: la cabeza ya esta colocada, no corre prisa.
                        if fmt_skip_i = '1' then
                           state      <= SC_EVAL;   -- M4035: pasar de largo, sin escribir
                        elsif fmt_hold_i = '0' then
                           fmt_strt_r <= '1';      -- M4027: formatear ESTA pista
                           state      <= SC_FMT_ARM;
                        end if;
                     else
                        -- CPC4MEGA65 M4052: LA IMAGEN NO SE BORRA HASTA SABER QUE HAY DISQUETE.
                        --
                        -- Este pulso estaba en SC_IDLE, o sea ANTES de arrancar el motor. Y
                        -- start_i hace que floppy_dsk borre el buffer entero a 0xE5 (DS_CLEAR).
                        -- Resultado con la unidad vacia: se destruia la imagen del .dsk que el
                        -- usuario tuviera montado -la que esta viendo el CPC- y ENCIMA se colgaba
                        -- sin poder sustituirla por nada. Perdida de datos silenciosa.
                        --
                        -- Es la misma familia que el bug del volcado de M4044: no tocar lo que hay
                        -- hasta tener con que reemplazarlo.
                        --
                        -- El borrado son ~195.000 ciclos, 3 ms. La primera pista tarda 200 ms como
                        -- minimo en dar track_done, asi que hacerlo aqui llega de sobra.
                        --
                        -- El pestillo hace falta porque a SC_WAIT_READY se vuelve en CADA pista y
                        -- un segundo pulso borraria lo ya leido.
                        -- M5003/M5005: en modo una pista se usa el OTRO arranque. dsk_start_o
                        -- dispara DS_CLEAR (borrado del buffer a 0xE5) y aqui el resto de la
                        -- imagen tiene que sobrevivir; pero ALGUN arranque hace falta, o
                        -- floppy_dsk se queda en DS_IDLE y tira los bytes de la pista.
                        if img_strtd = '0' then
                           if one_mode = '0' then
                              dsk_strt_r <= '1';    -- imagen nueva: borrar y empezar
                           else
                              one_strt_r <= '1';    -- una pista: empezar sin borrar
                           end if;
                           img_strtd  <= '1';
                        end if;
                        restart_r <= '1';       -- empieza a contar esta pista
                        state     <= SC_READ_ARM;
                     end if;
                  end if;

               -- M4027: mismo patron que SC_READ_ARM y por el mismo motivo - hay que ver
               -- done_i BAJO antes de esperarlo alto, o se lee el resultado de la pista
               -- anterior y se da por formateada al instante.
               when SC_FMT_ARM =>
                  if fmt_refused_i = '1' then
                     state <= SC_DONE;          -- disquete protegido: no seguir
                  elsif fmt_done_i = '0' then
                     state <= SC_FMT;
                  end if;

               when SC_FMT =>
                  if fmt_refused_i = '1' then
                     state <= SC_DONE;
                  elsif fmt_done_i = '1' then
                     state <= SC_EVAL;
                  end if;

               when SC_READ_ARM =>
                  -- Ver el comentario del tipo t_state: hay que ver done_o BAJO antes de
                  -- ponerse a esperarlo alto, o se lee el resultado de la pista anterior.
                  if mfm_done_i = '0' then
                     state <= SC_READ;
                  end if;

               when SC_READ =>
                  if mfm_done_i = '1' then
                     state <= SC_EVAL;
                  end if;

               when SC_EVAL =>
                  -- Pista terminada: floppy_dsk escribe ahora su bloque de informacion, que ya
                  -- conoce la lista de sectores. OJO: tiene que usar done_track_o, NO track_o -
                  -- ver el comentario de ese puerto.
                  --
                  -- Lo que ponia aqui antes era FALSO y costo cinco builds: "track_i todavia
                  -- vale la pista actual en este ciclo (el incremento de abajo no surte efecto
                  -- hasta el siguiente)". Cierto dentro de ESTE proceso, pero trk_done_r
                  -- tambien esta registrado, asi que el consumidor ve las dos cosas a la vez -
                  -- el pulso Y la pista ya incrementada.
                  -- M4027: todo lo que sigue es evaluacion de LECTURA. En modo formateo no
                  -- hay recuento de sectores ni imagen que rellenar: solo se avanza de pista.
                  if fmt_mode_i = '0' then
                  trk_done_r <= '1';
                  done_trk_r <= track;      -- M4021: la pista que se acaba de leer

                  -- M5003: en modo una pista, ESA pista es su propia referencia. Sin esto,
                  -- leer la 7 suelta la contaria como pista mala: sect_ref valdria 0 (la
                  -- fija la pista 0, que aqui no se lee) y cualquier recuento distinto de 0
                  -- caeria en la rama de abajo.
                  -- M5006: en modo live la referencia la fija SIEMPRE la pista 0. Si cada
                  -- pista pedida la sobrescribiera, una de 8 sectores bajaria el listón de
                  -- la siguiente y floppy_mfm daria por buena una lectura a medias.
                  if track = 0 or (one_mode = '1' and live_mode = '0') then
                     -- La pista 0 fija la referencia de cuantos sectores tiene este disco
                     sect_ref <= unsigned(mfm_count_i);
                  elsif unsigned(mfm_count_i) /= sect_ref then
                     if bad_cnt /= "11111" then
                        bad_cnt <= bad_cnt + 1;
                     end if;
                  end if;

                  -- Diagnostico de posicionamiento: solo tiene sentido en pistas que se han
                  -- leido bien (si no hay sectores, id_c es el de la pista anterior) y a partir
                  -- de la 1 (en la 0 no se distingue N de 2N).
                  -- Numeracion &Cx = formato del CPC. Se mira en cualquier pista leida.
                  if unsigned(mfm_count_i) /= 0 and mfm_id_sector_i(7 downto 4) = "1100" then
                     id_cpc_r <= '1';
                  end if;

                  if track /= 0 and unsigned(mfm_count_i) = sect_ref and sect_ref /= 0 then
                     if unsigned(mfm_id_track_i) /= track then
                        pos_exact <= '0';
                     end if;
                     if unsigned(mfm_id_track_i) /= (track & '0') then
                        pos_double <= '0';
                     end if;
                  end if;
                  end if;     -- M4027: fin de la evaluacion de lectura

                  -- M5006: modo live. Ni se avanza ni se termina: se queda esperando la
                  -- siguiente peticion. La pista 0 de arranque (one_mode = 0) solo deja el
                  -- secuenciador listo; las pedidas ademas avisan con lz_done_o.
                  if live_mode = '1' then
                     if one_mode = '1' then
                        lz_done_r <= '1';
                     end if;
                     lz_rdy_r <= '1';
                     lz_wd    <= 0;
                     state    <= SC_LIVE_IDLE;
                  -- M5003: una pista y se acabo. No se avanza ni se busca.
                  elsif one_mode = '1' then
                     state <= SC_DONE;
                  elsif track >= unsigned(trk_last_i) then   -- M4034
                     state <= SC_DONE;
                  else
                     track  <= track + 1;
                     hd_pos <= track + 1;     -- M5008
                     seek_r <= '1';
                     state  <= SC_SEEK;
                  end if;

               when SC_SEEK =>
                  -- phys_ready_i baja en cuanto floppy_phys acepta la busqueda; se espera a que
                  -- vuelva a subir, que es cuando la cabeza esta colocada y asentada.
                  if phys_ready_i = '0' then
                     state <= SC_WAIT_READY;
                  end if;

               when SC_DONE =>
                  done_r <= '1';

               -- M5006: esperando una pista. Se toma la peticion, se pone la pista como
               -- destino y se vuelve al camino de lectura de siempre (SC_WAIT_READY), que
               -- coloca la cabeza si hace falta y lee.
               when SC_LIVE_IDLE =>
                  if lz_req_i = '1' then
                     lz_acc_r <= '1';        -- M5018: peticion aceptada
                     track    <= unsigned(lz_trk_i);
                     one_mode <= '1';
                     one_pos  <= '1';        -- inhabilita el posicionamiento de M5003
                     img_strtd <= '0';       -- => one_strt_r, que NO borra la imagen
                     lz_rdy_r <= '0';
                     lz_wd    <= 0;
                     state    <= SC_WAIT_READY;
                  -- M5017: un cambio de disquete pide un baile; se hace aqui, en reposo.
                  -- M5018: el baile ya NO lo dispara ningun evento (eso hacia un bucle si la linea
                  -- no se borraba). Solo cold_pend: UNA vez por arranque de la mecanica, para que
                  -- el muestreo en frio de /DSKCHG del proximo arranque parta de una linea limpia.
                  elsif (dance_pend = '1' or cold_pend = '1') and phys_on_i = '1' then
                     dance_only <= '1';
                     one_mode   <= '1';       -- para que corra el watchdog
                     lz_rdy_r   <= '0';
                     lz_wd      <= 0;
                     state      <= SC_WAIT_READY;
                  end if;

            end case;

            -- M5007: motor parado => al arrancar de nuevo la cabeza estara en la pista 0
            -- (M5008: ya no solo en reposo, y fuera del if de reset, mas abajo)

            -- M5006: watchdog. Solo corre en las pistas PEDIDAS (one_mode = 1) y fuera del
            -- reposo, de la evaluacion y del final. Si vence se vuelve al reposo sin
            -- lz_done_o: el modo sigue vivo para la siguiente peticion.
            if live_mode = '1' and one_mode = '1' and
               state /= SC_LIVE_IDLE and state /= SC_DONE and state /= SC_IDLE then
               if lz_wd = C_LZ_WD then
                  lz_wd      <= 0;
                  lz_rdy_r   <= '1';
                  dance_only <= '0';          -- M5017: abandonar el baile; el proximo
                  dance_pend <= '0';          -- arranque de la mecanica lo detecta de nuevo
                  cph        <= 0;
                  state      <= SC_LIVE_IDLE;
               else
                  lz_wd <= lz_wd + 1;
               end if;
            end if;
         end if;

         -- M5017: un cambio de disquete pide un baile (se hace en SC_LIVE_IDLE).
         if dance_req_i = '1' and live_mode = '1' then
            dance_pend <= '1';
         end if;

         -- M5008: con la mecanica parada la cabeza se recalibrara a la pista 0 al volver.
         -- Va al FINAL del proceso para ganar a cualquier otra asignacion de hd_pos.
         if phys_on_i = '0' then
            hd_pos    <= (others => '0');
            cold_pend <= '1';          -- M5009b: el proximo arranque necesita el baile
            cph       <= 0;
         end if;
      end if;
   end process fsm_proc;

end architecture beh;
