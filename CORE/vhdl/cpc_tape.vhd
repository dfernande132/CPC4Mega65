----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.4, Milestone 7): el casete, con ficheros .CDT
--
-- La cinta se reproduce con el mismo tzxplayer.vhd que usa el core de MiSTer, con los mismos
-- tiempos de pulso para el CPC (Amstrad.sv:690-710). Lo que cambia es de donde salen los bytes:
-- en MiSTer de la SDRAM, aqui de la HyperRAM del MEGA65, porque un .CDT puede medir varios
-- cientos de KB y la BRAM que queda se reserva para lo que de verdad la necesita.
--
-- Tres dominios de reloj, como en el cargador de cartuchos del C64MEGA65 (sw_cartridge_wrapper),
-- del que se copia la estructura:
--
--   QNICE  (50 MHz, flanco de bajada): el Shell escribe el fichero por el mecanismo de carga
--          manual de M2M (OPTM_G_LOAD_ROM). Las ventanas de datos van a la HyperRAM por
--          qnice2hyperram + avm_fifo; la ventana 0xFFFF es el CSR. Se comprueba la firma
--          "ZXTape!" de la cabecera al vuelo.
--   HyperRAM (100 MHz): avm_arbit reparte la HyperRAM del core entre la escritura del Shell y el
--          lector de la cinta.
--   Core   (64 MHz): tzxplayer. Cada vez que pide un byte se cruza la direccion a la HyperRAM con
--          un xpm_cdc_handshake, se lee la palabra y el byte vuelve por otro.
--
-- La cinta vive en la mitad alta de la HyperRAM (C_HMAP_TAPE en globals.vhd: 3 MB a partir de
-- 4 MB; desde v1.5 el ultimo MB es del cartucho); la mitad baja es del framework (el escalador de HDMI).
--
-- Rebobinado: al cargar una cinta nueva y en cada reset del CPC. La cinta NO se expulsa con el
-- reset (Amstrad.sv si lo hace); solo vuelve al principio.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity cpc_tape is
   generic (
      G_BASE_ADDRESS : std_logic_vector(21 downto 0)          -- direccion de PALABRA en la HyperRAM
   );
   port (
      -- QNICE
      qnice_clk_i          : in  std_logic;
      qnice_rst_i          : in  std_logic;
      qnice_sel_i          : in  std_logic;                    -- dispositivo C_DEV_CPC_TAPE
      qnice_addr_i         : in  std_logic_vector(27 downto 0);
      qnice_data_i         : in  std_logic_vector(15 downto 0);
      qnice_ce_i           : in  std_logic;
      qnice_we_i           : in  std_logic;
      qnice_data_o         : out std_logic_vector(15 downto 0);
      qnice_wait_o         : out std_logic;

      -- Core
      main_clk_i           : in  std_logic;
      main_rewind_i        : in  std_logic;                    -- reset del CPC
      main_motor_i         : in  std_logic;                    -- rele del motor (PPI puerto C bit 4)
      main_read_o          : out std_logic;                    -- senal de la cinta hacia el PPI
      main_running_o       : out std_logic;                    -- la cinta esta girando

      -- HyperRAM (puerto del core en mega65.vhd)
      hr_clk_i             : in  std_logic;
      hr_rst_i             : in  std_logic;
      hr_write_o           : out std_logic;
      hr_read_o            : out std_logic;
      hr_address_o         : out std_logic_vector(31 downto 0);
      hr_writedata_o       : out std_logic_vector(15 downto 0);
      hr_byteenable_o      : out std_logic_vector(1 downto 0);
      hr_burstcount_o      : out std_logic_vector(7 downto 0);
      hr_readdata_i        : in  std_logic_vector(15 downto 0);
      hr_readdatavalid_i   : in  std_logic;
      hr_waitrequest_i     : in  std_logic
   );
end entity cpc_tape;

