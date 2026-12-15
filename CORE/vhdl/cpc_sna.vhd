----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.4, Milestone 7): carga de instantaneas .SNA
--
-- Traslada al MEGA65 lo que hace Amstrad.sv (lineas 226-590) en el core de MiSTer: leer la
-- cabecera de la instantanea, volcar su memoria en la RAM del CPC con la maquina en reset, y al
-- soltar el reset dar un pulso de sna_load para que CPU, Gate Array, CRTC, PSG, PPI y MMU tomen
-- el estado guardado. Amstrad_motherboard ya tenia los puertos sna_* (atados a cero hasta la
-- v1.2); los modulos de dentro (T80, ga40010, UM6845R, YM2149, i8255, Amstrad_MMU) ya saben
-- cargar ese estado. No se toca nada del core original.
--
-- Formatos: versiones 1 y 2 (memoria en bruto tras la cabecera de 256 bytes) y version 3 (la
-- memoria va en bloques "MEM0"/"MEM1", comprimidos con el RLE de 0xE5 o sin comprimir si miden
-- 65.536 bytes). Igual que en MiSTer, solo se cargan los 128 KB del 6128: los bloques MEM2..MEM8
-- (ampliaciones de mas de 128 KB) se saltan. Una instantanea de 464 o 664 se carga sobre el 6128
-- tal cual; este core no cambia de modelo (eso es el Milestone 8).
--
-- v1.5 (M8): la cabecera dice para que modelo se hizo la instantanea (byte 0x6D desde la
-- version 2: 0 = 464, 1 = 664, 2 = 6128) y este bloque lo saca por sna_model_o, con el mismo
-- criterio que Amstrad.sv: mas de 64 KB de memoria es siempre un 6128, y una version 1 (sin ese
-- byte) no dice nada (sna_model_ok_o = '0': se queda el modelo del menu). main.vhd cambia de
-- modelo con el pulso de sna_load y vuelve al del menu con el siguiente reset.
--
-- COMO LLEGAN LOS BYTES. Por el mecanismo de carga manual de M2M (OPTM_G_LOAD_ROM): el Shell
-- escribe el fichero byte a byte en las ventanas de datos de este dispositivo y al final pone
-- el CSR en OK. A diferencia de las ROMs, el destino (la RAM del CPC) vive en el reloj del core,
-- asi que cada byte cruza de dominio con un xpm_cdc_handshake y QNICE espera (qnice_wait_o)
-- hasta que el core lo ha procesado del todo, incluida la expansion de una racha RLE. Por eso,
-- cuando llega el OK, la memoria ya esta entera: no hace falta ningun buffer.
--
-- QNICE puede mantener una escritura mas de un ciclo y el bus de M2M la repite; aqui eso
-- importaria (el analizador es secuencial), asi que solo se envia un byte si su posicion es
-- distinta de la del anterior.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity cpc_sna is
   port (
      -- QNICE (flanco de bajada)
      qnice_clk_i       : in  std_logic;
      qnice_rst_i       : in  std_logic;
      qnice_sel_i       : in  std_logic;                       -- dispositivo C_DEV_CPC_SNA
      qnice_addr_i      : in  std_logic_vector(27 downto 0);
      qnice_data_i      : in  std_logic_vector(15 downto 0);
      qnice_ce_i        : in  std_logic;
      qnice_we_i        : in  std_logic;
      qnice_data_o      : out std_logic_vector(15 downto 0);
      qnice_wait_o      : out std_logic;

      -- Core
      clk_main_i        : in  std_logic;
      hold_o            : out std_logic;                       -- '1' = CPC en reset
      ram_addr_o        : out std_logic_vector(16 downto 0);
      ram_data_o        : out std_logic_vector(7 downto 0);
      ram_we_o          : out std_logic;

      sna_load_o        : out std_logic;
      sna_cpu_dir_o     : out std_logic_vector(211 downto 0);
      sna_crtc_addr_o   : out std_logic_vector(4 downto 0);
      sna_crtc_regs_o   : out std_logic_vector(143 downto 0);
      sna_ga_inksel_o   : out std_logic_vector(4 downto 0);
      sna_ga_palette_o  : out std_logic_vector(135 downto 0);
      sna_ga_config_o   : out std_logic_vector(7 downto 0);
      sna_ram_config_o  : out std_logic_vector(7 downto 0);
      sna_rom_select_o  : out std_logic_vector(7 downto 0);
      sna_ppi_a_o       : out std_logic_vector(7 downto 0);
      sna_ppi_b_o       : out std_logic_vector(7 downto 0);
      sna_ppi_c_o       : out std_logic_vector(7 downto 0);
      sna_ppi_control_o : out std_logic_vector(7 downto 0);
      sna_psg_addr_o    : out std_logic_vector(3 downto 0);
      sna_psg_regs_o    : out std_logic_vector(127 downto 0);
      sna_model_o       : out std_logic_vector(1 downto 0);   -- v1.5: 00 6128, 01 664, 10 464
      sna_model_ok_o    : out std_logic                       -- '1' = la instantanea dice su modelo
   );
