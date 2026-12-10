---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: LA MASCARA DE PETICIONES, extraida de main.vhd a su propia entidad.
--
-- POR QUE. Es la pieza donde viven los bloqueos: retiene y suelta las peticiones de bloque del
-- u765 segun el estado del secuenciador, de la mecanica y del mapa de pistas. Dentro de main.vhd no
-- se podia simular (instancia macros de Xilinx por todas partes), y cada fallo se descubria en
-- hardware, cuarenta minutos despues. Aqui no hay nada de Xilinx: sim/tb_live.vhd la ejecuta junto
-- con floppy_scan, floppy_phys y un modelo del u765 y comprueba que ninguna peticion se queda
-- retenida para siempre.
--
-- EL CODIGO ES EL MISMO que tenia mask_proc en M5017; solo cambia donde vive. Los comentarios de
-- cada salvaguarda (S1, S2, S3) y de cada estado siguen aqui.
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity req_mask is
   generic (
      G_CLK_HZ : natural := 64000000
   );
   port (
      clk_main_i          : in  std_logic;
      reset_hard_i        : in  std_logic;

      -- peticiones del u765 (niveles sostenidos hasta el acuse)
      u765_sd_rd          : in  std_logic_vector(1 downto 0);
      u765_sd_wr          : in  std_logic_vector(1 downto 0);
      u765_sd_lba         : in  std_logic_vector(31 downto 0);
      floppy_tgt_b_i      : in  std_logic;          -- unidad que es la disquetera fisica
      fdc_dly_i           : in  std_logic_vector(1 downto 0);

      -- estado del sistema
      live_run            : in  std_logic;          -- modo live activo y ya arrancado
      startup_i           : in  std_logic := '0';   -- M5021: el modo live esta ARRANCANDO
cut_i               : in  std_logic := '0';   -- M5022: tormenta de peticiones: no dejar pasar nada
      floppy_lz_rdy       : in  std_logic;          -- secuenciador libre
      floppy_lz_done      : in  std_logic;          -- pulso: pista cargada
      floppy_lz_acc       : in  std_logic;          -- pulso: el secuenciador acepto la peticion
      floppy_fmt_enable_i : in  std_logic;          -- formateo / copia / reescritura en curso
      floppy_ready        : in  std_logic;          -- mecanica lista
      ok_map              : in  std_logic_vector(39 downto 0);
      -- M5018: pulso = el disquete ha cambiado. Borra la memoria de "esta pista fallo": la que
      -- fallo con el disquete anterior (o con la unidad vacia) hay que volver a intentarla con
      -- el nuevo. Detectado con tb_live.vhd, escenario S11.
      swap_evt_i          : in  std_logic;

      -- peticiones ya filtradas, hacia el CDC
      msk_sd_rd_o         : out std_logic_vector(1 downto 0);
      msk_sd_wr_o         : out std_logic_vector(1 downto 0);

      -- peticion de pista al secuenciador
      lz_req_o            : out std_logic;
      lz_trk_o            : out std_logic_vector(6 downto 0);
      lz_cur_o            : out natural range 0 to 39;

      -- estado y telemetria
      req_o               : out std_logic;
      state_o             : out std_logic_vector(2 downto 0);
      busy_o              : out std_logic;          -- en MK_BUSY
      idle_o              : out std_logic;          -- en MK_IDLE
      tlm_trkchg_o        : out unsigned(15 downto 0);
      tlm_maskms_o        : out unsigned(15 downto 0);
      tlm_maskmx_o        : out unsigned(15 downto 0);
      tlm_lbabad_o        : out unsigned(15 downto 0);
      tlm_lzreq_o         : out unsigned(15 downto 0);
      tlm_lzfail_o        : out unsigned(15 downto 0);
      tlm_lzmax_o         : out unsigned(15 downto 0)
   );
end req_mask;

