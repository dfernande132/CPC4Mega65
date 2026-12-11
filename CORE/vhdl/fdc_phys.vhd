----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: fdc_phys - la disquetera interna del MEGA65 como una unidad del uPD765
--
-- Basado en fdd_phys.vhd de z486 for MEGA65 (TiwazM/z486MEGA65, GPL v3, commit 648c81c),
-- adaptado al CPC. El u765 (parche M5100) pide cada sector por (C,H,R,N) y espera; esto lo
-- busca en el disquete y contesta con los ST1/ST2 de un uPD765.
--
-- LECTURA
--   * fdd_mfm_rx (de z486, DPLL de AExp) convierte RDATA en bytes MFM y marcas A1. El
--     analizador toma el byte tras tres A1 como marca: FE un campo de ID (C,H,R,N,CRC), FB o F8
--     un campo de datos (512 bytes, CRC). El campo de datos es del ID anterior si empieza menos
--     de 60 bytes despues de el. CRC-CCITT sobre A1 A1 A1, la marca y el campo.
--   * BUFFER DE PISTA: los sectores de la pista que esta bajo la cabeza, una ranura de 512 por
--     sector (R mod 32). Se llena SOLO cuando la cabeza esta en la pista del buffer: una vuelta
--     lee la pista entera, y los sectores siguientes del CPC salen de ahi sin esperar al disco.
--     Solo sectores de 512 bytes (N = 2). Una copia buena no la estropea una lectura mala
--     posterior. Se vacia al cambiar de pista o de cara, al cambiar de disquete (DSKCHG), al
--     pararse el motor y al apagar la unidad: nada sobrevive a un cambio de disquete.
--   * UNA PETICION: si el buffer es de otra pista, se vacia y pasa a la nueva; la cabeza al
--     cilindro presente del u765 (head_tgt_o) y asentada, el motor con indice, la cara 200 us;
--     luego hasta el segundo indice (una vuelta entera) para que pase el sector. Sin ningun ID:
--     MA. ID de otro cilindro: se recalibra UNA vez y se reintenta. Despues, el error:
--       sin ningun campo de ID ......................... ST1 MA          (0001)
--       el ID del sector pero sin campo de datos ........ ST1 MA, ST2 MD  (0101)
--       datos con error de CRC (se entregan igual) ...... ST1 DE, ST2 DD  (2020)
--       el sector no esta en la pista ................... ST1 ND          (0004)
--       ... habiendo visto otro cilindro ................ + ST2 WC        (1004)
--   * READ ID: el siguiente ID bueno que pase bajo la cabeza.
--   * EL CAMBIO DE DISQUETE: DSKCHG se lee con la unidad seleccionada. Activa: el buffer se
--     vacia. La linea solo se borra con un paso con disco dentro; si sigue activa, cpc_fdd da un
--     paso de ida y vuelta (una vez por arranque del motor), porque con la linea activa cada
--     peticion releeria la pista.
--
-- ESCRITURA (paso 4): ver S_WFIND. Un sector se graba EN EL MOMENTO y la orden del u765 no
-- termina hasta que esta en el disco: nada queda pendiente. Protegido: NW.
-- FORMAT (paso 5): el u765 entrega los ID de la pista uno a uno (una peticion cada uno, que se
-- contesta al momento); con el ultimo (req_flast_i) se graba la pista entera desde el indice,
-- con el gap 3 de la orden (acortado si no cabe), y la orden no termina hasta que esta grabada.
--
-- PROTOCOLO: req_i CONMUTA con cada peticion (el resto estable con ella). La respuesta esta lista
-- cuando done_o vuelve a valer lo mismo que req_i. Se compara por NIVEL, no por flanco: una
-- peticion que llega mientras se atiende otra no se pierde.
--
-- Licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fdc_phys is
generic (
   G_CLK_HZ     : natural := 64_000_000
);
port (
   clk_i        : in  std_logic;
   rst_i        : in  std_logic;
   enable_i     : in  std_logic;                      -- hay disquetera fisica

   -- la disquetera (activas bajas; entradas asincronas)
   f_rdata_i    : in  std_logic;
   f_wprot_i    : in  std_logic;
   f_side1_o    : out std_logic := '1';
   f_wdata_o    : out std_logic := '1';
   f_wgate_o    : out std_logic := '1';

   -- la mecanica (cpc_fdd + floppy_phys)
   sel_ok_i     : in  std_logic;                      -- seleccionada y asentada: lineas validas
   idx_n_i      : in  std_logic;                      -- INDEX, sincronizado
   chg_n_i      : in  std_logic;                      -- DSKCHG, sincronizado
   motor_i      : in  std_logic;                      -- el motor gira
   head_cyl_i   : in  std_logic_vector(6 downto 0);   -- donde esta la cabeza
   head_ready_i : in  std_logic;                      -- en su destino y asentada
   recal_o      : out std_logic := '0';               -- pulso: recalibrar
   head_tgt_o   : out std_logic_vector(6 downto 0);   -- donde tiene que estar la cabeza

   -- las peticiones (u765)
   req_i        : in  std_logic;
   req_op_i     : in  std_logic_vector(1 downto 0);   -- 0 leer, 1 escribir, 2 READ ID, 3 FORMAT
   req_c_i      : in  std_logic_vector(7 downto 0);
   req_h_i      : in  std_logic_vector(7 downto 0);
   req_r_i      : in  std_logic_vector(7 downto 0);
   req_n_i      : in  std_logic_vector(7 downto 0);
   req_side_i   : in  std_logic;
   req_pcn_i    : in  std_logic_vector(7 downto 0);   -- cilindro presente (la cabeza lo sigue)
   done_o       : out std_logic := '0';
   err_o        : out std_logic_vector(15 downto 0) := (others => '0');   -- ST2:ST1
   deleted_o    : out std_logic := '0';
   id_o         : out std_logic_vector(31 downto 0) := (others => '0');
   buf_addr_i   : in  std_logic_vector(8 downto 0);
   buf_q_o      : out std_logic_vector(7 downto 0) := (others => '0');
   -- escritura (paso 4): el u765 deja aqui los 512 bytes ANTES de pedir la grabacion
   req_del_i    : in  std_logic := '0';               -- grabar con marca F8 (WRITE DELETED)
   wbuf_we_i    : in  std_logic := '0';
   wbuf_addr_i  : in  std_logic_vector(8 downto 0) := (others => '0');
   wbuf_wd_i    : in  std_logic_vector(7 downto 0) := (others => '0');
   -- FORMAT (paso 5): una peticion por ID (C,H,R,N en req_c/h/r/n_i)
   req_ffirst_i : in  std_logic := '0';               -- el primer ID de la pista
   req_flast_i  : in  std_logic := '0';               -- el ultimo: ahora se graba la pista
   req_fgap_i   : in  std_logic_vector(7 downto 0) := x"52";   -- gap 3 (GPL)
   req_ffill_i  : in  std_logic_vector(7 downto 0) := x"E5";   -- relleno de los datos

   wp_o        : out std_logic := '1';               -- protegido contra escritura
   chg_o        : out std_logic := '1';               -- DSKCHG activa
   busy_o       : out std_logic;                      -- atendiendo una peticion
   stat_o       : out std_logic_vector(255 downto 0)  -- diagnostico
);
end entity fdc_phys;