end entity cpc_sna;

architecture synthesis of cpc_sna is

   -- Protocolo CSR de M2M (M2M/rom/sysdef.asm, CRTROM_CSR_*)
   constant C_CSR_WINDOW     : std_logic_vector(15 downto 0) := x"FFFF";
   constant C_CSR_STATUS     : std_logic_vector(11 downto 0) := x"000";
   constant C_CSR_FS_LO      : std_logic_vector(11 downto 0) := x"001";
   constant C_CSR_FS_HI      : std_logic_vector(11 downto 0) := x"002";
   constant C_CSR_PARSEST    : std_logic_vector(11 downto 0) := x"010";
   constant C_CSR_PARSEE1    : std_logic_vector(11 downto 0) := x"011";

   constant C_REQ_IDLE       : std_logic_vector(3 downto 0) := "0000";
   constant C_REQ_LDNG       : std_logic_vector(3 downto 0) := "0001";
   constant C_REQ_ERR        : std_logic_vector(3 downto 0) := "0010";
   constant C_REQ_OK         : std_logic_vector(3 downto 0) := "0011";

   constant C_RESP_IDLE      : std_logic_vector(3 downto 0) := "0000";
   constant C_RESP_PARSING   : std_logic_vector(3 downto 0) := "0001";
   constant C_RESP_READY     : std_logic_vector(3 downto 0) := "0010";
   constant C_RESP_ERROR     : std_logic_vector(3 downto 0) := "0011";

   constant C_ERR_NOT_SNA    : string := "Not a CPC snapshot";
   constant C_SIGNATURE      : string := "MV - SNA";

   ----------------------------------------------------------------------------------------------
   -- Lado QNICE
   ----------------------------------------------------------------------------------------------
   signal q_status           : std_logic_vector(3 downto 0) := C_REQ_IDLE;
   signal q_file_size        : std_logic_vector(22 downto 0) := (others => '0');
   signal q_is_csr           : std_logic;
   signal q_data_wr          : std_logic;
   signal q_offset           : unsigned(19 downto 0);
   signal q_is_new           : std_logic;
   signal q_first            : std_logic := '1';
   signal q_last_off         : unsigned(19 downto 0) := (others => '0');
   signal q_busy             : std_logic := '0';
   signal q_send             : std_logic := '0';
   signal q_rcv              : std_logic;
   signal q_payload          : std_logic_vector(27 downto 0) := (others => '0');
   signal q_done             : std_logic;
   signal q_err              : std_logic;

   ----------------------------------------------------------------------------------------------
   -- Lado del core
   ----------------------------------------------------------------------------------------------
   signal m_status_sync      : std_logic_vector(3 downto 0);
   signal m_status_d         : std_logic_vector(3 downto 0) := C_REQ_IDLE;
   signal m_status           : std_logic_vector(3 downto 0) := C_REQ_IDLE;   -- filtrado: estable 2 ciclos

   signal m_req              : std_logic;
   signal m_ack              : std_logic := '0';
   signal m_payload          : std_logic_vector(27 downto 0);

   type t_phase is (PH_IDLE, PH_LOADING, PH_APPLY, PH_DONE);
   signal phase              : t_phase := PH_IDLE;
   signal apply_cnt          : unsigned(2 downto 0) := (others => '0');
   signal apply_load         : std_logic := '0';   -- '0' = sin sna_load (instantanea rechazada)
   signal m_done             : std_logic := '0';
   signal m_err              : std_logic := '0';
   signal hold_r             : std_logic := '0';

   type t_ev is (EV_WAIT, EV_PROC, EV_RUN, EV_ACK);
   signal ev                 : t_ev := EV_WAIT;
   signal ev_off             : unsigned(19 downto 0) := (others => '0');
   signal ev_byte            : std_logic_vector(7 downto 0) := (others => '0');

   signal sig_ok             : std_logic := '0';
   signal mem_size           : unsigned(15 downto 0) := to_unsigned(64, 16);
   signal r_version          : unsigned(7 downto 0) := (others => '0');   -- v1.5: byte 0x10
   signal r_model            : unsigned(7 downto 0) := (others => '0');   -- v1.5: byte 0x6D
   signal chunk_start        : unsigned(19 downto 0);

   signal chunk_name         : std_logic_vector(31 downto 0) := (others => '0');
   signal chunk_len          : std_logic_vector(31 downto 0) := (others => '0');
   signal chunk_rem          : unsigned(31 downto 0) := (others => '0');
   signal chunk_hdr          : unsigned(2 downto 0) := (others => '0');
   signal chunk_data         : std_logic := '0';
   signal chunk_mem          : std_logic := '0';
   signal chunk_rle          : std_logic := '0';
   signal chunk_bank         : std_logic := '0';
   signal chunk_out          : unsigned(15 downto 0) := (others => '0');
   signal rle_state          : unsigned(1 downto 0) := (others => '0');

   signal run_addr           : unsigned(16 downto 0) := (others => '0');
   signal run_count          : unsigned(7 downto 0) := (others => '0');
   signal run_value          : std_logic_vector(7 downto 0) := (others => '0');

   signal r_cpu_dir          : std_logic_vector(211 downto 0) := (others => '0');
   signal r_crtc_addr        : std_logic_vector(4 downto 0) := (others => '0');
   signal r_crtc_regs        : std_logic_vector(143 downto 0) := (others => '0');
   signal r_ga_inksel        : std_logic_vector(4 downto 0) := (others => '0');
   signal r_ga_palette       : std_logic_vector(135 downto 0) := (others => '0');
   signal r_ga_config        : std_logic_vector(7 downto 0) := (others => '0');
   signal r_ram_config       : std_logic_vector(7 downto 0) := (others => '0');
   signal r_rom_select       : std_logic_vector(7 downto 0) := (others => '0');
   signal r_ppi_a            : std_logic_vector(7 downto 0) := (others => '0');
   signal r_ppi_b            : std_logic_vector(7 downto 0) := (others => '0');
   signal r_ppi_c            : std_logic_vector(7 downto 0) := (others => '0');
   signal r_ppi_control      : std_logic_vector(7 downto 0) := x"9B";
   signal r_psg_addr         : std_logic_vector(3 downto 0) := (others => '0');
   signal r_psg_regs         : std_logic_vector(127 downto 0) := (others => '0');

   signal ram_addr           : unsigned(16 downto 0) := (others => '0');
   signal ram_data           : std_logic_vector(7 downto 0) := (others => '0');
   signal ram_we             : std_logic := '0';

   pure function str2data(str : string; index : integer) return std_logic_vector is
   begin
      if index + 1 <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(index + 1)), 16));
      else
         return x"0000";
      end if;
   end function str2data;

   pure function chr(c : character) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned(character'pos(c), 8));
   end function chr;

begin

   ----------------------------------------------------------------------------------------------
   -- QNICE: CSR y envio de bytes al core
   ----------------------------------------------------------------------------------------------

   q_is_csr  <= '1' when qnice_addr_i(27 downto 12) = C_CSR_WINDOW else '0';
   q_offset  <= unsigned(qnice_addr_i(19 downto 0));
   q_data_wr <= '1' when qnice_sel_i = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and
                         unsigned(qnice_addr_i(27 downto 20)) = 0
                else '0';
   q_is_new  <= '1' when q_first = '1' or q_offset /= q_last_off else '0';

   -- QNICE espera mientras haya un byte en vuelo, y tambien en el mismo ciclo en que aparece
   -- uno nuevo (se recoge en el flanco de bajada y a partir de ahi lo sostiene q_busy).
   qnice_wait_o <= q_data_wr and (q_busy or q_is_new);

   p_qnice : process (qnice_clk_i)
   begin
      if falling_edge(qnice_clk_i) then
         if q_busy = '0' then
            if q_data_wr = '1' and q_is_new = '1' then
               q_payload  <= std_logic_vector(q_offset) & qnice_data_i(7 downto 0);
               q_send     <= '1';
               q_busy     <= '1';
               q_last_off <= q_offset;
               q_first    <= '0';
            end if;
         elsif q_send = '1' then
            if q_rcv = '1' then           -- el core ya ha procesado el byte
               q_send <= '0';
            end if;
         elsif q_rcv = '0' then           -- fin del saludo de cuatro fases
            q_busy <= '0';
         end if;

         if qnice_sel_i = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and q_is_csr = '1' then
            case qnice_addr_i(11 downto 0) is
               when C_CSR_STATUS =>
                  q_status <= qnice_data_i(3 downto 0);
                  if qnice_data_i(3 downto 0) = C_REQ_LDNG then
                     q_first <= '1';
                  end if;
               when C_CSR_FS_LO =>
                  q_file_size(15 downto 0)  <= qnice_data_i;
               when C_CSR_FS_HI =>
                  q_file_size(22 downto 16) <= qnice_data_i(6 downto 0);
               when others =>
                  null;
            end case;
         end if;

         if qnice_rst_i = '1' then
            q_status <= C_REQ_IDLE;
            q_first  <= '1';
         end if;
      end if;
   end process p_qnice;

   p_qnice_read : process (all)
      variable idx : natural range 0 to 4095;
   begin
      qnice_data_o <= x"0000";
      idx := to_integer(unsigned(qnice_addr_i(11 downto 0)));
      if q_is_csr = '1' then
         case qnice_addr_i(11 downto 0) is
            when C_CSR_STATUS  => qnice_data_o <= x"000" & q_status;
            when C_CSR_FS_LO   => qnice_data_o <= q_file_size(15 downto 0);
            when C_CSR_FS_HI   => qnice_data_o <= "000000000" & q_file_size(22 downto 16);
            when C_CSR_PARSEST =>
               if q_status = C_REQ_OK then
                  if q_done = '0' then
                     qnice_data_o <= x"000" & C_RESP_PARSING;
                  elsif q_err = '1' then
                     qnice_data_o <= x"000" & C_RESP_ERROR;
                  else
                     qnice_data_o <= x"000" & C_RESP_READY;
                  end if;
               else
                  qnice_data_o <= x"000" & C_RESP_IDLE;
               end if;
            when C_CSR_PARSEE1 => qnice_data_o <= x"000" & "000" & q_err;
            when others =>
               if idx >= 16#100# and idx < 16#100# + 32 then
                  qnice_data_o <= str2data(C_ERR_NOT_SNA, idx - 16#100#);
               end if;
         end case;
      end if;
   end process p_qnice_read;

   ----------------------------------------------------------------------------------------------
   -- Cruces de dominio
   ----------------------------------------------------------------------------------------------

   -- Cada byte, con su posicion en el fichero. dest_ack lo da el core cuando ha terminado con
   -- el (DEST_EXT_HSK = 1), y hasta entonces QNICE espera.
   i_cdc_byte : xpm_cdc_handshake
      generic map (
         DEST_EXT_HSK   => 1,
         DEST_SYNC_FF   => 2,
         SRC_SYNC_FF    => 2,
         WIDTH          => 28
      )
      port map (
         src_clk  => qnice_clk_i,
         src_in   => q_payload,
         src_send => q_send,
         src_rcv  => q_rcv,
         dest_clk => clk_main_i,
         dest_req => m_req,
         dest_ack => m_ack,
         dest_out => m_payload
      ); -- i_cdc_byte

   i_cdc_status : xpm_cdc_array_single
      generic map (
         WIDTH => 4
      )
      port map (
         src_clk  => qnice_clk_i,
         src_in   => q_status,
         dest_clk => clk_main_i,
         dest_out => m_status_sync
      ); -- i_cdc_status

   -- m_err se fija al menos 5 ciclos antes que m_done (ver PH_APPLY), asi que cuando QNICE ve
   -- done, err ya es el bueno aunque los dos bits crucen por separado.
   i_cdc_result : xpm_cdc_array_single
      generic map (
         WIDTH => 2
      )
      port map (
         src_clk     => clk_main_i,
         src_in(0)   => m_done,
         src_in(1)   => m_err,
         dest_clk    => qnice_clk_i,
         dest_out(0) => q_done,
         dest_out(1) => q_err
      ); -- i_cdc_result

   ----------------------------------------------------------------------------------------------
   -- Core: fases de la carga y analizador
   ----------------------------------------------------------------------------------------------

   -- Fin de la memoria en bruto: 0x100 + min(tamano, 128 KB). Una version 3 comprimida dice 0 KB.
   chunk_start <= to_unsigned(16#100#, 20) + shift_left(resize(mem_size, 20), 10) when mem_size < 128 else
                  to_unsigned(16#100# + 128 * 1024, 20);

   p_main : process (clk_main_i)
      variable v_off     : natural range 0 to 255;
      variable v_rem     : unsigned(31 downto 0);
      variable v_len     : std_logic_vector(31 downto 0);
      variable v_name    : std_logic_vector(31 downto 0);
      variable v_ram_off : unsigned(19 downto 0);
   begin
      if rising_edge(clk_main_i) then
         ram_we <= '0';

         -- El estado del CSR solo cuenta cuando lleva dos ciclos igual: los cuatro bits cruzan
         -- por separado y un paso LDNG -> ERR podria verse un instante como OK.
         m_status_d <= m_status_sync;
         if m_status_d = m_status_sync then
            m_status <= m_status_sync;
         end if;

         -------------------------------------------------------------------------------------
         -- Fases
         -------------------------------------------------------------------------------------
         case phase is
            when PH_IDLE | PH_DONE =>
               if m_status = C_REQ_LDNG then
                  phase  <= PH_LOADING;
                  m_done <= '0';
                  m_err  <= '0';
               end if;

            when PH_LOADING =>
               if m_status = C_REQ_OK and ev = EV_WAIT and m_req = '0' then
                  phase     <= PH_APPLY;
                  apply_cnt <= to_unsigned(5, 3);
                  apply_load <= sig_ok;
                  m_err     <= not sig_ok;
               elsif m_status = C_REQ_ERR or m_status = C_REQ_IDLE then
                  -- carga abortada (fichero que no se pudo abrir o leer): soltar el reset
                  phase     <= PH_APPLY;
                  apply_cnt <= to_unsigned(5, 3);
                  apply_load <= '0';
                  m_err     <= '1';
               end if;

            when PH_APPLY =>
               if apply_cnt = 0 then
                  phase  <= PH_DONE;
                  m_done <= '1';
               else
                  apply_cnt <= apply_cnt - 1;
               end if;
         end case;

         -- Igual que Amstrad.sv: reset mientras apply_cnt > 2 (registrado), y sna_load justo en
         -- el primer ciclo sin reset.
         if phase = PH_LOADING or (phase = PH_APPLY and apply_cnt > 2) then
            hold_r <= '1';
         else
            hold_r <= '0';
         end if;

         -------------------------------------------------------------------------------------
         -- Bytes del fichero
         -------------------------------------------------------------------------------------
         case ev is
            when EV_WAIT =>
               if m_req = '1' and m_ack = '0' then
                  ev_off  <= unsigned(m_payload(27 downto 8));
                  ev_byte <= m_payload(7 downto 0);
                  ev      <= EV_PROC;
               end if;

            when EV_PROC =>
               ev <= EV_ACK;

               if ev_off = 0 then
                  -- principio de fichero: valores por defecto, como Amstrad.sv:458-479
                  r_cpu_dir     <= (others => '0');
                  r_crtc_regs   <= (others => '0');
                  r_ga_palette  <= (others => '0');
                  r_psg_regs    <= (others => '0');
                  r_ppi_control <= x"9B";
                  mem_size      <= to_unsigned(64, 16);
                  r_version     <= (others => '0');
                  r_model       <= (others => '0');
                  chunk_name    <= (others => '0');
                  chunk_len     <= (others => '0');
                  chunk_rem     <= (others => '0');
                  chunk_hdr     <= (others => '0');
                  chunk_data    <= '0';
                  chunk_mem     <= '0';
                  chunk_rle     <= '0';
                  chunk_out     <= (others => '0');
                  rle_state     <= (others => '0');
                  sig_ok        <= '1';
                  if ev_byte /= chr(C_SIGNATURE(1)) then
                     sig_ok <= '0';
                  end if;

               elsif ev_off < 16#100# then
                  v_off := to_integer(ev_off(7 downto 0));

                  if v_off < 8 then
                     if ev_byte /= chr(C_SIGNATURE(v_off + 1)) then
                        sig_ok <= '0';
                     end if;
                  end if;

                  -- Mapa de la cabecera: Amstrad.sv:392-456
                  case v_off is
                     when 16#11# => r_cpu_dir(15 downto 8)    <= ev_byte;    -- F
                     when 16#12# => r_cpu_dir(7 downto 0)     <= ev_byte;    -- A
                     when 16#13# => r_cpu_dir(87 downto 80)   <= ev_byte;    -- C
                     when 16#14# => r_cpu_dir(95 downto 88)   <= ev_byte;    -- B
                     when 16#15# => r_cpu_dir(103 downto 96)  <= ev_byte;    -- E
                     when 16#16# => r_cpu_dir(111 downto 104) <= ev_byte;    -- D
                     when 16#17# => r_cpu_dir(119 downto 112) <= ev_byte;    -- L
                     when 16#18# => r_cpu_dir(127 downto 120) <= ev_byte;    -- H
                     when 16#19# => r_cpu_dir(47 downto 40)   <= ev_byte;    -- R
                     when 16#1A# => r_cpu_dir(39 downto 32)   <= ev_byte;    -- I
                     when 16#1B# => r_cpu_dir(210)            <= ev_byte(0); -- IFF1
                     when 16#1C# => r_cpu_dir(211)            <= ev_byte(0); -- IFF2
                     when 16#1D# => r_cpu_dir(135 downto 128) <= ev_byte;    -- IX bajo
                     when 16#1E# => r_cpu_dir(143 downto 136) <= ev_byte;    -- IX alto
                     when 16#1F# => r_cpu_dir(199 downto 192) <= ev_byte;    -- IY bajo
                     when 16#20# => r_cpu_dir(207 downto 200) <= ev_byte;    -- IY alto
                     when 16#21# => r_cpu_dir(55 downto 48)   <= ev_byte;    -- SP bajo
                     when 16#22# => r_cpu_dir(63 downto 56)   <= ev_byte;    -- SP alto
                     when 16#23# => r_cpu_dir(71 downto 64)   <= ev_byte;    -- PC bajo
                     when 16#24# => r_cpu_dir(79 downto 72)   <= ev_byte;    -- PC alto
                     when 16#25# => r_cpu_dir(209 downto 208) <= ev_byte(1 downto 0); -- IM
                     when 16#26# => r_cpu_dir(31 downto 24)   <= ev_byte;    -- F'
                     when 16#27# => r_cpu_dir(23 downto 16)   <= ev_byte;    -- A'
                     when 16#28# => r_cpu_dir(151 downto 144) <= ev_byte;    -- C'
                     when 16#29# => r_cpu_dir(159 downto 152) <= ev_byte;    -- B'
                     when 16#2A# => r_cpu_dir(167 downto 160) <= ev_byte;    -- E'
                     when 16#2B# => r_cpu_dir(175 downto 168) <= ev_byte;    -- D'
                     when 16#2C# => r_cpu_dir(183 downto 176) <= ev_byte;    -- L'
                     when 16#2D# => r_cpu_dir(191 downto 184) <= ev_byte;    -- H'
                     when 16#2E# => r_ga_inksel   <= ev_byte(4 downto 0);
                     when 16#40# => r_ga_config   <= ev_byte;
                     when 16#41# => r_ram_config  <= ev_byte;
                     when 16#42# => r_crtc_addr   <= ev_byte(4 downto 0);
                     when 16#55# => r_rom_select  <= ev_byte;
                     when 16#56# => r_ppi_a       <= ev_byte;
                     when 16#57# => r_ppi_b       <= ev_byte;
                     when 16#58# => r_ppi_c       <= ev_byte;
                     when 16#59# => r_ppi_control <= ev_byte;
                     when 16#5A# => r_psg_addr    <= ev_byte(3 downto 0);
                     when 16#10# => r_version <= unsigned(ev_byte);
                     when 16#6D# => r_model   <= unsigned(ev_byte);
                     when 16#6B# => mem_size(7 downto 0)  <= unsigned(ev_byte);
                     when 16#6C# => mem_size(15 downto 8) <= unsigned(ev_byte);
                     when others => null;
                  end case;

                  for i in 0 to 16 loop       -- tintas 0-15 y borde
                     if v_off = 16#2F# + i then
                        r_ga_palette(i * 8 + 7 downto i * 8) <= ev_byte;
                     end if;
                  end loop;
                  for i in 0 to 17 loop       -- registros R0-R17 del CRTC
                     if v_off = 16#43# + i then
                        r_crtc_regs(i * 8 + 7 downto i * 8) <= ev_byte;
                     end if;
                  end loop;
                  for i in 0 to 15 loop       -- registros del PSG
                     if v_off = 16#5B# + i then
                        r_psg_regs(i * 8 + 7 downto i * 8) <= ev_byte;
                     end if;
                  end loop;

               elsif ev_off < chunk_start then
                  -- versiones 1 y 2: la memoria en bruto, a partir de 0x100
                  v_ram_off := ev_off - 16#100#;
                  if phase = PH_LOADING then
                     ram_addr <= v_ram_off(16 downto 0);
                     ram_data <= ev_byte;
                     ram_we   <= '1';
                  end if;

               else
                  -- version 3: bloques con cabecera de 8 bytes (nombre de 4, longitud de 4)
                  if chunk_data = '0' then
                     case to_integer(chunk_hdr) is
                        when 0 => chunk_name(31 downto 24) <= ev_byte;
                        when 1 => chunk_name(23 downto 16) <= ev_byte;
                        when 2 => chunk_name(15 downto 8)  <= ev_byte;
                        when 3 => chunk_name(7 downto 0)   <= ev_byte;
                        when 4 => chunk_len(7 downto 0)    <= ev_byte;
                        when 5 => chunk_len(15 downto 8)   <= ev_byte;
                        when 6 => chunk_len(23 downto 16)  <= ev_byte;
                        when others =>
                           v_name := chunk_name;
                           v_len  := ev_byte & chunk_len(23 downto 0);
                           chunk_len  <= v_len;
                           chunk_rem  <= unsigned(v_len);
                           if unsigned(v_len) /= 0 then
                              chunk_data <= '1';
                           end if;
                           -- solo MEM0 (RAM base) y MEM1 (los otros 64 KB del 6128)
                           if v_name(31 downto 8) = chr('M') & chr('E') & chr('M') and
                              (v_name(7 downto 0) = chr('0') or v_name(7 downto 0) = chr('1')) then
                              chunk_mem <= '1';
                           else
                              chunk_mem <= '0';
                           end if;
                           -- un bloque de exactamente 64 KB va sin comprimir
                           if unsigned(v_len) /= 65536 then
                              chunk_rle <= '1';
                           else
                              chunk_rle <= '0';
                           end if;
                           chunk_bank <= v_name(0);
                           chunk_out  <= (others => '0');
                           rle_state  <= (others => '0');
                     end case;
                     chunk_hdr <= chunk_hdr + 1;

                  else
                     v_rem := chunk_rem - 1;
                     chunk_rem <= v_rem;

                     if chunk_mem = '1' and phase = PH_LOADING then
                        if chunk_rle = '0' then
                           ram_addr  <= chunk_bank & chunk_out;
                           ram_data  <= ev_byte;
                           ram_we    <= '1';
                           chunk_out <= chunk_out + 1;
                        else
                           case to_integer(rle_state) is
                              when 0 =>
                                 if ev_byte = x"E5" then
                                    rle_state <= to_unsigned(1, 2);
                                 else
                                    ram_addr  <= chunk_bank & chunk_out;
                                    ram_data  <= ev_byte;
                                    ram_we    <= '1';
                                    chunk_out <= chunk_out + 1;
                                 end if;
                              when 1 =>
                                 if ev_byte = x"00" then     -- E5 00 = un E5 literal
                                    ram_addr  <= chunk_bank & chunk_out;
                                    ram_data  <= x"E5";
                                    ram_we    <= '1';
                                    chunk_out <= chunk_out + 1;
                                    rle_state <= to_unsigned(0, 2);
                                 else                        -- E5 n v = n veces v
                                    run_count <= unsigned(ev_byte);
                                    rle_state <= to_unsigned(2, 2);
                                 end if;
                              when others =>
                                 run_value <= ev_byte;
                                 run_addr  <= chunk_bank & chunk_out;
                                 chunk_out <= chunk_out + run_count;
                                 rle_state <= to_unsigned(0, 2);
                                 ev        <= EV_RUN;       -- la racha se escribe antes de soltar a QNICE
                           end case;
                        end if;
                     end if;

                     if v_rem = 0 then
                        chunk_data <= '0';
                        chunk_hdr  <= (others => '0');
                        chunk_name <= (others => '0');
                        chunk_len  <= (others => '0');
                        chunk_mem  <= '0';
                        chunk_rle  <= '0';
                        -- rle_state no hace falta tocarlo: se pone a 0 con la cabecera del
                        -- siguiente bloque; una racha pendiente ya la lleva EV_RUN
                     end if;
                  end if;
               end if;

            when EV_RUN =>
               if run_count = 0 then
                  ev <= EV_ACK;
               else
                  ram_addr  <= run_addr;
                  ram_data  <= run_value;
                  ram_we    <= '1';
                  run_addr(15 downto 0) <= run_addr(15 downto 0) + 1;   -- dentro del mismo banco de 64 KB
                  run_count <= run_count - 1;
               end if;

            when EV_ACK =>
               m_ack <= '1';
               if m_req = '0' then
                  m_ack <= '0';
                  ev    <= EV_WAIT;
               end if;
         end case;
      end if;
   end process p_main;

   hold_o      <= hold_r;
   sna_load_o  <= '1' when phase = PH_APPLY and apply_cnt = 1 and apply_load = '1' else '0';

   ram_addr_o  <= std_logic_vector(ram_addr);
   ram_data_o  <= ram_data;
   ram_we_o    <= ram_we;

   sna_cpu_dir_o     <= r_cpu_dir;
   sna_crtc_addr_o   <= r_crtc_addr;
   sna_crtc_regs_o   <= r_crtc_regs;
   sna_ga_inksel_o   <= r_ga_inksel;
   sna_ga_palette_o  <= r_ga_palette;
   sna_ga_config_o   <= r_ga_config;
   sna_ram_config_o  <= r_ram_config;
   sna_rom_select_o  <= r_rom_select;
   sna_ppi_a_o       <= r_ppi_a;
   sna_ppi_b_o       <= r_ppi_b;
   sna_ppi_c_o       <= r_ppi_c;
   sna_ppi_control_o <= r_ppi_control;
   sna_psg_addr_o    <= r_psg_addr;
   sna_psg_regs_o    <= r_psg_regs;

   -- v1.5 (M8): modelo de la instantanea (Amstrad.sv, bytes 0x6C y 0x6D). Los Plus (4, 5, 6)
   -- y los valores desconocidos se cargan como 6128, que es el que tiene el mapa de 128 KB.
   sna_model_o    <= "00" when mem_size > 64 else
                     "10" when r_model = 0 else
                     "01" when r_model = 1 else
                     "00";
   sna_model_ok_o <= '1' when mem_size > 64 or r_version >= 2 else '0';

end architecture synthesis;