architecture beh of req_mask is
constant C_MK_TRKSZ  : natural := 4864;              -- 256 Track-Info + 9*512 datos
constant C_MK_BASE   : natural := 256;               -- cabecera de disco
constant C_MK_TRACKS : natural := 40;
constant C_MK_ITERS  : natural := 45;                -- S2: tope de la busqueda
-- Ultimo bloque que cae dentro de la imagen: (256 + 40*4864) / 512 = 380 (division entera).
-- Por encima de eso la peticion no pertenece a ninguna pista y se deja pasar sin tocar.
constant C_MK_MAXLBA : natural := (C_MK_BASE + C_MK_TRACKS * C_MK_TRKSZ) / 512;
-- Retardos, derivados del reloj para no depender de que sea 64 MHz
constant C_MK_D1     : natural := G_CLK_HZ / 10;     -- 100 ms
constant C_MK_D2     : natural := G_CLK_HZ / 5;      -- 200 ms
constant C_MK_D3     : natural := (G_CLK_HZ / 5) * 2;-- 400 ms
constant C_MK_MS     : natural := G_CLK_HZ / 1000;

-- OJO con los nombres: VHDL NO distingue mayusculas de minusculas, asi que un estado
-- llamado MK_HOLD y una senal llamada mk_hold son el MISMO identificador. El primer intento
-- los tenia asi y Vivado lo canto como "'mk_hold' is already declared in this region", y
-- despues como una cascada de "character '0' is not in type 't_mk_state'" - porque resolvia
-- la senal contra el literal del enumerado. De ahi el WAIT en vez de HOLD.
-- M5006: MK_LAZY espera a que la lectura fisica de la pista pedida termine; MK_SETTLE da 2 ms
-- a floppy_dsk para acabar de escribir la Track-Info de esa pista antes de soltar la peticion.
-- M5008: MK_BUSY = el secuenciador esta ocupado (reescritura en marcha, o reanudando tras ella)
-- y la pista pedida no esta cargada: se espera a que quede libre y se vuelve a MK_FIND.
type t_mk_state is (MK_IDLE, MK_FIND, MK_WAIT, MK_PASS, MK_LAZY, MK_SETTLE, MK_BUSY);
signal mk_state   : t_mk_state := MK_IDLE;


constant C_MK_LZTMO  : natural := (G_CLK_HZ / 2) * 7;   -- S3: tope de 3,5 s (arranque en frio ~1,7 s)
constant C_MK_SETTLE : natural := G_CLK_HZ / 500;       -- 2 ms
signal lz_req_r     : std_logic := '0';
signal lz_trk_r     : std_logic_vector(6 downto 0) := (others => '0');
signal lz_cur       : integer range 0 to C_MK_TRACKS - 1 := 0;
signal lz_acc_seen  : std_logic := '0';       -- M5018: el secuenciador acuso la peticion
signal pass_ok      : std_logic;              -- M5018: la peticion puede salir hacia el Shell
signal lz_fail_v    : std_logic := '0';       -- hay una pista que fallo...
signal lz_fail_trk  : integer range 0 to C_MK_TRACKS - 1 := 0;   -- ...y es esta: no reintentar en bucle


signal mk_req     : std_logic;                       -- hay peticion del u765
signal mk_byte    : unsigned(19 downto 0) := (others => '0');   -- LBA*512
signal mk_lo      : unsigned(19 downto 0) := to_unsigned(C_MK_BASE, 20);
signal mk_hi      : unsigned(19 downto 0) := to_unsigned(C_MK_BASE + C_MK_TRKSZ, 20);
signal mk_trk     : integer range 0 to C_MK_TRACKS - 1 := 0;
signal mk_last    : integer range 0 to C_MK_TRACKS - 1 := 0;
signal mk_seen    : std_logic := '0';                -- ya se sirvio alguna pista
signal mk_iter    : natural range 0 to C_MK_ITERS := 0;
signal mk_timer   : natural range 0 to (G_CLK_HZ / 2) * 7 := 0;   -- M5006: hasta C_MK_LZTMO
signal mk_hold    : std_logic := '0';                -- '1' = retener la peticion
signal mk_msdiv   : natural range 0 to C_MK_MS - 1 := 0;
signal mk_msnow   : unsigned(15 downto 0) := (others => '0');   -- ms de la retencion actual
-- Peticiones ya enmascaradas: son las que ven el CDC y el mux del volcado
signal msk_sd_rd  : std_logic_vector(1 downto 0);
signal msk_sd_wr  : std_logic_vector(1 downto 0);