architecture rtl of fdc_phys is

   constant C_US       : natural := G_CLK_HZ / 1_000_000;
   constant C_MS       : natural := G_CLK_HZ / 1_000;
   constant C_SIDE     : natural := 200 * C_US;
   constant C_IDX_LOW  : natural := 100 * C_US;      -- INDEX bajo este tiempo: un pulso
   constant C_POS_TO   : natural := 3000 * C_MS;     -- arranque 1 s + recalibrado + busqueda
   constant C_CAP_TO   : natural := 500 * C_MS;      -- dos indices son 200-400 ms
   constant C_RECAL_W  : natural := 10 * C_MS;

   -- CRC-CCITT (x^16 + x^12 + x^5 + 1), MSB primero
   function crc_upd(c : unsigned(15 downto 0); b : std_logic_vector(7 downto 0))
      return unsigned is
      variable v : unsigned(15 downto 0) := c;
      variable x : std_logic;
   begin
      for i in 7 downto 0 loop
         x := v(15) xor b(i);
         v := v(14 downto 0) & '0';
         if x = '1' then
            v := v xor x"1021";
         end if;
      end loop;
      return v;
   end function crc_upd;

   constant C_CRC_A1 : unsigned(15 downto 0) :=
      crc_upd(crc_upd(crc_upd(x"FFFF", x"A1"), x"A1"), x"A1");

   -- el buffer de pista: 32 ranuras de 512 bytes
   type t_ram is array (0 to 16383) of std_logic_vector(7 downto 0);
   signal ram : t_ram;
   signal ram_we    : std_logic := '0';
   signal ram_wa    : unsigned(13 downto 0) := (others => '0');
   signal ram_wd    : std_logic_vector(7 downto 0) := (others => '0');
   signal ram_ra    : unsigned(13 downto 0);

   -- por ranura: el ID de los datos guardados (C,H,R), si son buenos, si llevaban F8; y el
   -- ultimo ID visto en ella y si sus datos dieron error de CRC
   type t_id24 is array (0 to 31) of std_logic_vector(23 downto 0);
   signal slot_ok   : std_logic_vector(31 downto 0) := (others => '0');
   signal slot_id   : t_id24 := (others => (others => '0'));
   signal slot_del  : std_logic_vector(31 downto 0) := (others => '0');
   signal seen      : std_logic_vector(31 downto 0) := (others => '0');
   signal seen_id   : t_id24 := (others => (others => '0'));
   signal bad       : std_logic_vector(31 downto 0) := (others => '0');

   -- la disquetera
   signal rx_rst    : std_logic;
   signal rx_sync   : std_logic;
   signal rx_bv     : std_logic;
   signal rx_byte   : std_logic_vector(7 downto 0);
   signal rx_cell   : unsigned(12 downto 0);
   signal side      : std_logic := '0';
   signal side_cnt  : natural range 0 to C_SIDE := 0;
   signal idx_cnt   : natural range 0 to C_IDX_LOW := 0;
   signal idx_p     : std_logic := '0';           -- pulso: un indice
   signal spin      : std_logic := '0';           -- un indice desde que arranco el motor
   signal id_ev     : std_logic := '0';           -- pulso: acaba de pasar un ID bueno
   signal id_ev_v   : std_logic_vector(31 downto 0) := (others => '0');
   signal chg       : std_logic := '1';           -- DSKCHG tal como se leyo (activa alta)
   -- (arranca a '0': el u765 rechaza por su cuenta con ph_wp, y un '1' antes de la primera
   -- seleccion era un NW falso; la comprobacion buena es la de S_POS / S_FPOS, ya seleccionada,
   -- y ademas la disquetera no graba con la pestana puesta aunque se levante WGATE)
   signal wp        : std_logic := '0';

   -- la pista que tiene el buffer
   signal cur_ok    : std_logic := '0';
   signal cur_cyl   : std_logic_vector(6 downto 0) := (others => '0');
   signal cur_side  : std_logic := '0';
   signal cap_on    : std_logic;

   -- el analizador
   type t_pst is (P_HUNT, P_ID, P_DATA);
   signal pst       : t_pst := P_HUNT;
   signal after_sync : std_logic := '0';
   signal pcnt      : natural range 0 to 1023 := 0;
   signal pcrc      : unsigned(15 downto 0) := (others => '0');
   signal id_c, id_h, id_r, id_n : std_logic_vector(7 downto 0) := (others => '0');
   signal id_fresh  : std_logic := '0';           -- el ultimo ID es de esta pista, N = 2
   signal id_since  : natural range 0 to 63 := 63;
   signal d_slot    : natural range 0 to 31 := 0;
   signal d_store   : std_logic := '0';

   -- por intento
   signal ids       : unsigned(7 downto 0) := (others => '0');    -- ID buenos en este intento
   signal wrong_cyl : std_logic := '0';   -- algun ID con C distinto del pedido (WC)
   -- M5104: algun ID con C distinto del pedido Y del cilindro donde deberia estar la cabeza.
   -- Solo eso son pasos perdidos y merece recalibrar. Que el CPC pida un C que no es el de la
   -- pista (C=0 con la cabeza en otra) es un ND/WC normal: un 765 da el error a los dos
   -- indices, sin mas. CPC Doctor (de RPM, de Brice Rive, Philippe Depre y Simon Owen) mide
   -- el giro cronometrando eso, un READ DATA de C=0 R=0: con el recalibrado y la segunda
   -- tanda eran 4 vueltas y salia 150 rpm.
   signal head_off  : std_logic := '0';

   -- escritura
   type t_wram is array (0 to 511) of std_logic_vector(7 downto 0);
   signal wram      : t_wram;
   signal wram_a    : std_logic_vector(8 downto 0);
   signal wram_q    : std_logic_vector(7 downto 0) := (others => '0');
   signal tx_start  : std_logic := '0';
   signal tx_abort  : std_logic := '0';
   signal tx_busy   : std_logic;
   signal tx_seen   : std_logic := '0';           -- tx_busy se vio alto
   signal r_del     : std_logic := '0';
   signal r_fmt     : std_logic := '0';           -- la peticion graba una pista entera

   -- FORMAT: los ID de la pista, y el generador de la pista para fdd_mfm_tx (modo pista)
   constant C_FIDS  : natural := 32;
   type t_fid is array (0 to C_FIDS - 1) of std_logic_vector(31 downto 0);
   signal fid       : t_fid := (others => (others => '0'));
   signal fid_n     : natural range 0 to C_FIDS := 0;
   signal f_cnt     : natural range 0 to C_FIDS := 0;
   signal f_over    : std_logic := '0';                    -- mas de C_FIDS
   signal f_gap     : natural range 1 to 255 := 82;        -- gap 3
   signal f_len     : natural range 128 to 1024 := 512;    -- datos del primer ID (para el gap)
   signal f_srch    : std_logic := '0';                    -- acortando el gap 3 hasta que quepa
   signal r_ffirst, r_flast : std_logic := '0';
   signal r_fgap, r_ffill : std_logic_vector(7 downto 0) := (others => '0');
   type t_gseg is (G_GAP4A, G_SYNC0, G_IAM, G_IAMFC, G_GAP1, G_ISYNC, G_IA1, G_IFE, G_ID,
                   G_ICRC, G_GAP2, G_DSYNC, G_DA1, G_DFB, G_DATA, G_DCRC, G_GAP3, G_GAP4B);
   signal g_seg     : t_gseg := G_GAP4A;
   signal g_n       : natural range 0 to 1023 := 0;
   signal g_sec     : natural range 0 to C_FIDS := 0;
   signal g_crc     : unsigned(15 downto 0) := (others => '0');
   signal g_idx     : std_logic := '0';                    -- el indice volvio a pasar
   signal g_go      : std_logic := '0';                    -- pulso: desde el principio
   signal g_byte    : std_logic_vector(7 downto 0) := x"4E";
   signal g_kind    : std_logic_vector(1 downto 0) := "00";
   signal g_end     : std_logic := '0';
   signal s_req     : std_logic;
   signal n_wr      : unsigned(15 downto 0) := (others => '0');

   -- la peticion
   type t_st is (S_IDLE, S_SETUP, S_POS, S_CAP, S_RID, S_EVAL, S_RECAL, S_DONE,
                 S_WFIND, S_WGAP, S_WRITE, S_FPOS, S_FIDX, S_FTRK);
   signal st        : t_st := S_IDLE;
   signal r_tog     : std_logic := '0';
   signal done_r    : std_logic := '0';
   signal r_op      : std_logic_vector(1 downto 0) := "00";
   signal r_c, r_h, r_r, r_n : std_logic_vector(7 downto 0) := (others => '0');
   signal r_side    : std_logic := '0';
   signal r_cyl     : std_logic_vector(6 downto 0) := (others => '0');
   signal r_chr     : std_logic_vector(23 downto 0);
   signal r_slot    : natural range 0 to 31 := 0;
   signal recal_done : std_logic := '0';
   signal revs      : natural range 0 to 1 := 0;
   signal tmr       : natural range 0 to C_POS_TO := 0;
   signal err       : std_logic_vector(15 downto 0) := (others => '0');
   signal out_slot  : natural range 0 to 31 := 0;

   -- diagnostico
   signal n_req, n_err, n_ids, n_data, n_crc, n_sync, n_recal : unsigned(15 downto 0) := (others => '0');
   signal last_id   : std_logic_vector(31 downto 0) := (others => '0');
   signal idx_per   : unsigned(15 downto 0) := (others => '0');   -- en 100 us
   signal idx_tmr   : unsigned(15 downto 0) := (others => '0');
   signal tick100   : natural range 0 to 100 * C_US - 1 := 0;

   attribute async_reg : string;
   signal wp_m, wp_s : std_logic := '1';
   attribute async_reg of wp_m, wp_s : signal is "true";

   function cyl7(c : std_logic_vector(7 downto 0)) return std_logic_vector is
   begin
      if unsigned(c) > 83 then
         return std_logic_vector(to_unsigned(83, 7));
      end if;
      return c(6 downto 0);
   end function cyl7;

