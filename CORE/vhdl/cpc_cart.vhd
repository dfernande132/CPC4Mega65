----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.5, Milestone 9, fase 1): el cartucho .CPR del CPC+, hasta 512 KB
--
-- Decision de Dani (2026-12-13): el cartucho entero vive en la HyperRAM y las 16 paginas de la
-- BRAM de la ROM alta (cpc_roms.vhd, 256 KB) hacen de cache. Un cartucho de hasta 256 KB (el de
-- sistema y todos los oficiales) cabe entero en la cache y nunca falla; con uno de 512 KB (Alcon,
-- Scramble...) el Z80 se para mientras se copia una pagina que no esta (unos 0,35 ms).
--
-- Tres partes:
--
--   1. Carga (QNICE). El Shell escribe el fichero por el mecanismo de carga manual de M2M; cada
--      byte va tal cual a la HyperRAM (como la cinta, cpc_tape.vhd) y a la vez se desmonta al
--      vuelo: RIFF "AMS!" con bloques "cbNN" (pagina NN, 00..31, hasta 16 KB cada uno; los demas
--      bloques se saltan y los impares llevan un byte de relleno). De cada pagina se apunta donde
--      empieza en el fichero (directorio), y las paginas 0..15 se escriben ademas directamente en
--      su hueco de la cache (hueco = pagina), asi que un cartucho de 256 KB arranca sin copiar
--      nada.
--
--   2. Relleno de la cache (QNICE). main.vhd (cpc_plus.vhd) pide "copia la pagina P al hueco H"
--      cuando el Z80 lee una pagina que no esta. Se lee la pagina de la HyperRAM en rafagas de 64
--      palabras y se escribe en la BRAM byte a byte (un byte por ciclo de QNICE: 16 KB en ~0,33
--      ms). La BRAM la escribe el puerto B de cpc_roms.vhd (bram_*_o), que es del dominio QNICE.
--
--   3. Cruces. pages_o (que paginas trae el cartucho) y la peticion/fin de relleno.
--
-- Mientras se carga, el CPC esta en reset (loading_o, via cpc_roms). Las paginas que no trae el
-- fichero se reflejan (cpc_plus.vhd): la 16+n en la n.
--
-- M9203 (peticion de Dani, 2026-12-14): modelo "CPC 6128 Plus". Hay dos cartuchos, cada uno en su
-- zona de la HyperRAM con su directorio:
--   banco 0 = el de juego (C_DEV_CPC_CART, linea "Cartridge" del menu, G_BASE_ADDRESS)
--   banco 1 = el de sistema (C_DEV_CPC_SYSCART, carga automatica de /cpc4mega65/system_plus.cpr,
--             G_SYS_BASE_ADDRESS). Al cargarse NO toca la BRAM: la cache arranca vacia (fria)
--             y se rellena desde la HyperRAM segun se lee.
--             La carga automatica de M2M (crts-and-roms.asm, CRTROM_AUT) NO usa el CSR: escribe
--             los bytes en orden desde la posicion 0 y ya esta. Asi que el byte 0 empieza la carga
--             y el final lo marca la longitud RIFF de la cabecera (bytes 4..7, + 8). Un fichero
--             cortado no llega nunca al final y simplemente no hay cartucho de sistema.
-- Manda el de juego si hay uno; si no, el de sistema, pero solo con el modelo Plus elegido
-- (main_sys_mode_i). Cada cambio de cartucho efectivo apaga plus_o un rato (C_HOLD) para que
-- cpc_plus.vhd reinicie la cache y el CPC se reinicie; al entrar el de sistema se avisa con
-- begin_o (BASIC y AMSDOS pasan a sus copias de serie) y al apagarse el CPC+ con unload_o.
--
-- v1.6 (peticion de Dani, 2026-12-15): ROM del Dandanator (C_DEV_CPC_DAN, linea "Dandanator" del
-- menu). Banco 2 de este bloque, pero comparte con el de juego la zona de la HyperRAM, su
-- directorio y sus paginas: los dos no pueden estar a la vez (cargar uno quita el otro). El
-- fichero es la EEPROM en bruto (32 slots de 16 KB seguidos, hasta 512 KB): la pagina n empieza
-- en n * 16 KB. Llega con la cache fria (como el de sistema) y no enciende el CPC+: sale por
-- dan_o / main_dan_o y la cache la lleva cpc_dan.vhd. Si hay ROM de Dandanator, manda sobre el
-- cartucho de sistema del modelo Plus (el CPC arranca como 6128 con el Dandanator).
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity cpc_cart is
   generic (
      G_BASE_ADDRESS     : std_logic_vector(21 downto 0);     -- direccion de PALABRA en la HyperRAM
      G_SYS_BASE_ADDRESS : std_logic_vector(21 downto 0)      -- la del cartucho de sistema (M9203)
   );
   port (
      -- QNICE (dispositivo C_DEV_CPC_CART)
      qnice_clk_i          : in  std_logic;
      qnice_rst_i          : in  std_logic;
      qnice_sel_i          : in  std_logic;                       -- C_DEV_CPC_CART (juego)
      qnice_sys_sel_i      : in  std_logic;                       -- C_DEV_CPC_SYSCART (sistema, M9203)
      qnice_dan_sel_i      : in  std_logic := '0';                -- C_DEV_CPC_DAN (Dandanator, v1.6)
      qnice_addr_i         : in  std_logic_vector(27 downto 0);
      qnice_data_i         : in  std_logic_vector(15 downto 0);
      qnice_ce_i           : in  std_logic;
      qnice_we_i           : in  std_logic;
      qnice_data_o         : out std_logic_vector(15 downto 0);
      qnice_wait_o         : out std_logic;

      -- Hacia cpc_roms.vhd (dominio QNICE, flanco de bajada)
      bram_we_o            : out std_logic;
      bram_addr_o          : out std_logic_vector(17 downto 0);   -- hueco & desplazamiento
      bram_data_o          : out std_logic_vector(7 downto 0);
      begin_o              : out std_logic;   -- empieza una carga: los bancos 0..15 se machacan
      unload_o             : out std_logic;   -- se descarga un cartucho bueno: reset corto del CPC
      loading_o            : out std_logic;   -- carga en marcha: CPC en reset
      plus_o               : out std_logic;   -- hay cartucho bueno (dominio QNICE)
      dan_o                : out std_logic;   -- v1.6: hay ROM de Dandanator buena (dominio QNICE)

      -- Core (main.vhd / cpc_plus.vhd)
      main_clk_i           : in  std_logic;
      main_sys_mode_i      : in  std_logic;                       -- modelo "CPC 6128 Plus" elegido
      main_pages_o         : out std_logic_vector(31 downto 0);   -- paginas que trae el cartucho
      main_cold_o          : out std_logic;                       -- el cartucho es el de sistema: cache fria
      main_dan_o           : out std_logic;                       -- v1.6: ROM de Dandanator (cpc_dan.vhd)
      main_fill_tgl_i      : in  std_logic;                       -- cambia = pedir un relleno
      main_fill_page_i     : in  std_logic_vector(4 downto 0);
      main_fill_slot_i     : in  std_logic_vector(3 downto 0);
      main_fill_done_o     : out std_logic;                       -- pulso: relleno terminado

      -- HyperRAM (puerto del core en mega65.vhd, a traves del arbitro con la cinta)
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
end entity cpc_cart;

architecture synthesis of cpc_cart is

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

   -- M9203: el MEGA de HyperRAM se reparte: 768 KB para el de juego y 256 KB para el de sistema
   -- v1.6: banco 2 = Dandanator (en la zona del de juego): 512 KB
   type t_nat3 is array (0 to 2) of natural;
   constant C_MAX_FILE       : t_nat3 := (768 * 1024, 256 * 1024, 512 * 1024);
   constant C_HOLD           : natural := 4095;           -- ciclos de QNICE con plus_o apagado
   constant C_ERR_CPR_FMT    : string := "Not a CPR cartridge";
   constant C_ERR_CPR_BIG    : string := "Cartridge too large";
   constant C_ERR_DAN_FMT    : string := "Empty Dandanator ROM";
   constant C_ERR_DAN_BIG    : string := "Dandanator ROM too large";

   constant C_BURST          : natural := 64;            -- palabras por rafaga de relleno

   ----------------------------------------------------------------------------------------------
   -- Carga y parser
   ----------------------------------------------------------------------------------------------
   type t_cpr_state is (ST_HDR, ST_ID, ST_LEN, ST_DATA, ST_PAD);
   type t_st2 is array (0 to 2) of std_logic_vector(3 downto 0);
   type t_err2 is array (0 to 2) of std_logic_vector(1 downto 0);
   signal status             : t_st2 := (others => C_REQ_IDLE);
   signal active             : std_logic_vector(0 to 2) := "000";
   signal err                : t_err2 := (others => "00");   -- 01 formato, 10 tamano
   signal sel_any            : std_logic;
   signal cur                : natural range 0 to 2;         -- banco del dispositivo que se accede
   signal ld_b               : natural range 0 to 2 := 0;    -- banco que se esta cargando
   signal dan_eff            : std_logic;                    -- v1.6: Dandanator efectivo
   signal dan_r              : std_logic := '0';
   signal sys_mode           : std_logic;
   signal plus_eff           : std_logic;
   signal sel_sys            : std_logic;                    -- el cartucho efectivo es el de sistema
   signal plus_r             : std_logic := '0';
   signal eff_d              : std_logic_vector(2 downto 0) := "000";
   signal hold_cnt           : natural range 0 to C_HOLD := 0;
   signal raw_start          : std_logic;                    -- byte 0 de la carga automatica
   signal riff_end           : unsigned(23 downto 0) := (others => '1');
   signal file_size          : unsigned(22 downto 0) := (others => '0');
   signal is_csr             : std_logic;
   signal is_data            : std_logic;
   signal pos                : unsigned(19 downto 0);
   signal p_wr               : std_logic;                -- byte de datos, el que toca
   signal p_next             : unsigned(19 downto 0) := (others => '0');
   signal p_state            : t_cpr_state := ST_HDR;
   signal p_k                : unsigned(1 downto 0) := "00";
   signal p_id0, p_id1, p_id2: std_logic_vector(7 downto 0) := (others => '0');
   signal p_len              : unsigned(23 downto 0) := (others => '0');
   signal p_left             : unsigned(23 downto 0) := (others => '0');
   signal p_odd              : std_logic := '0';
   signal p_dofs             : unsigned(14 downto 0) := (others => '0');
   signal p_page             : unsigned(4 downto 0) := (others => '0');
   signal p_page_ok          : std_logic := '0';
   type t_pages2 is array (0 to 1) of std_logic_vector(31 downto 0);
   signal pages              : t_pages2 := (others => (others => '0'));
   signal pages_eff          : std_logic_vector(33 downto 0);         -- dan & sel_sys & paginas
   signal pages_main         : std_logic_vector(33 downto 0);
   type t_dir is array (0 to 31) of unsigned(19 downto 0);
   type t_dir2 is array (0 to 1) of t_dir;
   signal dir                : t_dir2 := (others => (others => (others => '0')));  -- inicio de cada pagina
   signal f_sys              : std_logic := '0';
   signal load_we            : std_logic;
   -- La BRAM escribe en el flanco de subida: se le da el byte registrado en el de bajada, porque
   -- p_next avanza en ese mismo flanco de bajada y load_we caeria antes de la subida siguiente.
   signal load_we_r          : std_logic := '0';
   signal load_addr_r        : std_logic_vector(17 downto 0) := (others => '0');
   signal load_data_r        : std_logic_vector(7 downto 0) := (others => '0');

   signal q_hr_ce            : std_logic;
   signal q_hr_wait          : std_logic;
   signal q_hr_addr          : std_logic_vector(31 downto 0);
   signal q_hr_byteenable    : std_logic_vector(1 downto 0);

   -- avm en el dominio QNICE: o la carga (qnice2hyperram) o el relleno
   signal l_avm_write        : std_logic;
   signal l_avm_read         : std_logic;
   signal l_avm_address      : std_logic_vector(31 downto 0);
   signal l_avm_writedata    : std_logic_vector(15 downto 0);
   signal l_avm_byteenable   : std_logic_vector(1 downto 0);
   signal l_avm_burstcount   : std_logic_vector(7 downto 0);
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
   -- Relleno
   ----------------------------------------------------------------------------------------------
   type t_fill_state is (F_IDLE, F_WAIT, F_START, F_REQ, F_DATA, F_DRAIN, F_DONE);
   signal f_state            : t_fill_state := F_IDLE;
   signal f_tgl_sync         : std_logic;
   signal f_tgl_d            : std_logic := '0';
   signal f_req_sync         : std_logic_vector(8 downto 0);
   signal f_page             : unsigned(4 downto 0) := (others => '0');
   signal f_slot             : std_logic_vector(3 downto 0) := (others => '0');
   signal f_word             : unsigned(18 downto 0) := (others => '0');   -- siguiente palabra a pedir
   signal f_words_left       : unsigned(13 downto 0) := (others => '0');   -- palabras por pedir (8192 + inicio impar)
   signal f_skip             : std_logic := '0';                           -- inicio impar
   signal f_dofs             : unsigned(14 downto 0) := (others => '0');   -- bytes escritos
   signal f_read             : std_logic := '0';
   signal f_burst            : unsigned(7 downto 0) := (others => '0');
   type t_buf is array (0 to C_BURST - 1) of std_logic_vector(15 downto 0);
   signal f_buf              : t_buf;
   -- M9206: SIEMPRE en LUTs. Vivado la metia en una BRAM (lectura registrada, READ_FIRST): al
   -- leer la palabra que acababa de llegar en ese mismo flanco salia la anterior, asi que el
   -- primer byte de cada rafaga de 64 palabras era basura. En el MEGA65 los rellenos desde la
   -- HyperRAM traian codigo roto (modelo Plus y ALCON); en GHDL no se ve.
   attribute ram_style : string;
   attribute ram_style of f_buf : signal is "distributed";
   signal f_wr_idx           : natural range 0 to C_BURST := 0;   -- palabras recibidas
   signal f_rd_idx           : natural range 0 to C_BURST := 0;   -- palabras escritas
   signal f_hi               : std_logic := '0';                  -- byte alto de la palabra
   signal f_we               : std_logic;
   signal f_byte             : std_logic_vector(7 downto 0);
   signal f_done_tgl         : std_logic := '0';
   signal m_done_sync        : std_logic;
   signal m_done_d           : std_logic := '0';
   signal begin_r            : std_logic := '0';
   signal unload_r           : std_logic := '0';

   -- Directorio y paginas: el Dandanator (banco 2) usa los del de juego
   pure function sto(b : natural) return natural is
   begin
      if b = 1 then
         return 1;
      end if;
      return 0;
   end function sto;

   pure function is_digit(c : std_logic_vector(7 downto 0)) return boolean is
   begin
      return unsigned(c) >= 16#30# and unsigned(c) <= 16#39#;
   end function is_digit;

   pure function str2data(str : string; index : integer) return std_logic_vector is
   begin
      if index + 1 <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(index + 1)), 16));
      else
         return x"0000";
      end if;
   end function str2data;