architecture synthesis of cpc_tape is

   -- Protocolo CSR de M2M (M2M/rom/sysdef.asm, CRTROM_CSR_*)
   constant C_CSR_WINDOW     : std_logic_vector(15 downto 0) := x"FFFF";
   constant C_CSR_STATUS     : std_logic_vector(11 downto 0) := x"000";
   constant C_CSR_FS_LO      : std_logic_vector(11 downto 0) := x"001";
   constant C_CSR_FS_HI      : std_logic_vector(11 downto 0) := x"002";
   constant C_CSR_PARSEST    : std_logic_vector(11 downto 0) := x"010";
   constant C_CSR_PARSEE1    : std_logic_vector(11 downto 0) := x"011";

   constant C_REQ_IDLE       : std_logic_vector(3 downto 0) := "0000";
   constant C_REQ_LDNG       : std_logic_vector(3 downto 0) := "0001";
   constant C_REQ_OK         : std_logic_vector(3 downto 0) := "0011";

   constant C_RESP_IDLE      : std_logic_vector(3 downto 0) := "0000";
   constant C_RESP_READY     : std_logic_vector(3 downto 0) := "0010";
   constant C_RESP_ERROR     : std_logic_vector(3 downto 0) := "0011";

   constant C_MAX_SIZE       : natural := 3 * 1024 * 1024;     -- 3 MB (v1.5: el ultimo MB es del cartucho)
   constant C_SIGNATURE      : string  := "ZXTape!";
   constant C_ERR_NOT_TAPE   : string  := "Not a CDT/TZX tape";
   constant C_ERR_TOO_BIG    : string  := "Tape larger than 3 MB";

   ----------------------------------------------------------------------------------------------
   -- QNICE
   ----------------------------------------------------------------------------------------------
   signal q_status           : std_logic_vector(3 downto 0) := C_REQ_IDLE;
   signal q_file_size        : unsigned(22 downto 0) := (others => '0');
   signal q_sig_bad          : std_logic := '0';
   signal q_too_big          : std_logic := '0';
   signal q_error            : std_logic;
   signal q_is_csr           : std_logic;
   signal q_is_data          : std_logic;
   signal q_hr_ce            : std_logic;
   signal q_hr_wait          : std_logic;
   signal q_hr_addr          : std_logic_vector(31 downto 0);
   signal q_hr_byteenable    : std_logic_vector(1 downto 0);
   signal q_hr_data          : std_logic_vector(15 downto 0);
   signal q_ready            : std_logic;

   signal q_avm_write        : std_logic;
   signal q_avm_read         : std_logic;
   signal q_avm_address      : std_logic_vector(31 downto 0);
   signal q_avm_writedata    : std_logic_vector(15 downto 0);
   signal q_avm_byteenable   : std_logic_vector(1 downto 0);
   signal q_avm_burstcount   : std_logic_vector(7 downto 0);
   signal q_avm_readdata     : std_logic_vector(15 downto 0);
   signal q_avm_readdatavalid: std_logic;
   signal q_avm_waitrequest  : std_logic;

   ----------------------------------------------------------------------------------------------
   -- HyperRAM
   ----------------------------------------------------------------------------------------------
   signal h_qn_write         : std_logic;
   signal h_qn_read          : std_logic;
   signal h_qn_address       : std_logic_vector(31 downto 0);
   signal h_qn_writedata     : std_logic_vector(15 downto 0);
   signal h_qn_byteenable    : std_logic_vector(1 downto 0);
   signal h_qn_burstcount    : std_logic_vector(7 downto 0);
   signal h_qn_readdata      : std_logic_vector(15 downto 0);
   signal h_qn_readdatavalid : std_logic;
   signal h_qn_waitrequest   : std_logic;

   signal h_rd_read          : std_logic := '0';
   signal h_rd_address       : std_logic_vector(31 downto 0) := (others => '0');
   signal h_rd_readdata      : std_logic_vector(15 downto 0);
   signal h_rd_readdatavalid : std_logic;
   signal h_rd_waitrequest   : std_logic;

   type t_hr_state is (H_IDLE, H_CMD, H_DATA, H_RESP);
   signal h_state            : t_hr_state := H_IDLE;
   signal h_req              : std_logic;
   signal h_req_addr         : std_logic_vector(22 downto 0);
   signal h_odd              : std_logic := '0';
   signal h_byte             : std_logic_vector(7 downto 0) := (others => '0');
   signal h_send             : std_logic := '0';
   -- Peticion que llega mientras el lector aun cierra el saludo de la respuesta anterior
   -- (H_RESP). El lado del core da la respuesta por buena en cuanto la recibe, sin esperar a
   -- que el saludo de cuatro fases termine aqui, asi que su siguiente peticion puede llegar
   -- antes de que este proceso vuelva a H_IDLE. h_req es un pulso de un ciclo: sin este
   -- registro se perderia y la cinta se pararia para siempre (visto en simulacion).
   signal h_pend             : std_logic := '0';
   signal h_rcv              : std_logic;

   ----------------------------------------------------------------------------------------------
   -- Core
   ----------------------------------------------------------------------------------------------
   signal m_cdc_out          : std_logic_vector(27 downto 0);
   signal m_status_sync      : std_logic_vector(3 downto 0);
   signal m_status_d         : std_logic_vector(3 downto 0) := C_REQ_IDLE;
   signal m_status           : std_logic_vector(3 downto 0) := C_REQ_IDLE;
   signal m_len              : unsigned(22 downto 0);
   signal m_ready_sync       : std_logic;
   signal m_ready            : std_logic;

   signal m_restart          : std_logic := '1';
   signal m_play_addr        : unsigned(22 downto 0) := (others => '0');
   signal m_tzx_req          : std_logic;
   signal m_tzx_ack          : std_logic := '0';
   signal m_tzx_data         : std_logic_vector(7 downto 0) := (others => '0');

   type t_main_state is (M_IDLE, M_REQ, M_WAIT);
   signal m_state            : t_main_state := M_IDLE;
   signal m_send             : std_logic := '0';
   signal m_rcv              : std_logic;
   signal m_resp             : std_logic;
   signal m_resp_byte        : std_logic_vector(7 downto 0);
   signal m_got              : std_logic := '0';   -- respuesta recibida
   signal m_stale            : std_logic := '0';   -- '1' = hubo rebobinado con una lectura en vuelo

   pure function str2data(str : string; index : integer) return std_logic_vector is
   begin
      if index + 1 <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(index + 1)), 16));
      else
         return x"0000";
      end if;
   end function str2data;