begin

   i_rx : entity work.fdd_mfm_rx
      generic map (
         G_CLK_HZ     => G_CLK_HZ
      )
      port map (
         clk_i        => clk_i,
         rst_i        => rx_rst,
         hd_i         => '0',                   -- el CPC: solo doble densidad, 250 kbit/s
         rdata_i      => f_rdata_i,
         sync_o       => rx_sync,
         byte_valid_o => rx_bv,
         byte_o       => rx_byte,
         edge_o       => open,
         cell_o       => rx_cell
      );

   i_tx : entity work.fdd_mfm_tx
      generic map (
         G_CLK_HZ     => G_CLK_HZ
      )
      port map (
         clk_i        => clk_i,
         rst_i        => rst_i,
         hd_i         => '0',
         start_i      => tx_start,
         deleted_i    => r_del,
         track_i      => r_fmt,
         s_req_o      => s_req,
         s_byte_i     => g_byte,
         s_kind_i     => g_kind,
         s_end_i      => g_end,
         abort_i      => tx_abort,
         data_addr_o  => wram_a,
         data_i       => wram_q,
         busy_o       => tx_busy,
         f_wdata_o    => f_wdata_o,
         f_wgate_o    => f_wgate_o
      );

   -- el sector a grabar (el u765 lo llena antes de pedirlo)
   p_wram : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if wbuf_we_i = '1' then
            wram(to_integer(unsigned(wbuf_addr_i))) <= wbuf_wd_i;
         end if;
         wram_q <= wram(to_integer(unsigned(wram_a)));
      end if;
   end process p_wram;

   r_chr <= r_c & r_h & r_r;

   -- se lee mientras la cabeza esta en la pista del buffer, asentada, con la cara elegida, y
   -- sin estar escribiendo
   cap_on <= '1' when enable_i = '1' and motor_i = '1' and sel_ok_i = '1' and
                      head_ready_i = '1' and side_cnt = 0 and cur_ok = '1' and
                      head_cyl_i = cur_cyl and side = cur_side and tx_busy = '0' else '0';
   rx_rst <= not cap_on;

   f_side1_o  <= not side;
   chg_o      <= chg;
   wp_o       <= wp;
   done_o     <= done_r;
   busy_o     <= '0' when st = S_IDLE else '1';
   -- la cabeza: el cilindro de la peticion en curso; en reposo, el cilindro presente del u765
   -- (asi un SEEK del CPC se oye cuando lo da, no en la lectura siguiente)
   head_tgt_o <= r_cyl when st /= S_IDLE else cyl7(req_pcn_i);

   -- el buffer de pista
   p_ram_w : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if ram_we = '1' then
            ram(to_integer(ram_wa)) <= ram_wd;
         end if;
      end if;
   end process p_ram_w;

   ram_ra <= to_unsigned(out_slot, 5) & unsigned(buf_addr_i);

   p_ram_r : process (clk_i)
   begin
      if rising_edge(clk_i) then
         buf_q_o <= ram(to_integer(ram_ra));
      end if;
   end process p_ram_r;

   p_main : process (clk_i)
      variable v_slot : natural range 0 to 31;
      variable v_flush : boolean;
      variable v_n     : natural range 0 to C_FIDS;
   begin
      if rising_edge(clk_i) then
         ram_we  <= '0';
         recal_o <= '0';
         tx_start <= '0';
         tx_abort <= '0';
         g_go     <= '0';
         id_ev   <= '0';
         idx_p   <= '0';
         v_flush := false;

         wp_m <= f_wprot_i;
         wp_s <= wp_m;
         if sel_ok_i = '1' then
            wp <= not wp_s;
         end if;

         if side_cnt /= 0 then
            side_cnt <= side_cnt - 1;
         end if;

         -- indices (INDEX bajo C_IDX_LOW), su periodo, el arranque
         if sel_ok_i = '1' and idx_n_i = '0' then
            if idx_cnt = C_IDX_LOW - 1 then
               idx_p <= '1';
            end if;
            if idx_cnt /= C_IDX_LOW then
               idx_cnt <= idx_cnt + 1;
            end if;
         else
            idx_cnt <= 0;
         end if;
         if tick100 = 100 * C_US - 1 then
            tick100 <= 0;
            if idx_tmr /= x"FFFF" then
               idx_tmr <= idx_tmr + 1;
            end if;
         else
            tick100 <= tick100 + 1;
         end if;
         if idx_p = '1' then
            idx_per <= idx_tmr;
            idx_tmr <= (others => '0');
            spin    <= '1';
         end if;
         if motor_i = '0' or sel_ok_i = '0' then
            spin <= '0';
         end if;

         -- DSKCHG, leida con la unidad seleccionada. Al ACTIVARSE el buffer se vacia; mientras
         -- siga activa, cada peticion empieza con el buffer vacio (S_SETUP). Por nivel continuo
         -- no: una lectura no podria terminar nunca si la linea no se borrase.
         if sel_ok_i = '1' then
            chg <= not chg_n_i;
            if chg = '0' and chg_n_i = '0' then
               v_flush := true;
            end if;
         end if;
         -- motor parado o unidad apagada: lo que haya en el buffer ya no esta garantizado
         if motor_i = '0' or enable_i = '0' then
            v_flush := true;
         end if;

         if rx_sync = '1' then
            n_sync <= n_sync + 1;
         end if;

         ------------------------------------------------------------------------------------
         -- el analizador
         ------------------------------------------------------------------------------------
         if cap_on = '0' then
            pst        <= P_HUNT;
            after_sync <= '0';
            id_fresh   <= '0';
         elsif rx_sync = '1' then
            after_sync <= '1';
            pst        <= P_HUNT;                   -- (una marca dentro de un campo lo acaba)
         elsif rx_bv = '1' then
            after_sync <= '0';
            case pst is
               when P_HUNT =>
                  if id_since /= 63 then
                     id_since <= id_since + 1;
                  end if;
                  if after_sync = '1' then
                     pcrc <= crc_upd(C_CRC_A1, rx_byte);
                     pcnt <= 0;
                     if rx_byte = x"FE" then
                        pst <= P_ID;
                     elsif (rx_byte = x"FB" or rx_byte = x"F8") and id_fresh = '1' and
                           id_since < 60 then
                        v_slot   := to_integer(unsigned(id_r(4 downto 0)));
                        d_slot   <= v_slot;
                        -- se guarda si la ranura no tiene datos buenos, o si los tiene de OTRO
                        -- ID y este es el que se esta pidiendo (dos R con el mismo R mod 32)
                        if slot_ok(v_slot) = '0' or
                           (slot_id(v_slot) /= id_c & id_h & id_r and
                            st /= S_IDLE and id_c & id_h & id_r = r_chr) then
                           d_store          <= '1';
                           slot_ok(v_slot)  <= '0';
                           slot_id(v_slot)  <= id_c & id_h & id_r;
                           if rx_byte = x"F8" then
                              slot_del(v_slot) <= '1';
                           else
                              slot_del(v_slot) <= '0';
                           end if;
                        else
                           d_store <= '0';
                        end if;
                        id_fresh <= '0';
                        pst      <= P_DATA;
                     end if;
                  end if;

               when P_ID =>
                  pcrc <= crc_upd(pcrc, rx_byte);
                  pcnt <= pcnt + 1;
                  case pcnt is
                     when 0 => id_c <= rx_byte;
                     when 1 => id_h <= rx_byte;
                     when 2 => id_r <= rx_byte;
                     when 3 => id_n <= rx_byte;
                     when 4 => null;
                     when others =>
                        pst      <= P_HUNT;
                        id_since <= 0;
                        id_fresh <= '0';
                        if crc_upd(pcrc, rx_byte) = 0 then
                           n_ids   <= n_ids + 1;
                           ids     <= ids + 1;
                           last_id <= id_c & id_h & id_r & id_n;
                           id_ev   <= '1';
                           id_ev_v <= id_c & id_h & id_r & id_n;
                           if id_c /= r_c then
                              wrong_cyl <= '1';
                              if id_c /= '0' & r_cyl then
                                 head_off <= '1';
                              end if;
                           end if;
                           if id_n = x"02" then
                              id_fresh <= '1';
                              v_slot   := to_integer(unsigned(id_r(4 downto 0)));
                              seen(v_slot)    <= '1';
                              seen_id(v_slot) <= id_c & id_h & id_r;
                           end if;
                        end if;
                  end case;

               when P_DATA =>
                  pcrc <= crc_upd(pcrc, rx_byte);
                  if pcnt <= 511 then
                     ram_we <= d_store;
                     ram_wa <= to_unsigned(d_slot, 5) & to_unsigned(pcnt, 9);
                     ram_wd <= rx_byte;
                  end if;
                  if pcnt = 513 then
                     pst <= P_HUNT;
                     if crc_upd(pcrc, rx_byte) = 0 then
                        n_data <= n_data + 1;
                        if d_store = '1' then
                           slot_ok(d_slot) <= '1';
                           bad(d_slot)     <= '0';
                        end if;
                     else
                        n_crc <= n_crc + 1;
                        if d_store = '1' then
                           bad(d_slot) <= '1';
                        end if;
                     end if;
                  else
                     pcnt <= pcnt + 1;
                  end if;
            end case;
         end if;

         ------------------------------------------------------------------------------------
         -- las peticiones
         ------------------------------------------------------------------------------------
         if tmr /= 0 then
            tmr <= tmr - 1;
         end if;

         case st is
            when S_IDLE =>
               if req_i /= done_r then
                  r_tog  <= req_i;
                  r_op   <= req_op_i;
                  r_c    <= req_c_i;
                  r_h    <= req_h_i;
                  r_r    <= req_r_i;
                  r_n    <= req_n_i;
                  r_side <= req_side_i;
                  r_del  <= req_del_i;
                  r_fmt  <= '0';
                  r_ffirst <= req_ffirst_i;
                  r_flast  <= req_flast_i;
                  r_fgap   <= req_fgap_i;
                  r_ffill  <= req_ffill_i;
                  r_cyl  <= cyl7(req_pcn_i);
                  r_slot <= to_integer(unsigned(req_r_i(4 downto 0)));
                  n_req  <= n_req + 1;
                  st     <= S_SETUP;
               end if;

            when S_SETUP =>
               recal_done <= '0';
               deleted_o  <= '0';
               -- (la pestana se mira en S_POS / S_FPOS, con la unidad seleccionada: antes de la
               -- primera seleccion wp vale '1' por precaucion, y una utilidad que arranca con el
               -- motor parado se encontraba un NW falso; visto en simulacion)
               if r_op = "11" then
                  -- FORMAT: se guarda el ID; con el ultimo se graba la pista entera
                  if r_ffirst = '1' then
                     v_n    := 0;
                     f_over <= '0';
                     f_len  <= 1024;
                     if unsigned(r_n) < 3 then
                        f_len <= to_integer(shift_left(to_unsigned(128, 11), to_integer(unsigned(r_n(1 downto 0)))));
                     end if;
                  else
                     v_n := fid_n;
                  end if;
                  if v_n < C_FIDS then
                     fid(v_n) <= r_c & r_h & r_r & r_n;
                     v_n      := v_n + 1;
                  else
                     f_over <= '1';
                  end if;
                  fid_n <= v_n;
                  err   <= x"0000";
                  if r_flast = '0' then
                     st <= S_DONE;                  -- el siguiente ID, por favor
                  else
                     f_cnt  <= v_n;
                     f_gap  <= 1;
                     if unsigned(r_fgap) /= 0 then
                        f_gap <= to_integer(unsigned(r_fgap));
                     end if;
                     f_srch <= '1';
                     r_fmt  <= '1';
                     v_flush := true;               -- lo que hubiera en el buffer ya no existe
                     if side /= r_side then
                        side     <= r_side;
                        side_cnt <= C_SIDE;
                     end if;
                     tmr <= C_POS_TO;
                     st  <= S_FPOS;
                  end if;
               else
                  if cur_ok = '0' or r_cyl /= cur_cyl or r_side /= cur_side or chg = '1' then
                     v_flush  := true;              -- (vacia el buffer: abajo)
                  end if;
                  if side /= r_side then
                     side     <= r_side;
                     side_cnt <= C_SIDE;
                  end if;
                  tmr <= C_POS_TO;
                  st  <= S_POS;
               end if;

            when S_POS =>
               if cur_ok = '0' then
                  cur_ok   <= '1';                  -- el buffer pasa a ser de esta pista
                  cur_cyl  <= r_cyl;
                  cur_side <= r_side;
               elsif motor_i = '1' and sel_ok_i = '1' and spin = '1' and head_ready_i = '1' and
                  head_cyl_i = r_cyl and side_cnt = 0 then
                  revs      <= 0;
                  ids       <= (others => '0');
                  wrong_cyl <= '0';
                  head_off  <= '0';
                  tmr       <= C_CAP_TO;
                  if r_op = "10" then
                     st <= S_RID;
                  elsif r_op = "01" and wp = '1' then
                     err <= x"0002";                -- NW
                     st  <= S_DONE;
                  elsif r_op = "01" then
                     st <= S_WFIND;
                  else
                     st <= S_CAP;
                  end if;
               elsif tmr = 0 then
                  err <= x"0001";                   -- sin indices (sin disquete): MA
                  st  <= S_DONE;
               end if;

            when S_CAP =>
               if slot_ok(r_slot) = '1' and slot_id(r_slot) = r_chr and r_n = x"02" then
                  err       <= x"0000";
                  deleted_o <= slot_del(r_slot);
                  st        <= S_DONE;
               elsif idx_p = '1' then
                  if revs = 1 then
                     st <= S_EVAL;
                  else
                     revs <= revs + 1;
                  end if;
               elsif tmr = 0 then
                  st <= S_EVAL;
               end if;

            when S_RID =>
               if id_ev = '1' then
                  id_o <= id_ev_v;
                  err  <= x"0000";
                  st   <= S_DONE;
               elsif idx_p = '1' then
                  if revs = 1 then
                     err <= x"0001";                -- dos vueltas sin un ID: MA
                     st  <= S_DONE;
                  else
                     revs <= revs + 1;
                  end if;
               elsif tmr = 0 then
                  err <= x"0001";
                  st  <= S_DONE;
               end if;

            when S_EVAL =>
               if ids = 0 then
                  err <= x"0001";                   -- MA
                  st  <= S_DONE;
               elsif head_off = '1' and recal_done = '0' and
                     not (seen(r_slot) = '1' and seen_id(r_slot) = r_chr) then
                  recal_done <= '1';
                  recal_o    <= '1';
                  n_recal    <= n_recal + 1;
                  v_flush    := true;
                  tmr        <= C_RECAL_W;
                  st         <= S_RECAL;
               elsif r_op = "00" and bad(r_slot) = '1' and slot_id(r_slot) = r_chr and r_n = x"02" then
                  err       <= x"2020";             -- DE, DD: los datos se entregan igual
                  deleted_o <= slot_del(r_slot);
                  st        <= S_DONE;
               elsif seen(r_slot) = '1' and seen_id(r_slot) = r_chr and r_n = x"02" then
                  err <= x"0101";                   -- MA, MD
                  st  <= S_DONE;
               elsif wrong_cyl = '1' then
                  err <= x"1004";                   -- ND, WC
                  st  <= S_DONE;
               else
                  err <= x"0004";                   -- ND
                  st  <= S_DONE;
               end if;

            when S_RECAL =>
               if tmr = 0 then
                  tmr <= C_POS_TO;
                  st  <= S_POS;
               end if;

            -- ESCRIBIR UN SECTOR (como un uPD765): su campo de ID, despues 22 bytes de gap 2 (32 us
            -- cada uno a 250 kbit/s), y fdd_mfm_tx graba el campo de datos encima del viejo:
            -- 12 x 00, A1 A1 A1, FB (o F8), los 512 bytes, el CRC y 2 x 4E. El resto de la pista
            -- no se toca. La copia del buffer de ese sector se tira: la siguiente lectura sale
            -- del disco. WGATE se cierra si se va la pestana, la seleccion, el motor o la cabeza:
            -- el sector queda roto, como en un CPC al que le sacan el disquete, y la orden
            -- termina con OR.
            when S_WFIND =>
               if id_ev = '1' and id_ev_v = r_chr & x"02" and r_n = x"02" then
                  tmr <= 22 * 32 * C_US;
                  st  <= S_WGAP;
               elsif idx_p = '1' then
                  if revs = 1 then
                     st <= S_EVAL;
                  else
                     revs <= revs + 1;
                  end if;
               elsif tmr = 0 then
                  st <= S_EVAL;
               end if;

            when S_WGAP =>
               if tmr = 0 then
                  tx_start <= '1';
                  tx_seen  <= '0';
                  n_wr     <= n_wr + 1;
                  st       <= S_WRITE;
               end if;

            when S_WRITE =>
               if tx_busy = '1' then
                  tx_seen <= '1';
               end if;
               if motor_i = '0' or sel_ok_i = '0' or wp = '1' or head_ready_i = '0' then
                  tx_abort <= '1';
                  slot_ok(r_slot) <= '0';
                  err      <= x"0010";              -- OR: la grabacion se corto
                  st       <= S_DONE;
               elsif tx_seen = '1' and tx_busy = '0' then
                  slot_ok(r_slot) <= '0';           -- la siguiente lectura, del disco
                  bad(r_slot)     <= '0';
                  err             <= x"0000";
                  st              <= S_DONE;
               end if;

            -- FORMAT (como el uPD765, pero con los ID ya recogidos): la cabeza en el cilindro, y
            -- la pista entera desde un indice hasta el siguiente: gap 4a, IAM, gap 1, por sector
            -- ID, gap 2, datos (el relleno) y gap 3; 4E hasta el indice. Si no cabe en una vuelta
            -- (6250 bytes a 250 kbit/s, con margen para un disco algo rapido) se acorta el gap 3.
            when S_FPOS =>
               if f_srch = '1' then
                  if f_gap > 1 and f_cnt * (62 + f_len + f_gap) + 146 > 6125 then
                     f_gap <= f_gap - 1;
                  else
                     f_srch <= '0';
                  end if;
               elsif motor_i = '1' and sel_ok_i = '1' and spin = '1' and head_ready_i = '1' and
                  head_cyl_i = r_cyl and side_cnt = 0 then
                  tmr <= C_CAP_TO;
                  if wp = '1' then
                     err <= x"0002";                -- NW
                     st  <= S_DONE;
                  else
                     st  <= S_FIDX;
                  end if;
               elsif tmr = 0 then
                  err <= x"0001";                   -- sin indices (sin disquete): MA
                  st  <= S_DONE;
               end if;

            when S_FIDX =>
               if idx_p = '1' then
                  g_go     <= '1';
                  tx_start <= '1';
                  tx_seen  <= '0';
                  tmr      <= C_CAP_TO;
                  st       <= S_FTRK;
               elsif tmr = 0 then
                  err <= x"0001";
                  st  <= S_DONE;
               end if;

            when S_FTRK =>
               if tx_busy = '1' then
                  tx_seen <= '1';
               end if;
               if motor_i = '0' or sel_ok_i = '0' or wp = '1' or head_ready_i = '0' or tmr = 0 then
                  tx_abort <= '1';
                  err      <= x"0010";              -- OR: la pista se corto
                  st       <= S_DONE;
               elsif tx_seen = '1' and tx_busy = '0' then
                  n_wr <= n_wr + f_cnt;
                  if f_over = '1' then
                     err <= x"0010";                -- mas ID de los que caben
                  else
                     err <= x"0000";
                  end if;
                  st <= S_DONE;
               end if;

            when S_DONE =>
               out_slot <= r_slot;
               err_o    <= err;
               done_r   <= r_tog;
               if err /= x"0000" then
                  n_err <= n_err + 1;
               end if;
               st <= S_IDLE;
         end case;

         if enable_i = '0' or rst_i = '1' then
            if st /= S_IDLE and st /= S_DONE then
               tx_abort <= '1';
               if st = S_WRITE or st = S_FTRK then
                  err <= x"0010";                   -- OR: grabacion cortada
               else
                  err <= x"0001";
               end if;
               st  <= S_DONE;
            end if;
         end if;

         if v_flush then
            cur_ok  <= '0';
            slot_ok <= (others => '0');
            seen    <= (others => '0');
            bad     <= (others => '0');
         end if;
      end if;
   end process p_main;

   -- la pista del FORMAT para fdd_mfm_tx (modo pista): un byte por cada s_req, del ciclo siguiente
   p_gen : process (clk_i)
      variable v_b    : std_logic_vector(7 downto 0);
      variable v_k    : std_logic_vector(1 downto 0);
      variable v_id   : std_logic_vector(31 downto 0);
      variable v_len  : natural range 128 to 1024;
      procedure nxt(n : natural; s : t_gseg) is      -- los n bytes del segmento: luego s
      begin
         if g_n = n - 1 then
            g_n   <= 0;
            g_seg <= s;
         else
            g_n <= g_n + 1;
         end if;
      end procedure nxt;
   begin
      if rising_edge(clk_i) then
         if g_sec < C_FIDS then
            v_id := fid(g_sec);
         else
            v_id := (others => '0');
         end if;
         v_len := 1024;
         if unsigned(v_id(7 downto 0)) < 3 then
            v_len := to_integer(shift_left(to_unsigned(128, 11), to_integer(unsigned(v_id(1 downto 0)))));
         end if;
         if g_go = '1' then
            g_seg <= G_GAP4A;
            g_n   <= 0;
            g_sec <= 0;
            g_idx <= '0';
            g_end <= '0';
         else
            if idx_p = '1' then
               g_idx <= '1';
            end if;
            if s_req = '1' then
               v_b := x"4E";
               v_k := "00";
               case g_seg is
                  when G_GAP4A => nxt(80, G_SYNC0);
                  when G_SYNC0 => v_b := x"00"; nxt(12, G_IAM);
                  when G_IAM   => v_b := x"C2"; v_k := "10"; nxt(3, G_IAMFC);
                  when G_IAMFC => v_b := x"FC"; nxt(1, G_GAP1);
                  when G_GAP1  =>
                     if f_cnt = 0 then
                        nxt(50, G_GAP4B);
                     else
                        nxt(50, G_ISYNC);
                     end if;
                  when G_ISYNC => v_b := x"00"; nxt(12, G_IA1);
                  when G_IA1   => v_b := x"A1"; v_k := "01"; nxt(3, G_IFE);
                  when G_IFE   =>
                     v_b   := x"FE";
                     g_crc <= crc_upd(C_CRC_A1, x"FE");
                     nxt(1, G_ID);
                  when G_ID    =>
                     case g_n is
                        when 0      => v_b := v_id(31 downto 24);
                        when 1      => v_b := v_id(23 downto 16);
                        when 2      => v_b := v_id(15 downto 8);
                        when others => v_b := v_id(7 downto 0);
                     end case;
                     g_crc <= crc_upd(g_crc, v_b);
                     nxt(4, G_ICRC);
                  when G_ICRC  =>
                     if g_n = 0 then
                        v_b := std_logic_vector(g_crc(15 downto 8));
                     else
                        v_b := std_logic_vector(g_crc(7 downto 0));
                     end if;
                     nxt(2, G_GAP2);
                  when G_GAP2  => nxt(22, G_DSYNC);
                  when G_DSYNC => v_b := x"00"; nxt(12, G_DA1);
                  when G_DA1   => v_b := x"A1"; v_k := "01"; nxt(3, G_DFB);
                  when G_DFB   =>
                     v_b   := x"FB";
                     g_crc <= crc_upd(C_CRC_A1, x"FB");
                     nxt(1, G_DATA);
                  when G_DATA  =>
                     v_b   := r_ffill;
                     g_crc <= crc_upd(g_crc, v_b);
                     nxt(v_len, G_DCRC);
                  when G_DCRC  =>
                     if g_n = 0 then
                        v_b := std_logic_vector(g_crc(15 downto 8));
                     else
                        v_b := std_logic_vector(g_crc(7 downto 0));
                     end if;
                     nxt(2, G_GAP3);
                  when G_GAP3  =>
                     if g_n = f_gap - 1 then
                        g_n <= 0;
                        if g_sec + 1 >= f_cnt then
                           g_seg <= G_GAP4B;
                           g_end <= g_idx;          -- se paso del indice: acaba aqui
                        else
                           g_sec <= g_sec + 1;
                           g_seg <= G_ISYNC;
                        end if;
                     else
                        g_n <= g_n + 1;
                     end if;
                  when G_GAP4B =>
                     g_end <= g_idx;                -- 4E hasta que vuelve el indice
               end case;
               g_byte <= v_b;
               g_kind <= v_k;
            end if;
         end if;
      end if;
   end process p_gen;

   -- diagnostico: 16 palabras, la k en los bits 255-16k downto 240-16k
   stat_o <= std_logic_vector(n_req) &                                      -- 0
             std_logic_vector(n_err) &                                      -- 1
             err &                                                          -- 2
             std_logic_vector(n_ids) &                                      -- 3
             std_logic_vector(n_data) &                                     -- 4
             std_logic_vector(n_crc) &                                      -- 5
             std_logic_vector(n_recal) &                                    -- 6
             last_id(31 downto 16) & last_id(15 downto 0) &                 -- 7, 8
             '0' & cur_cyl & "00" & cur_ok & cur_side & side & wp & chg & spin &   -- 9
             '0' & head_cyl_i & std_logic_vector(to_unsigned(t_st'pos(st), 4)) &
                motor_i & sel_ok_i & head_ready_i & cap_on &                -- 10
             "000" & std_logic_vector(rx_cell) &                            -- 11
             std_logic_vector(idx_per) &                                    -- 12
             slot_ok(31 downto 16) & slot_ok(15 downto 0) &                 -- 13, 14
             std_logic_vector(n_wr);                                        -- 15

end architecture rtl;