begin

   is_csr  <= '1' when qnice_addr_i(27 downto 12) = C_CSR_WINDOW else '0';
   is_data <= '1' when unsigned(qnice_addr_i(27 downto 20)) = 0 else '0';
   pos     <= unsigned(qnice_addr_i(19 downto 0));
   sel_any <= qnice_sel_i or qnice_sys_sel_i or qnice_dan_sel_i;
   cur     <= 1 when qnice_sys_sel_i = '1' else 2 when qnice_dan_sel_i = '1' else 0;
   p_wr    <= '1' when sel_any = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and is_data = '1' and
                       pos = p_next and status(cur) = C_REQ_LDNG and ld_b = cur
              else '0';
   raw_start <= '1' when qnice_sys_sel_i = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and is_data = '1' and
                         pos = 0 and status(1) /= C_REQ_LDNG and status(0) /= C_REQ_LDNG and
                         status(2) /= C_REQ_LDNG
                else '0';
   -- Solo el de juego escribe la BRAM al cargarse (el de sistema llega con la cache fria)
   load_we <= '1' when p_wr = '1' and ld_b = 0 and p_state = ST_DATA and p_page_ok = '1' and
                       p_page(4) = '0' and p_dofs(14) = '0'
              else '0';

   -- Solo la del de juego para el CPC: la del de sistema es al arrancar y no cambia nada hasta acabar
   loading_o <= '1' when status(0) = C_REQ_LDNG or status(2) = C_REQ_LDNG else '0';
   dan_eff   <= '1' when loading_o = '0' and active(2) = '1' else '0';
   plus_eff  <= '1' when loading_o = '0' and dan_eff = '0' and
                         (active(0) = '1' or (sys_mode = '1' and active(1) = '1'))
                else '0';
   sel_sys   <= not active(0);
   plus_o    <= plus_r;
   dan_o     <= dan_r;

   i_cdc_sys_mode : xpm_cdc_single
      generic map (DEST_SYNC_FF => 3, SRC_INPUT_REG => 1)
      port map (src_clk => main_clk_i, src_in => main_sys_mode_i,
                dest_clk => qnice_clk_i, dest_out => sys_mode);
   begin_o   <= begin_r;
   unload_o  <= unload_r;

   -- BRAM de la cache: o la pagina 0..15 que llega con la carga, o un relleno
   bram_we_o   <= load_we_r or f_we;
   bram_addr_o <= load_addr_r when load_we_r = '1' else f_slot & std_logic_vector(f_dofs(13 downto 0));
   bram_data_o <= load_data_r when load_we_r = '1' else f_byte;

   p_qnice : process (qnice_clk_i)
   begin
      if falling_edge(qnice_clk_i) then
         begin_r  <= '0';
         unload_r <= '0';

         -- Cartucho efectivo (M9203): cada cambio apaga plus_o C_HOLD ciclos
         eff_d <= plus_eff & (plus_eff and sel_sys) & dan_eff;
         if eff_d /= (plus_eff & (plus_eff and sel_sys) & dan_eff) then
            hold_cnt <= C_HOLD;
            plus_r   <= '0';
            dan_r    <= '0';
            -- Reset corto del CPC (cpc_roms, ~1,3 ms: dura mas que C_HOLD, asi que el CPC sale del
            -- reset ya con el cartucho nuevo). Tambien al entrar, que el firmware cambia.
            unload_r <= '1';
         elsif hold_cnt /= 0 then
            hold_cnt <= hold_cnt - 1;
         elsif plus_r /= plus_eff or dan_r /= dan_eff then
            plus_r <= plus_eff;
            dan_r  <= dan_eff;
            if plus_eff = '1' and sel_sys = '1' then
               begin_r <= '1';                 -- entra el de sistema: los bancos 0..15 son cache
            end if;
         end if;

         load_we_r   <= load_we;
         load_addr_r <= std_logic_vector(p_page(3 downto 0)) & std_logic_vector(p_dofs(13 downto 0));
         load_data_r <= qnice_data_i(7 downto 0);

         -- Carga automatica del de sistema (M9203): el byte 0 la empieza
         if raw_start = '1' then
            status(1)  <= C_REQ_LDNG;
            ld_b       <= 1;
            active(1)  <= '0';
            err(1)     <= "00";
            if qnice_data_i(7 downto 0) /= x"52" then        -- R
               err(1) <= "01";
            end if;
            p_next     <= to_unsigned(1, 20);
            p_state    <= ST_HDR;
            p_k        <= "00";
            p_page_ok  <= '0';
            pages(1)   <= (others => '0');
            riff_end   <= (others => '1');
         end if;

         -- ... y la acaba el ultimo byte que cubre la longitud RIFF
         if p_wr = '1' and ld_b = 1 and resize(pos, 24) + 1 = riff_end then
            status(1) <= C_REQ_OK;
            if err(1) = "00" and p_state /= ST_HDR and pages(1) /= x"00000000" then
               active(1) <= '1';
            end if;
         end if;

         -- v1.6: la ROM del Dandanator, en bruto: cada 16 KB empieza un slot
         if p_wr = '1' and ld_b = 2 then
            p_next <= p_next + 1;
            if pos(13 downto 0) = 0 and pos(19) = '0' then
               pages(0)(to_integer(pos(18 downto 14))) <= '1';
               dir(0)(to_integer(pos(18 downto 14)))   <= pos;
            end if;
         end if;

         -- El .CPR, byte a byte y en orden (p_wr solo con el byte que toca)
         if p_wr = '1' and ld_b /= 2 then
            p_next <= p_next + 1;
            case p_state is
               when ST_HDR =>
                  case to_integer(pos(3 downto 0)) is
                     when 0  => if qnice_data_i(7 downto 0) /= x"52" then err(ld_b)(0) <= '1'; end if;  -- R
                     when 1  => if qnice_data_i(7 downto 0) /= x"49" then err(ld_b)(0) <= '1'; end if;  -- I
                     when 2  => if qnice_data_i(7 downto 0) /= x"46" then err(ld_b)(0) <= '1'; end if;  -- F
                     when 3  => if qnice_data_i(7 downto 0) /= x"46" then err(ld_b)(0) <= '1'; end if;  -- F
                     -- Longitud RIFF (little endian): el fichero acaba en ella + 8
                     when 4  => riff_end(7 downto 0)   <= unsigned(qnice_data_i(7 downto 0));
                     when 5  => riff_end(15 downto 8)  <= unsigned(qnice_data_i(7 downto 0));
                     when 6  => riff_end(23 downto 16) <= unsigned(qnice_data_i(7 downto 0));
                     when 7  => riff_end <= riff_end + 8;
                                if qnice_data_i(7 downto 0) /= x"00" then err(ld_b)(0) <= '1'; end if;
                     when 8  => if qnice_data_i(7 downto 0) /= x"41" then err(ld_b)(0) <= '1'; end if;  -- A
                     when 9  => if qnice_data_i(7 downto 0) /= x"4D" then err(ld_b)(0) <= '1'; end if;  -- M
                     when 10 => if qnice_data_i(7 downto 0) /= x"53" then err(ld_b)(0) <= '1'; end if;  -- S
                     when 11 =>
                        if qnice_data_i(7 downto 0) /= x"21" then err(ld_b)(0) <= '1'; end if;           -- !
                        p_state <= ST_ID;
                        p_k     <= "00";
                     when others => null;
                  end case;

               when ST_ID =>
                  p_k <= p_k + 1;
                  case p_k is
                     when "00"   => p_id0 <= qnice_data_i(7 downto 0);
                     when "01"   => p_id1 <= qnice_data_i(7 downto 0);
                     when "10"   => p_id2 <= qnice_data_i(7 downto 0);
                     when others =>
                        p_page_ok <= '0';
                        if p_id0 = x"63" and p_id1 = x"62" and is_digit(p_id2) and
                           is_digit(qnice_data_i(7 downto 0)) then
                           p_page <= resize(unsigned(p_id2(3 downto 0)) * 10 +
                                            unsigned(qnice_data_i(3 downto 0)), 5);
                           if unsigned(p_id2(3 downto 0)) * 10 + unsigned(qnice_data_i(3 downto 0)) < 32 then
                              p_page_ok <= '1';
                           end if;
                        end if;
                        p_state <= ST_LEN;
                  end case;

               when ST_LEN =>
                  p_k <= p_k + 1;
                  case p_k is
                     when "00"   => p_len(7 downto 0)   <= unsigned(qnice_data_i(7 downto 0));
                     when "01"   => p_len(15 downto 8)  <= unsigned(qnice_data_i(7 downto 0));
                     when "10"   => p_len(23 downto 16) <= unsigned(qnice_data_i(7 downto 0));
                     when others =>
                        p_dofs <= (others => '0');
                        p_left <= p_len;
                        p_odd  <= p_len(0);
                        if p_len = 0 then
                           p_state <= ST_ID;
                        else
                           p_state <= ST_DATA;
                           if p_page_ok = '1' then
                              pages(sto(ld_b))(to_integer(p_page)) <= '1';
                              dir(sto(ld_b))(to_integer(p_page))   <= pos + 1;   -- primer byte de la pagina
                           end if;
                        end if;
                  end case;

               when ST_DATA =>
                  if p_dofs(14) = '0' then
                     p_dofs <= p_dofs + 1;
                  end if;
                  p_left <= p_left - 1;
                  if p_left = 1 then
                     p_k <= "00";
                     if p_odd = '1' then
                        p_state <= ST_PAD;
                     else
                        p_state <= ST_ID;
                     end if;
                  end if;

               when ST_PAD =>
                  p_k     <= "00";
                  p_state <= ST_ID;
            end case;
         end if;

         -- CSR (del banco del dispositivo que escribe)
         if sel_any = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and is_csr = '1' then
            case qnice_addr_i(11 downto 0) is
               when C_CSR_STATUS =>
                  status(cur) <= qnice_data_i(3 downto 0);
                  if qnice_data_i(3 downto 0) = C_REQ_LDNG then
                     if status(cur) /= C_REQ_LDNG and cur /= 1 then
                        begin_r <= '1';
                     end if;
                     ld_b        <= cur;
                     active(cur) <= '0';
                     err(cur)    <= "00";
                     p_next      <= (others => '0');
                     p_state     <= ST_HDR;
                     p_k         <= "00";
                     p_page_ok   <= '0';
                     pages(sto(cur)) <= (others => '0');
                     -- v1.6: el de juego y el Dandanator comparten zona: el otro se va
                     if cur = 0 then
                        active(2) <= '0';
                        status(2) <= C_REQ_IDLE;
                        err(2)    <= "00";
                     elsif cur = 2 then
                        active(0) <= '0';
                        status(0) <= C_REQ_IDLE;
                        err(0)    <= "00";
                     end if;
                  elsif qnice_data_i(3 downto 0) = C_REQ_OK then
                     if file_size > C_MAX_FILE(cur) then
                        active(cur) <= '0';
                        err(cur)    <= "10";
                     elsif cur = 2 and ld_b = 2 and pages(0) /= x"00000000" then
                        active(cur) <= '1';
                     elsif cur /= 2 and ld_b = cur and err(cur) = "00" and p_state /= ST_HDR and
                           pages(sto(cur)) /= x"00000000" then
                        active(cur) <= '1';
                     else
                        active(cur) <= '0';
                        if err(cur) = "00" then
                           err(cur) <= "01";
                        end if;
                     end if;
                  else                         -- ERR o IDLE (descargar)
                     active(cur) <= '0';
                     if qnice_data_i(3 downto 0) = C_REQ_IDLE then
                        err(cur) <= "00";
                     end if;
                  end if;
               when C_CSR_FS_LO =>
                  file_size(15 downto 0)  <= unsigned(qnice_data_i);
               when C_CSR_FS_HI =>
                  file_size(22 downto 16) <= unsigned(qnice_data_i(6 downto 0));
               when others =>
                  null;
            end case;
         end if;

         if qnice_rst_i = '1' then
            status   <= (others => C_REQ_IDLE);
            active   <= "000";
            err      <= (others => "00");
            plus_r   <= '0';
            dan_r    <= '0';
            hold_cnt <= 0;
         end if;
      end if;
   end process p_qnice;

   p_qnice_read : process (all)
      variable idx : natural range 0 to 4095;
   begin
      qnice_data_o <= x"0000";
      qnice_wait_o <= '0';
      idx := to_integer(unsigned(qnice_addr_i(11 downto 0)));
      if is_csr = '1' then
         case qnice_addr_i(11 downto 0) is
            when C_CSR_STATUS  => qnice_data_o <= x"000" & status(cur);
            when C_CSR_FS_LO   => qnice_data_o <= std_logic_vector(file_size(15 downto 0));
            when C_CSR_FS_HI   => qnice_data_o <= "000000000" & std_logic_vector(file_size(22 downto 16));
            when C_CSR_PARSEST =>
               if status(cur) = C_REQ_OK then
                  if active(cur) = '1' then
                     qnice_data_o <= x"000" & C_RESP_READY;
                  else
                     qnice_data_o <= x"000" & C_RESP_ERROR;
                  end if;
               else
                  qnice_data_o <= x"000" & C_RESP_IDLE;
               end if;
            when C_CSR_PARSEE1 => qnice_data_o <= x"000" & "00" & err(cur);
            when others =>
               if idx >= 16#100# and idx < 16#100# + 32 then
                  if cur = 2 and err(cur)(1) = '1' then
                     qnice_data_o <= str2data(C_ERR_DAN_BIG, idx - 16#100#);
                  elsif cur = 2 then
                     qnice_data_o <= str2data(C_ERR_DAN_FMT, idx - 16#100#);
                  elsif err(cur)(1) = '1' then
                     qnice_data_o <= str2data(C_ERR_CPR_BIG, idx - 16#100#);
                  else
                     qnice_data_o <= str2data(C_ERR_CPR_FMT, idx - 16#100#);
                  end if;
               end if;
         end case;
      elsif is_data = '1' and qnice_we_i = '1' then
         qnice_wait_o <= q_hr_wait;
      end if;
   end process p_qnice_read;

   -- Escritura del fichero tal cual en la HyperRAM (como cpc_tape.vhd). Solo escrituras, y
   -- solo mientras se carga: el relleno usa el mismo camino el resto del tiempo.
   -- El de sistema (carga automatica, sin CSR) se escribe siempre: su ultimo byte acaba la carga
   -- (status pasa a OK) en el primer ciclo de su escritura, y si la HyperRAM tiene a QNICE en
   -- espera, cortar aqui el ce perdia ese byte (M9206).
   q_hr_ce         <= sel_any and qnice_ce_i and qnice_we_i and is_data and not is_csr
                      when (status(cur) = C_REQ_LDNG or cur = 1) and pos < C_MAX_FILE(cur) else '0';
   q_hr_addr       <= std_logic_vector(("000000000000" & unsigned(qnice_addr_i(19 downto 1))) +
                                       ("0000000000" & unsigned(G_SYS_BASE_ADDRESS)))
                      when cur = 1 else
                      std_logic_vector(("000000000000" & unsigned(qnice_addr_i(19 downto 1))) +
                                       ("0000000000" & unsigned(G_BASE_ADDRESS)));
   q_hr_byteenable <= "10" when qnice_addr_i(0) = '1' else "01";

   i_qnice2hyperram : entity work.qnice2hyperram
      port map (
         clk_i                 => qnice_clk_i,
         rst_i                 => qnice_rst_i,
         s_qnice_wait_o        => q_hr_wait,
         s_qnice_address_i     => q_hr_addr,
         s_qnice_cs_i          => q_hr_ce,
         s_qnice_write_i       => '1',
         s_qnice_writedata_i   => qnice_data_i(7 downto 0) & qnice_data_i(7 downto 0),
         s_qnice_byteenable_i  => q_hr_byteenable,
         s_qnice_readdata_o    => open,
         m_avm_write_o         => l_avm_write,
         m_avm_read_o          => l_avm_read,
         m_avm_address_o       => l_avm_address,
         m_avm_writedata_o     => l_avm_writedata,
         m_avm_byteenable_o    => l_avm_byteenable,
         m_avm_burstcount_o    => l_avm_burstcount,
         m_avm_readdata_i      => q_avm_readdata,
         m_avm_readdatavalid_i => '0',
         m_avm_waitrequest_i   => q_avm_waitrequest
      ); -- i_qnice2hyperram

   -- Nunca a la vez: el relleno solo corre con un cartucho bueno (fuera de la carga)
   q_avm_write      <= l_avm_write;
   q_avm_read       <= l_avm_read or f_read;
   q_avm_address    <= std_logic_vector(("0000000000000" & f_word) + ("0000000000" & unsigned(G_SYS_BASE_ADDRESS)))
                       when f_read = '1' and f_sys = '1' else
                       std_logic_vector(("0000000000000" & f_word) + ("0000000000" & unsigned(G_BASE_ADDRESS)))
                       when f_read = '1' else l_avm_address;
   q_avm_writedata  <= l_avm_writedata;
   q_avm_byteenable <= "11" when f_read = '1' else l_avm_byteenable;
   q_avm_burstcount <= std_logic_vector(f_burst) when f_read = '1' else l_avm_burstcount;

   ----------------------------------------------------------------------------------------------
   -- Relleno de la cache
   ----------------------------------------------------------------------------------------------

   i_cdc_fill_tgl : xpm_cdc_single
      generic map (DEST_SYNC_FF => 3, SRC_INPUT_REG => 1)
      port map (src_clk => main_clk_i, src_in => main_fill_tgl_i,
                dest_clk => qnice_clk_i, dest_out => f_tgl_sync);

   -- Pagina y hueco: estables desde antes de cambiar el toggle hasta el fin del relleno
   i_cdc_fill_req : xpm_cdc_array_single
      generic map (DEST_SYNC_FF => 2, SRC_INPUT_REG => 1, WIDTH => 9)
      port map (src_clk => main_clk_i, src_in => main_fill_page_i & main_fill_slot_i,
                dest_clk => qnice_clk_i, dest_out => f_req_sync);

   f_byte <= f_buf(f_rd_idx mod C_BURST)(15 downto 8) when f_hi = '1' else
             f_buf(f_rd_idx mod C_BURST)(7 downto 0);
   f_we   <= '1' when (f_state = F_DATA or f_state = F_DRAIN) and f_rd_idx < f_wr_idx and
                      not (f_skip = '1' and f_hi = '0') and f_dofs(14) = '0'
             else '0';

   p_fill : process (qnice_clk_i)
      variable v_start : unsigned(19 downto 0);
   begin
      -- En el flanco de subida, como avm_fifo: asi el handshake de Avalon (waitrequest,
      -- readdatavalid) es el normal. Lo que viene del parser (active, dir) cambia en el de bajada.
      if rising_edge(qnice_clk_i) then
         f_tgl_d <= f_tgl_sync;

         -- Palabras que llegan de la rafaga en curso
         if q_avm_readdatavalid = '1' and f_wr_idx < C_BURST then
            f_buf(f_wr_idx) <= q_avm_readdata;
            f_wr_idx        <= f_wr_idx + 1;
         end if;

         case f_state is
            when F_IDLE =>
               if f_tgl_sync /= f_tgl_d and (plus_r = '1' or dan_r = '1') then
                  f_state <= F_WAIT;
               end if;

            when F_WAIT =>                           -- un ciclo mas para que asienten pagina y hueco
               f_page  <= unsigned(f_req_sync(8 downto 4));
               f_slot  <= f_req_sync(3 downto 0);
               f_state <= F_START;

            when F_START =>
               if sel_sys = '1' and dan_r = '0' then
                  v_start := dir(1)(to_integer(f_page));
               else
                  v_start := dir(0)(to_integer(f_page));
               end if;
               f_sys        <= sel_sys and not dan_r;
               f_word       <= v_start(19 downto 1);
               f_skip       <= v_start(0);
               f_words_left <= to_unsigned(8192, 14) + ("0000000000000" & v_start(0));
               f_dofs       <= (others => '0');
               f_state      <= F_REQ;

            when F_REQ =>                            -- pedir una rafaga
               f_wr_idx <= 0;
               f_rd_idx <= 0;
               f_hi     <= '0';
               if f_words_left >= C_BURST then
                  f_burst <= to_unsigned(C_BURST, 8);
               else
                  f_burst <= resize(f_words_left, 8);
               end if;
               f_read  <= '1';
               f_state <= F_DATA;

            when F_DATA | F_DRAIN =>
               if f_read = '1' and q_avm_waitrequest = '0' then
                  f_read       <= '0';
                  f_word       <= f_word + f_burst;
                  f_words_left <= f_words_left - f_burst;
               end if;
               -- dos bytes por palabra
               if f_rd_idx < f_wr_idx then
                  if f_hi = '1' then
                     f_hi     <= '0';
                     f_rd_idx <= f_rd_idx + 1;
                  else
                     f_hi <= '1';
                  end if;
                  if f_we = '1' then
                     f_dofs <= f_dofs + 1;
                  end if;
                  if f_skip = '1' and f_hi = '0' then
                     f_skip <= '0';                  -- el primer byte de un inicio impar sobra
                  end if;
               end if;
               if f_read = '0' and f_rd_idx = to_integer(f_burst) and f_wr_idx = to_integer(f_burst) then
                  if f_dofs(14) = '1' or f_words_left = 0 then
                     f_state <= F_DONE;              -- 16 KB escritos
                  else
                     f_state <= F_REQ;
                  end if;
               end if;

            when F_DONE =>
               f_done_tgl <= not f_done_tgl;
               f_state    <= F_IDLE;
         end case;

         -- v1.6 (M10002): tambien con el Dandanator (dan_r = '1', plus_r = '0'). Con la condicion
         -- antigua, solo del CPC+, el relleno no salia nunca de F_IDLE y el Z80 se quedaba en WAIT
         -- para siempre en &0000 (M10001 colgado al cargar una ROM del Dandanator).
         if qnice_rst_i = '1' or (plus_r = '0' and dan_r = '0') then
            f_state <= F_IDLE;
            f_read  <= '0';
         end if;
      end if;
   end process p_fill;

   i_cdc_done : xpm_cdc_single
      generic map (DEST_SYNC_FF => 3, SRC_INPUT_REG => 1)
      port map (src_clk => qnice_clk_i, src_in => f_done_tgl,
                dest_clk => main_clk_i, dest_out => m_done_sync);

   p_main : process (main_clk_i)
   begin
      if rising_edge(main_clk_i) then
         m_done_d <= m_done_sync;
      end if;
   end process p_main;

   main_fill_done_o <= m_done_sync xor m_done_d;

   pages_eff <= "10" & pages(0) when dan_r = '1' else
                "01" & pages(1) when sel_sys = '1' else
                "00" & pages(0);

   -- Cambian solo con plus_o / dan_o apagados (C_HOLD): el core los ve ya asentados
   i_cdc_pages : xpm_cdc_array_single
      generic map (DEST_SYNC_FF => 2, SRC_INPUT_REG => 1, WIDTH => 34)
      port map (src_clk => qnice_clk_i, src_in => pages_eff,
                dest_clk => main_clk_i, dest_out => pages_main);

   main_pages_o <= pages_main(31 downto 0);
   main_cold_o  <= pages_main(32);
   main_dan_o   <= pages_main(33);

   ----------------------------------------------------------------------------------------------
   -- QNICE -> HyperRAM
   ----------------------------------------------------------------------------------------------

   i_avm_fifo : entity work.avm_fifo
      generic map (
         G_WR_DEPTH     => 16,
         G_RD_DEPTH     => 128,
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
         m_avm_waitrequest_i   => hr_waitrequest_i,
         m_avm_write_o         => hr_write_o,
         m_avm_read_o          => hr_read_o,
         m_avm_address_o       => hr_address_o,
         m_avm_writedata_o     => hr_writedata_o,
         m_avm_byteenable_o    => hr_byteenable_o,
         m_avm_burstcount_o    => hr_burstcount_o,
         m_avm_readdata_i      => hr_readdata_i,
         m_avm_readdatavalid_i => hr_readdatavalid_i
      ); -- i_avm_fifo

end architecture synthesis;