-- internas (no se pueden releer los puertos de salida en VHDL-93)
signal tlm_trkchg : unsigned(15 downto 0) := (others => '0');   -- cambios de pista
signal tlm_maskms : unsigned(15 downto 0) := (others => '0');   -- ms totales retenidos
signal tlm_maskmx : unsigned(15 downto 0) := (others => '0');   -- la retencion mas larga
signal tlm_lbabad : unsigned(15 downto 0) := (others => '0');   -- S2: busquedas fallidas
signal tlm_lzreq  : unsigned(15 downto 0) := (others => '0');
signal tlm_lzfail : unsigned(15 downto 0) := (others => '0');
signal tlm_lzmax  : unsigned(15 downto 0) := (others => '0');

begin

   msk_sd_rd_o  <= msk_sd_rd;
   msk_sd_wr_o  <= msk_sd_wr;
   lz_req_o     <= lz_req_r;
   lz_trk_o     <= lz_trk_r;
   lz_cur_o     <= lz_cur;
   req_o        <= mk_req;
   state_o      <= std_logic_vector(to_unsigned(t_mk_state'pos(mk_state), 3));
   busy_o       <= '1' when mk_state = MK_BUSY else '0';
   idle_o       <= '1' when mk_state = MK_IDLE else '0';
   tlm_trkchg_o <= tlm_trkchg;
   tlm_maskms_o <= tlm_maskms;
   tlm_maskmx_o <= tlm_maskmx;
   tlm_lbabad_o <= tlm_lbabad;
   tlm_lzreq_o  <= tlm_lzreq;
   tlm_lzfail_o <= tlm_lzfail;
   tlm_lzmax_o  <= tlm_lzmax;
   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M5001: la mascara. Ver el bloque de declaraciones para el porque de cada cosa.
   ----------------------------------------------------------------------------------------------

   -- Peticion viva del u765. Es un NIVEL sostenido hasta el acuse, no un pulso, y de eso
   -- depende que retenerla sea seguro.
   mk_req <= '1' when (u765_sd_rd /= "00" or u765_sd_wr /= "00") else '0';

   -- Con mk_hold = '0' estas dos son copias exactas de las del u765: con el retardo apagado
   -- la build es indistinguible de la v1.0.
   -- M5018: BLOQUEADA POR DEFECTO, SIN GLITCH. Hasta M5017 esto era "00 cuando mk_hold = '1'", con
   -- mk_hold REGISTRADO: desde que el u765 levantaba la peticion hasta que mk_hold subia pasaban 1-2
   -- ciclos en los que la peticion llegaba entera al CDC (un xpm_cdc_array_single plano), y un
   -- pulso de 15-30 ns SI puede ser capturado por el reloj de QNICE (50 MHz). Si vdrives lo toma
   -- por una peticion, sirve el bloque desde el buffer ANTES de que la pista este cargada y acusa:
   -- el u765 lee datos viejos o vacios. Lo vio tb_mask.vhd (VIGILANCIA: peticion liberada y
   -- retirada antes del acuse), no el hardware, que solo lo hacia de vez en cuando.
   --
   -- Ahora la peticion solo pasa en MK_PASS, y fuera de MK_PASS esta bloqueada de forma
   -- COMBINACIONAL desde el primer ciclo. Si no hay nada que retener (modo live apagado y sin
   -- retardo de prueba) pasa siempre, como antes.
   pass_ok   <= '1' when (cut_i = '0' and
                       (mk_state = MK_PASS or (live_run = '0' and startup_i = '0' and fdc_dly_i = "00"))) else '0';
   msk_sd_rd <= u765_sd_rd when pass_ok = '1' else "00";
   msk_sd_wr <= u765_sd_wr when pass_ok = '1' else "00";

   mask_proc : process (clk_main_i)
      variable v_lba : unsigned(31 downto 0);
      variable v_tgt : integer range 0 to C_MK_TRACKS - 1;   -- M5006
      variable v_hit : std_logic;                            -- M5006
   begin
      if rising_edge(clk_main_i) then
         lz_req_r <= '0';        -- M5006: pulso de un ciclo
         if swap_evt_i = '1' then
            lz_fail_v <= '0';    -- M5018
         end if;
         if reset_hard_i = '1' then
            lz_fail_v  <= '0';
            tlm_lzreq  <= (others => '0');
            tlm_lzfail <= (others => '0');
            tlm_lzmax  <= (others => '0');
            mk_state   <= MK_IDLE;
            mk_hold    <= '0';
            mk_trk     <= 0;
            mk_last    <= 0;
            mk_seen    <= '0';
            mk_lo      <= to_unsigned(C_MK_BASE, 20);
            mk_hi      <= to_unsigned(C_MK_BASE + C_MK_TRKSZ, 20);
            mk_iter    <= 0;
            mk_timer   <= 0;
            mk_msdiv   <= 0;
            mk_msnow   <= (others => '0');
            tlm_trkchg <= (others => '0');
            tlm_maskms <= (others => '0');
            tlm_maskmx <= (others => '0');
            tlm_lbabad <= (others => '0');
         else
            -- Base de milisegundos para la telemetria. Solo cuenta mientras se retiene.
            if mk_msdiv = C_MK_MS - 1 then
               mk_msdiv <= 0;
               if mk_hold = '1' then
                  if mk_msnow /= x"FFFF" then
                     mk_msnow <= mk_msnow + 1;
                  end if;
                  if tlm_maskms /= x"FFFF" then
                     tlm_maskms <= tlm_maskms + 1;
                  end if;
               end if;
            else
               mk_msdiv <= mk_msdiv + 1;
            end if;

            case mk_state is

               when MK_IDLE =>
                  mk_hold <= '0';
                  if mk_req = '1' then
                     v_lba := unsigned(u765_sd_lba);
                     -- S1: el LBA 0 pasa siempre (escaneo de montaje + Track-Info de la
                     -- pista 0 comparten ese bloque).
                     --
                     -- M5003 - ARREGLO DE LA FASE 0: la traduccion se hace SIEMPRE, tambien
                     -- con el retardo apagado. Antes se cortocircuitaba aqui con
                     -- "fdc_dly_i = 00", asi que tlm_trkchg salia 0 en la prueba de control
                     -- y nos quedamos justo sin la medida mas limpia: cuantas pistas toca un
                     -- juego SIN perturbarlo. Lo que sigue condicionado al retardo es la
                     -- RETENCION, no el conteo.
                     -- M5011: el LBA 0 sigue pasando SIEMPRE salvo en un caso: modo live ya
                     -- arrancado y la pista 0 NO cargada. Pasa a tras un Format, que vacia
                     -- ok_map: el LBA 0 lleva la Track-Info de la pista 0, y servirla del buffer
                     -- seria darle al u765 los sectores del disco ANTERIOR (error de lectura
                     -- en el primer CAT, medido en hardware con M5010). Se trata como un
                     -- bloque de la pista 0 (byte 256 = su Track-Info).
                     -- M5018: EN MODO LIVE EL LBA 0 NO PASA NUNCA SIN MIRAR. Lleva la Track-Info de
                     -- la pista 0, y antes pasaba directo si ok_map(0) = 1. Tras un cambio de
                     -- disquete EN FRIO (mecanica parada, cambio aun sin detectar) el u765 pide ese
                     -- bloque nada mas encenderse el motor -su recarga automatica de Track-Info- y
                     -- se le servia la del disquete ANTERIOR: sus IDs de sector viejos, y el CAT
                     -- salia con basura. Lo encontro el detector de tb_live.vhd ("se sirvio el LBA 0
                     -- con datos de OTRO disquete"). Ahora se trata como un bloque de la pista 0 y
                     -- le valen las mismas esperas que a cualquier otro (mecanica parada, pista sin
                     -- cargar, escritura en curso). Con live apagado sigue pasando siempre: es el
                     -- escaneo de montaje y sin live no hay nada que retener.
                     if v_lba = 0 and (live_run = '1' or startup_i = '1') then
                        mk_byte  <= to_unsigned(C_MK_BASE, 20);
                        mk_iter  <= 0;
                        mk_hold  <= '1';
                        mk_state <= MK_FIND;
                     elsif v_lba = 0 or v_lba > to_unsigned(C_MK_MAXLBA, 32) then
                        mk_state <= MK_PASS;
                     else
                        -- byte = LBA * 512. Con LBA <= 380 el producto cabe de sobra en 20
                        -- bits (194.560). Se hace con shift_left sobre un unsigned ya
                        -- redimensionado, no concatenando un literal de cadena: "u & 000..0"
                        -- es ambiguo en VHDL y el analizador puede resolverlo como string.
                        mk_byte  <= shift_left(resize(v_lba(10 downto 0), 20), 9);
                        mk_iter  <= 0;
                        -- Con el retardo apagado NO se retiene ni durante la busqueda, para
                        -- que "OFF = identico a la v1.0" sea literal y no aproximado.
                        -- M5006: en modo live tambien se retiene durante la busqueda.
                        if fdc_dly_i /= "00" or live_run = '1' or startup_i = '1' then
                           mk_hold <= '1';      -- retener mientras se decide (<= 45 ciclos)
                        end if;
                        mk_state <= MK_FIND;
                     end if;
                  end if;

               -- Busqueda incremental de la pista, sin divisores
               when MK_FIND =>
                  if mk_iter = C_MK_ITERS then
                     -- S2: no converge. Soltar y contarlo; nunca colgar la maquina.
                     if tlm_lbabad /= x"FFFF" then
                        tlm_lbabad <= tlm_lbabad + 1;
                     end if;
                     mk_hold  <= '0';
                     mk_state <= MK_PASS;
                  elsif mk_byte < mk_lo then
                     if mk_trk = 0 then
                        if tlm_lbabad /= x"FFFF" then
                           tlm_lbabad <= tlm_lbabad + 1;
                        end if;
                        mk_hold  <= '0';
                        mk_state <= MK_PASS;
                     else
                        mk_trk  <= mk_trk - 1;
                        mk_lo   <= mk_lo - C_MK_TRKSZ;
                        mk_hi   <= mk_hi - C_MK_TRKSZ;
                        mk_iter <= mk_iter + 1;
                     end if;
                  elsif mk_byte >= mk_hi then
                     if mk_trk = C_MK_TRACKS - 1 then
                        if tlm_lbabad /= x"FFFF" then
                           tlm_lbabad <= tlm_lbabad + 1;
                        end if;
                        mk_hold  <= '0';
                        mk_state <= MK_PASS;
                     else
                        mk_trk  <= mk_trk + 1;
                        mk_lo   <= mk_lo + C_MK_TRKSZ;
                        mk_hi   <= mk_hi + C_MK_TRKSZ;
                        mk_iter <= mk_iter + 1;
                     end if;
                  else
                     -- M5006: pista destino (ver el comentario de C_MK_LZTMO) y si la
                     -- peticion es de la unidad que es destino de la disquetera fisica.
                     if mk_byte + 512 > mk_hi and mk_trk < C_MK_TRACKS - 1 then
                        v_tgt := mk_trk + 1;
                     else
                        v_tgt := mk_trk;
                     end if;
                     if floppy_tgt_b_i = '0' then
                        v_hit := u765_sd_rd(0) or u765_sd_wr(0);
                     else
                        v_hit := u765_sd_rd(1) or u765_sd_wr(1);
                     end if;

                     -- M5021: EL MODO LIVE ESTA ARRANCANDO. El buffer de esa unidad se esta borrando y
                     -- rellenando (cabecera, pista 0): servir de el es darle al u765 basura. Pasaba al
                     -- elegir la disquetera como A e intentar un CAT enseguida (medido en hardware,
                     -- M5020): las peticiones se colaban durante los 2-3 s del arranque. Se retienen
                     -- hasta que el arranque acaba; el tope de 3,5 s sigue valiendo.
                     if v_hit = '1' and (startup_i = '1' or live_run = '1') and
                        (startup_i = '1' or
                        (((floppy_lz_rdy = '0' or floppy_fmt_enable_i = '1') and
                          ok_map(v_tgt) = '0' and
                          not (lz_fail_v = '1' and lz_fail_trk = v_tgt)) or
                         -- M5015: MECANICA PARADA. Con el motor parado no se puede saber si
                         -- han cambiado el disquete: /DSKCHG solo se lee con la unidad
                         -- seleccionada y girando. Servir del buffer seria dar el directorio
                         -- del disquete ANTERIOR. Se retiene la peticion hasta que la mecanica
                         -- arranca y se ha evaluado /DSKCHG (si cambio, ok_map se vacia y se
                         -- pide un montaje), y entonces se repite la busqueda. Cuesta lo que
                         -- tarda en girar (~1 s) UNA vez por pausa de mas de 5 s; AMSDOS ya
                         -- espera al motor y aguanto holgadamente los 1215 ms medidos.
                         (floppy_ready = '0' and floppy_fmt_enable_i = '0'))) then
                        -- M5008: pista sin cargar pero la cabeza esta ocupada. Esperar.
                        lz_cur   <= v_tgt;
                        mk_timer <= C_MK_LZTMO;
                        mk_msnow <= (others => '0');
                        mk_iter  <= 0;
                        mk_state <= MK_BUSY;
                     elsif live_run = '1' and floppy_lz_rdy = '1' and v_hit = '1' and
                        ok_map(v_tgt) = '0' and
                        not (lz_fail_v = '1' and lz_fail_trk = v_tgt) then
                        -- M5006: la pista NO esta en el buffer. Se manda leer y se espera.
                        lz_req_r   <= '1';
                        lz_trk_r   <= std_logic_vector(to_unsigned(v_tgt, 7));
                        lz_cur     <= v_tgt;
                        if lz_fail_trk /= v_tgt then
                           lz_fail_v <= '0';       -- otra pista distinta: el fallo ya no cuenta
                        end if;
                        if tlm_lzreq /= x"FFFF" then
                           tlm_lzreq <= tlm_lzreq + 1;
                        end if;
                        mk_last    <= mk_trk;
                        mk_seen    <= '1';
                        mk_msnow   <= (others => '0');
                        mk_timer   <= C_MK_LZTMO;
                        mk_iter    <= 0;           -- M5018: cuenta ciclos esperando el acuse
                        lz_acc_seen <= '0';
                        mk_state   <= MK_LAZY;     -- mk_hold sigue a '1'
                     -- Pista localizada. Solo se retiene si es DISTINTA de la ultima: es el
                     -- coste que pagaria el relleno perezoso, una vuelta por pista nueva.
                     elsif mk_seen = '0' or mk_trk /= mk_last then
                        -- M5003: el conteo es incondicional - es el instrumento que dice
                        -- cuantas vueltas costaria el relleno perezoso, y con el retardo
                        -- apagado es cuando mide sin perturbar.
                        if tlm_trkchg /= x"FFFF" then
                           tlm_trkchg <= tlm_trkchg + 1;
                        end if;
                        mk_last  <= mk_trk;
                        mk_seen  <= '1';
                        mk_msnow <= (others => '0');
                        if fdc_dly_i = "00" then
                           mk_hold  <= '0';     -- solo se cuenta; no se retiene
                           mk_state <= MK_PASS;
                        else
                           case fdc_dly_i is
                              when "01"   => mk_timer <= C_MK_D1 - 1;
                              when "10"   => mk_timer <= C_MK_D2 - 1;
                              when others => mk_timer <= C_MK_D3 - 1;
                           end case;
                           mk_state <= MK_WAIT; -- mk_hold sigue a '1'
                        end if;
                     else
                        mk_hold  <= '0';
                        mk_state <= MK_PASS;
                     end if;
                  end if;

               -- S3: se suelta SIEMPRE al vencer. Aqui es trivial porque el disparador ya es
               -- un temporizador; en la build final, cuando sea "pista cargada", este es el
               -- punto que impide el cuelgue de M4052.
               when MK_WAIT =>
                  if mk_timer = 0 then
                     if mk_msnow > tlm_maskmx then
                        tlm_maskmx <= mk_msnow;
                     end if;
                     mk_hold  <= '0';
                     mk_state <= MK_PASS;
                  else
                     mk_timer <= mk_timer - 1;
                  end if;

               -- M5008: la cabeza esta ocupada (reescritura o reanudacion). Cuando queda libre
               -- se repite la busqueda desde MK_FIND SIN soltar mk_hold: pasar por MK_IDLE
               -- soltaria la peticion un ciclo y el Shell podria capturarla. S3: el tope
               -- suelta siempre y lo cuenta como pista no cargada.
               when MK_BUSY =>
                  -- M5015: ademas de secuenciador libre, mecanica lista, y estable 16 ciclos
                  -- para que el evento /DSKCHG (si lo hay) ya haya vaciado ok_map.
                  if floppy_lz_rdy = '1' and floppy_fmt_enable_i = '0' and floppy_ready = '1' and startup_i = '0' then
                     if mk_iter = 16 then
                        mk_iter  <= 0;
                        mk_state <= MK_FIND;
                     else
                        mk_iter  <= mk_iter + 1;
                     end if;
                  elsif mk_timer = 0 then
                     if tlm_lzfail /= x"FFFF" then
                        tlm_lzfail <= tlm_lzfail + 1;
                     end if;
                     lz_fail_v   <= '1';
                     lz_fail_trk <= lz_cur;
                     mk_hold  <= '0';
                     mk_state <= MK_PASS;
                  else
                     mk_iter  <= 0;
                     mk_timer <= mk_timer - 1;
                  end if;

               -- M5006: esperando a que floppy_scan lea la pista pedida. S3 aplicada: el tope
               -- de 1,5 s suelta SIEMPRE la peticion. El u765 leera entonces una pista vacia
               -- y dara un error honesto al CPC, que es lo que hace un disquete ilegible.
               when MK_LAZY =>
                  if floppy_lz_acc = '1' then
                     lz_acc_seen <= '1';
                  end if;
                  if floppy_lz_done = '1' then
                     mk_timer <= C_MK_SETTLE;
                     mk_state <= MK_SETTLE;
                  elsif floppy_fmt_enable_i = '1' then
                     -- M5008: una reescritura MANUAL pudo arrancar a mitad de la lectura y
                     -- reinicio el secuenciador: esta lectura ya no va a terminar. A esperar.
                     mk_iter  <= 0;
                     mk_state <= MK_BUSY;
                  elsif lz_acc_seen = '0' and floppy_lz_acc = '0' and mk_iter = 8 then
                     -- M5018: PETICION PERDIDA. El secuenciador no la acuso en 8 ciclos: estaba
                     -- arrancando otra cosa (un baile) justo cuando llego. Se vuelve a esperar a
                     -- que quede libre y se repite la busqueda. El temporizador sigue corriendo.
                     mk_iter  <= 0;
                     mk_state <= MK_BUSY;
                  elsif mk_timer = 0 then
                     if tlm_lzfail /= x"FFFF" then
                        tlm_lzfail <= tlm_lzfail + 1;
                     end if;
                     lz_fail_v   <= '1';
                     lz_fail_trk <= lz_cur;
                     if mk_msnow > tlm_lzmax then
                        tlm_lzmax <= mk_msnow;
                     end if;
                     mk_hold  <= '0';
                     mk_state <= MK_PASS;
                  else
                     mk_timer <= mk_timer - 1;
                     if lz_acc_seen = '0' and mk_iter < 8 then
                        mk_iter <= mk_iter + 1;
                     end if;
                  end if;

               -- M5006: lectura terminada. floppy_dsk escribe la Track-Info (256 ciclos) justo
               -- despues de track_done; 2 ms sobran. Si la pista no quedo entera (ok_map sigue
               -- a '0') se apunta como fallida: el CPC la recibe como esta, pero no se vuelve a
               -- leer en bucle mientras no pida otra distinta.
               when MK_SETTLE =>
                  if mk_timer = 0 then
                     if mk_msnow > tlm_lzmax then
                        tlm_lzmax <= mk_msnow;
                     end if;
                     if ok_map(lz_cur) = '0' then
                        if tlm_lzfail /= x"FFFF" then
                           tlm_lzfail <= tlm_lzfail + 1;
                        end if;
                        lz_fail_v   <= '1';
                        lz_fail_trk <= lz_cur;
                     end if;
                     mk_hold  <= '0';
                     mk_state <= MK_PASS;
                  else
                     mk_timer <= mk_timer - 1;
                  end if;

               -- Dejar pasar hasta que el Shell acuse y el u765 baje la peticion. Sin esto la
               -- misma peticion volveria a disparar la mascara en bucle.
               when MK_PASS =>
                  mk_hold <= '0';
                  if mk_req = '0' then
                     mk_state <= MK_IDLE;
                  end if;

            end case;
         end if;
      end if;
   end process mask_proc;


end architecture beh;