begin

   ----------------------------------------------------------------------------------------------
   -- QNICE: CSR, firma y escritura en la HyperRAM
   ----------------------------------------------------------------------------------------------

   q_is_csr  <= '1' when qnice_addr_i(27 downto 12) = C_CSR_WINDOW else '0';
   q_is_data <= '1' when unsigned(qnice_addr_i(27 downto 22)) = 0 else '0';
   q_error   <= q_sig_bad or q_too_big;
   q_ready   <= '1' when q_status = C_REQ_OK and q_error = '0' else '0';

   p_qnice : process (qnice_clk_i)
      variable v_off : natural range 0 to 7;
   begin
      if falling_edge(qnice_clk_i) then
         if qnice_sel_i = '1' and qnice_ce_i = '1' and qnice_we_i = '1' then
            if q_is_csr = '1' then
               case qnice_addr_i(11 downto 0) is
                  when C_CSR_STATUS =>
                     q_status <= qnice_data_i(3 downto 0);
                     if qnice_data_i(3 downto 0) = C_REQ_LDNG then
                        q_sig_bad <= '0';
                        q_too_big <= '0';
                     elsif qnice_data_i(3 downto 0) = C_REQ_OK and q_file_size > C_MAX_SIZE then
                        q_too_big <= '1';
                     end if;
                  when C_CSR_FS_LO =>
                     q_file_size(15 downto 0)  <= unsigned(qnice_data_i);
                  when C_CSR_FS_HI =>
                     q_file_size(22 downto 16) <= unsigned(qnice_data_i(6 downto 0));
                  when others =>
                     null;
               end case;
            elsif q_is_data = '1' and unsigned(qnice_addr_i(21 downto 0)) < C_SIGNATURE'length then
               -- firma "ZXTape!": comparar un byte repetido no cambia nada
               v_off := to_integer(unsigned(qnice_addr_i(2 downto 0)));
               if qnice_data_i(7 downto 0) /= std_logic_vector(to_unsigned(character'pos(C_SIGNATURE(v_off + 1)), 8)) then
                  q_sig_bad <= '1';
               end if;
            end if;
         end if;

         if qnice_rst_i = '1' then
            q_status <= C_REQ_IDLE;
         end if;
      end if;
   end process p_qnice;

   -- v1.7 (auditoria A3-02): solo los primeros C_MAX_SIZE bytes llegan a la HyperRAM. La ventana de
   -- datos es de 4 MB y la cinta empieza en 4 MB, asi que sin este limite los bytes de 3 a 4 MB de
   -- una cinta demasiado grande caian en 7-8 MB (cartucho, Dandanator y cartucho de sistema) antes
   -- de que el "Tape larger than 3 MB" la rechazase. Igual que cpc_cart.vhd (pos < C_MAX_FILE).
   q_hr_ce         <= qnice_sel_i and qnice_ce_i and q_is_data and not q_is_csr
                      when unsigned(qnice_addr_i(21 downto 0)) < C_MAX_SIZE else '0';
   q_hr_addr       <= std_logic_vector(("0000000000" & unsigned(qnice_addr_i(22 downto 1))) +
                                       ("0000000000" & unsigned(G_BASE_ADDRESS)));
   q_hr_byteenable <= "10" when qnice_addr_i(0) = '1' else "01";

   p_qnice_read : process (all)
      variable idx : natural range 0 to 4095;
   begin
      qnice_data_o <= x"0000";
      qnice_wait_o <= '0';
      idx := to_integer(unsigned(qnice_addr_i(11 downto 0)));
      if qnice_ce_i = '1' then
         if q_is_csr = '1' then
            case qnice_addr_i(11 downto 0) is
               when C_CSR_STATUS  => qnice_data_o <= x"000" & q_status;
               when C_CSR_FS_LO   => qnice_data_o <= std_logic_vector(q_file_size(15 downto 0));
               when C_CSR_FS_HI   => qnice_data_o <= "000000000" & std_logic_vector(q_file_size(22 downto 16));
               when C_CSR_PARSEST =>
                  if q_status = C_REQ_OK then
                     if q_error = '1' then
                        qnice_data_o <= x"000" & C_RESP_ERROR;
                     else
                        qnice_data_o <= x"000" & C_RESP_READY;
                     end if;
                  else
                     qnice_data_o <= x"000" & C_RESP_IDLE;
                  end if;
               when C_CSR_PARSEE1 =>
                  qnice_data_o <= x"000" & "00" & q_too_big & q_sig_bad;
               when others =>
                  if idx >= 16#100# and idx < 16#100# + 32 then
                     if q_sig_bad = '1' then
                        qnice_data_o <= str2data(C_ERR_NOT_TAPE, idx - 16#100#);
                     else
                        qnice_data_o <= str2data(C_ERR_TOO_BIG, idx - 16#100#);
                     end if;
                  end if;
            end case;
         elsif q_is_data = '1' then
            -- v1.7 (A3-02): pasado C_MAX_SIZE no hay acceso a la HyperRAM, asi que tampoco espera
            if unsigned(qnice_addr_i(21 downto 0)) < C_MAX_SIZE then
               qnice_wait_o <= q_hr_wait;
            end if;
            if qnice_addr_i(0) = '1' then
               qnice_data_o <= x"00" & q_hr_data(15 downto 8);
            else
               qnice_data_o <= x"00" & q_hr_data(7 downto 0);
            end if;
         end if;
      end if;
   end process p_qnice_read;

   i_qnice2hyperram : entity work.qnice2hyperram
      port map (
         clk_i                 => qnice_clk_i,
         rst_i                 => qnice_rst_i,
         s_qnice_wait_o        => q_hr_wait,
         s_qnice_address_i     => q_hr_addr,
         s_qnice_cs_i          => q_hr_ce,
         s_qnice_write_i       => qnice_we_i,
         s_qnice_writedata_i   => qnice_data_i(7 downto 0) & qnice_data_i(7 downto 0),
         s_qnice_byteenable_i  => q_hr_byteenable,
         s_qnice_readdata_o    => q_hr_data,
         m_avm_write_o         => q_avm_write,
         m_avm_read_o          => q_avm_read,
         m_avm_address_o       => q_avm_address,
         m_avm_writedata_o     => q_avm_writedata,
         m_avm_byteenable_o    => q_avm_byteenable,
         m_avm_burstcount_o    => q_avm_burstcount,
         m_avm_readdata_i      => q_avm_readdata,
         m_avm_readdatavalid_i => q_avm_readdatavalid,
         m_avm_waitrequest_i   => q_avm_waitrequest
      ); -- i_qnice2hyperram

   i_avm_fifo_qnice : entity work.avm_fifo
      generic map (
         G_WR_DEPTH     => 16,
         G_RD_DEPTH     => 16,
         G_FILL_SIZE    => 1,
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16
      )
      port map (
         s_clk_i               => qnice_clk_i,
         s_rst_i               => qnice_rst_i,
         s_avm_waitrequest_o   => q_avm_waitrequest,
         s_avm_write_i         => q_avm_write,
         s_avm_read_i          => q_avm_read,
         s_avm_address_i       => q_avm_address,
         s_avm_writedata_i     => q_avm_writedata,
         s_avm_byteenable_i    => q_avm_byteenable,
         s_avm_burstcount_i    => q_avm_burstcount,
         s_avm_readdata_o      => q_avm_readdata,
         s_avm_readdatavalid_o => q_avm_readdatavalid,
         m_clk_i               => hr_clk_i,
         m_rst_i               => hr_rst_i,
         m_avm_waitrequest_i   => h_qn_waitrequest,
         m_avm_write_o         => h_qn_write,
         m_avm_read_o          => h_qn_read,
         m_avm_address_o       => h_qn_address,
         m_avm_writedata_o     => h_qn_writedata,
         m_avm_byteenable_o    => h_qn_byteenable,
         m_avm_burstcount_o    => h_qn_burstcount,
         m_avm_readdata_i      => h_qn_readdata,
         m_avm_readdatavalid_i => h_qn_readdatavalid
      ); -- i_avm_fifo_qnice

   ----------------------------------------------------------------------------------------------
   -- HyperRAM: arbitraje y lector de la cinta
   ----------------------------------------------------------------------------------------------

   i_avm_arbit : entity work.avm_arbit
      generic map (
         G_PREFER_SWAP  => false,
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16
      )
      port map (
         clk_i                  => hr_clk_i,
         rst_i                  => hr_rst_i,
         s0_avm_write_i         => h_qn_write,
         s0_avm_read_i          => h_qn_read,
         s0_avm_address_i       => h_qn_address,
         s0_avm_writedata_i     => h_qn_writedata,
         s0_avm_byteenable_i    => h_qn_byteenable,
         s0_avm_burstcount_i    => h_qn_burstcount,
         s0_avm_readdata_o      => h_qn_readdata,
         s0_avm_readdatavalid_o => h_qn_readdatavalid,
         s0_avm_waitrequest_o   => h_qn_waitrequest,
         s1_avm_write_i         => '0',
         s1_avm_read_i          => h_rd_read,
         s1_avm_address_i       => h_rd_address,
         s1_avm_writedata_i     => (others => '0'),
         s1_avm_byteenable_i    => "11",
         s1_avm_burstcount_i    => x"01",
         s1_avm_readdata_o      => h_rd_readdata,
         s1_avm_readdatavalid_o => h_rd_readdatavalid,
         s1_avm_waitrequest_o   => h_rd_waitrequest,
         m_avm_write_o          => hr_write_o,
         m_avm_read_o           => hr_read_o,
         m_avm_address_o        => hr_address_o,
         m_avm_writedata_o      => hr_writedata_o,
         m_avm_byteenable_o     => hr_byteenable_o,
         m_avm_burstcount_o     => hr_burstcount_o,
         m_avm_readdata_i       => hr_readdata_i,
         m_avm_readdatavalid_i  => hr_readdatavalid_i,
         m_avm_waitrequest_i    => hr_waitrequest_i
      ); -- i_avm_arbit

   p_hr_reader : process (hr_clk_i)
   begin
      if rising_edge(hr_clk_i) then
         if h_req = '1' and h_state /= H_IDLE then
            h_pend <= '1';
         end if;

         case h_state is
            when H_IDLE =>
               -- h_req: pulso de un ciclo. h_req_addr se queda estable hasta la siguiente
               -- transferencia, asi que tambien vale para una peticion pendiente.
               if h_req = '1' or h_pend = '1' then
                  h_pend       <= '0';
                  h_rd_address <= std_logic_vector(("0000000000" & unsigned(h_req_addr(22 downto 1))) +
                                                   ("0000000000" & unsigned(G_BASE_ADDRESS)));
                  h_odd        <= h_req_addr(0);
                  h_rd_read    <= '1';
                  h_state      <= H_CMD;
               end if;

            when H_CMD =>
               if h_rd_waitrequest = '0' then
                  h_rd_read <= '0';
                  h_state   <= H_DATA;
               end if;

            when H_DATA =>
               if h_rd_readdatavalid = '1' then
                  if h_odd = '1' then
                     h_byte <= h_rd_readdata(15 downto 8);
                  else
                     h_byte <= h_rd_readdata(7 downto 0);
                  end if;
                  h_send  <= '1';
                  h_state <= H_RESP;
               end if;

            when H_RESP =>
               if h_send = '1' and h_rcv = '1' then
                  h_send <= '0';
               elsif h_send = '0' and h_rcv = '0' then
                  h_state <= H_IDLE;
               end if;
         end case;

         if hr_rst_i = '1' then
            h_state   <= H_IDLE;
            h_rd_read <= '0';
            h_send    <= '0';
            h_pend    <= '0';
         end if;
      end if;
   end process p_hr_reader;

   ----------------------------------------------------------------------------------------------
   -- Cruces de dominio
   ----------------------------------------------------------------------------------------------

   -- Estado de la cinta (cuasi estatico): estado del CSR, si esta lista, y su longitud
   i_cdc_status : xpm_cdc_array_single
      generic map (
         WIDTH => 28
      )
      port map (
         src_clk               => qnice_clk_i,
         src_in(3 downto 0)    => q_status,
         src_in(4)             => q_ready,
         src_in(27 downto 5)   => std_logic_vector(q_file_size),
         dest_clk              => main_clk_i,
         dest_out              => m_cdc_out
      ); -- i_cdc_status

   m_status_sync <= m_cdc_out(3 downto 0);
   m_ready_sync  <= m_cdc_out(4);
   m_len         <= unsigned(m_cdc_out(27 downto 5));

   -- Peticion de un byte: core -> HyperRAM
   i_cdc_req : xpm_cdc_handshake
      generic map (
         DEST_EXT_HSK   => 0,
         DEST_SYNC_FF   => 2,
         SRC_SYNC_FF    => 2,
         WIDTH          => 23
      )
      port map (
         src_clk  => main_clk_i,
         src_in   => std_logic_vector(m_play_addr),
         src_send => m_send,
         src_rcv  => m_rcv,
         dest_clk => hr_clk_i,
         dest_req => h_req,
         dest_ack => '0',
         dest_out => h_req_addr
      ); -- i_cdc_req

   -- El byte leido: HyperRAM -> core
   i_cdc_resp : xpm_cdc_handshake
      generic map (
         DEST_EXT_HSK   => 0,
         DEST_SYNC_FF   => 2,
         SRC_SYNC_FF    => 2,
         WIDTH          => 8
      )
      port map (
         src_clk  => hr_clk_i,
         src_in   => h_byte,
         src_send => h_send,
         src_rcv  => h_rcv,
         dest_clk => main_clk_i,
         dest_req => m_resp,
         dest_ack => '0',
         dest_out => m_resp_byte
      ); -- i_cdc_resp

   ----------------------------------------------------------------------------------------------
   -- Core: tzxplayer y su suministro de bytes
   ----------------------------------------------------------------------------------------------

   p_main : process (main_clk_i)
   begin
      if rising_edge(main_clk_i) then
         -- igual que en cpc_sna: el estado solo cuenta si lleva dos ciclos igual
         m_status_d <= m_status_sync;
         if m_status_d = m_status_sync then
            m_status <= m_status_sync;
         end if;

         m_restart <= '0';
         -- Rebobinar con el reset del CPC, mientras se carga una cinta nueva y
         -- mientras no hay cinta (descargada con Espacio en el menu, o error)
         if main_rewind_i = '1' or m_status /= C_REQ_OK then
            m_restart   <= '1';
            m_play_addr <= (others => '0');
            if m_state /= M_IDLE then
               m_stale <= '1';           -- lo que este en vuelo ya no vale
            end if;
         end if;

         if m_resp = '1' then
            m_got <= '1';
            if m_stale = '0' and m_restart = '0' then
               m_tzx_data  <= m_resp_byte;
               m_tzx_ack   <= m_tzx_req;    -- "ya tienes el byte que pediste"
               m_play_addr <= m_play_addr + 1;
            end if;
         end if;

         case m_state is
            when M_IDLE =>
               m_got   <= '0';
               m_stale <= '0';
               if m_ready = '1' and m_restart = '0' and main_rewind_i = '0' and
                  m_tzx_req /= m_tzx_ack and m_play_addr < m_len then
                  m_send  <= '1';
                  m_state <= M_REQ;
               end if;

            when M_REQ =>
               if m_rcv = '1' then
                  m_send  <= '0';
                  m_state <= M_WAIT;
               end if;

            -- La respuesta puede llegar antes o despues de que baje src_rcv; hacen falta las dos
            when M_WAIT =>
               if (m_got = '1' or m_resp = '1') and m_rcv = '0' then
                  m_state <= M_IDLE;
               end if;
         end case;
      end if;
   end process p_main;

   m_ready <= m_ready_sync when m_status = C_REQ_OK else '0';

   i_tzxplayer : entity work.tzxplayer
      generic map (
         TZX_MS              => 64000,   -- clk_main a 64 MHz con ce = 1, como en MiSTer
         NORMAL_PILOT_LEN    => 2000,    -- tiempos del CPC: Amstrad.sv:690-698
         NORMAL_SYNC1_LEN    => 855,
         NORMAL_SYNC2_LEN    => 855,
         NORMAL_ZERO_LEN     => 855,
         NORMAL_ONE_LEN      => 1710,
         HEADER_PILOT_PULSES => 4095,
         NORMAL_PILOT_PULSES => 4095
      )
      port map (
         clk          => main_clk_i,
         ce           => '1',
         restart_tape => m_restart,
         host_tap_in  => unsigned(m_tzx_data),
         tzx_req      => m_tzx_req,
         tzx_ack      => m_tzx_ack,
         loop_start   => open,
         loop_next    => open,
         stop         => open,
         stop48k      => open,
         cass_read    => main_read_o,
         cass_motor   => main_motor_i,
         cass_running => main_running_o
      ); -- i_tzxplayer

end architecture synthesis;
