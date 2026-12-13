----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.4, Milestone 6): las ROMs del CPC
--
-- Sustituye a las tres BRAMs de ROM que habia desde M1/M2 (OS, BASIC y AMSDOS) por:
--
--   - la ROM BAJA (OS/firmware), 16 KB, igual que antes;
--   - una sola BRAM de 256 KB con los 16 bancos de ROM ALTA (0-15). El banco 0 es BASIC y el
--     7 es AMSDOS, como en un 6128 de verdad; el resto (1-6 y 8-15) son las ranuras libres
--     que pide el issue #1. 256 KB son 64 bloques RAMB36: 56 mas de los 8 que ocupaban BASIC
--     y AMSDOS, de los ~134 libres que dice el ROADMAP.
--
-- Cada ranura (16 de ROM alta + la baja = 17) es un dispositivo QNICE distinto (C_DEV_CPC_ROM_*
-- en globals.vhd), porque el mecanismo de carga manual de M2M (OPTM_G_LOAD_ROM) habla con un
-- dispositivo por linea del menu y le lee su CSR (ventana 4K 0xFFFF) para saber si esta cargada.
-- La carga automatica del arranque (os6128.rom, basic6128.rom, amsdos.rom y los rom01.rom ...
-- rom15.rom opcionales) escribe en los mismos dispositivos, pero sin tocar el CSR.
--
-- QUE HACE ESTE BLOQUE ADEMAS DE GUARDAR BYTES:
--
--   1. rom_map. Una ranura pasa a existir para el CPC (bit de rom_map a '1') en cuanto se le
--      escribe un byte, venga de la carga automatica o del menu. Una ranura vacia NO puede
--      declararse: el firmware del CPC miraria su primer byte (tipo de ROM), veria un 0 y la
--      tomaria por una ROM de primer plano. Una ranura no declarada la MMU la convierte sola en
--      el banco 0 (Amstrad_MMU.v:71), que es lo que hace un CPC sin esa ROM.
--
--   2. Cabecera AMSDOS. Muchas ROMs circulan copiadas desde un disco del CPC y llevan delante
--      la cabecera de fichero de AMSDOS (128 bytes; 16.512 en total). Se reconoce por su suma
--      de comprobacion (bytes 0-66 sumados, igual a la palabra de los bytes 67-68) y se salta,
--      tanto en la carga manual como en la automatica. La decision se toma al llegar el byte
--      68; los bytes 0-68 ya se habian escrito tal cual, pero los machacan los bytes 128-196,
--      que son los de verdad.
--
--   3. Reset del CPC al cargar desde el menu. Mientras una ranura esta "cargando" (CSR en
--      LDNG) el CPC se queda en reset, y al terminar arranca de nuevo: el firmware del CPC solo
--      busca ROMs al arrancar, asi que es la unica forma de que vea la nueva.
--
--   4. Error si el fichero no cabe: mas de 16.512 bytes (16 KB + cabecera) se rechaza con un
--      mensaje y la ranura queda vacia.
--
-- Dominios: todo lo de QNICE va en flanco de BAJADA (contrato S73 de la Porting Guide, igual que
-- el puerto B de las BRAMs). rom_map y loading cruzan al dominio del core con xpm_cdc.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity cpc_roms is
   port (
      -- QNICE
      qnice_clk_i       : in  std_logic;
      qnice_rst_i       : in  std_logic;
      qnice_sel_i       : in  std_logic;                       -- el dispositivo es una de las 17 ranuras
      qnice_slot_i      : in  std_logic_vector(4 downto 0);    -- 0..15 = banco de ROM alta, 16 = ROM baja (OS)
      qnice_addr_i      : in  std_logic_vector(27 downto 0);
      qnice_data_i      : in  std_logic_vector(15 downto 0);
      qnice_ce_i        : in  std_logic;
      qnice_we_i        : in  std_logic;
      qnice_data_o      : out std_logic_vector(15 downto 0);

      -- Core (clk_main_i)
      clk_main_i        : in  std_logic;
      cpu_addr_i        : in  std_logic_vector(13 downto 0);
      rom_bank_i        : in  std_logic_vector(3 downto 0);    -- banco de ROM alta ya filtrado por la MMU
      lower_q_o         : out std_logic_vector(7 downto 0);
      upper_q_o         : out std_logic_vector(7 downto 0);
      rom_map_o         : out std_logic_vector(15 downto 0);   -- bancos que existen
      loading_o         : out std_logic                        -- '1' = carga manual en marcha: CPC en reset
   );
end entity cpc_roms;

architecture synthesis of cpc_roms is

   constant C_SLOTS          : natural := 17;
   constant C_SLOT_OS        : natural := 16;

   -- Protocolo CSR de M2M (M2M/rom/sysdef.asm, CRTROM_CSR_*; mismos valores que qnice_csr.vhd)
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
   constant C_RESP_READY     : std_logic_vector(3 downto 0) := "0010";
   constant C_RESP_ERROR     : std_logic_vector(3 downto 0) := "0011";

   constant C_ROM_SIZE       : natural := 16384;
   constant C_HDR_SIZE       : natural := 128;
   constant C_MAX_FILE       : natural := C_ROM_SIZE + C_HDR_SIZE;   -- 16.512

   constant C_ERR_TOO_BIG    : string := "ROM larger than 16 KB";

   type t_status_array is array (0 to C_SLOTS - 1) of std_logic_vector(3 downto 0);
   signal status             : t_status_array := (others => C_REQ_IDLE);
   signal too_big            : std_logic_vector(C_SLOTS - 1 downto 0) := (others => '0');
   signal present            : std_logic_vector(C_SLOTS - 1 downto 0) := (others => '0');
   signal file_size          : unsigned(22 downto 0) := (others => '0');

   signal slot               : natural range 0 to 31;
   signal is_csr             : std_logic;
   signal is_data            : std_logic;               -- ventana de datos: desplazamiento < 32 KB
   signal offset             : unsigned(14 downto 0);
   signal data_wr            : std_logic;

   -- Deteccion de la cabecera AMSDOS (compartida: las cargas van de una en una)
   signal hdr_sum            : unsigned(15 downto 0) := (others => '0');
   signal hdr_chk_lo         : std_logic_vector(7 downto 0) := (others => '0');
   signal hdr_next           : unsigned(6 downto 0) := (others => '0');   -- siguiente byte esperado (1..68)
   signal hdr_mode           : std_logic := '0';                          -- '1' = el fichero trae cabecera

   signal eff_offset         : unsigned(14 downto 0);   -- posicion dentro de la ROM
   signal eff_skip           : std_logic;               -- '1' = este byte es de la cabecera: no se escribe
   signal bram_we            : std_logic;

   signal upper_b_we         : std_logic;
   signal lower_b_we         : std_logic;
   signal upper_b_q          : std_logic_vector(7 downto 0);
   signal lower_b_q          : std_logic_vector(7 downto 0);

   signal qnice_loading      : std_logic;

   pure function str2data(str : string; index : integer) return std_logic_vector is
   begin
      if index + 1 <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(index + 1)), 16));
      else
         return x"0000";
      end if;
   end function str2data;

begin

   slot     <= to_integer(unsigned(qnice_slot_i));
   is_csr   <= '1' when qnice_addr_i(27 downto 12) = C_CSR_WINDOW else '0';
   is_data  <= '1' when unsigned(qnice_addr_i(27 downto 15)) = 0 else '0';
   offset   <= unsigned(qnice_addr_i(14 downto 0));
   data_wr  <= qnice_sel_i and qnice_ce_i and qnice_we_i and is_data;

   -- Mientras no se ha decidido (bytes 0..68) se escribe tal cual. Con cabecera, los bytes
   -- 69..127 se descartan y del 128 en adelante van 128 posiciones mas abajo.
   eff_skip   <= '1' when hdr_mode = '1' and offset > 68 and offset < C_HDR_SIZE else '0';
   eff_offset <= offset - C_HDR_SIZE when hdr_mode = '1' and offset >= C_HDR_SIZE else offset;

   bram_we    <= '1' when data_wr = '1' and eff_skip = '0' and eff_offset < C_ROM_SIZE and slot < C_SLOTS
                 else '0';
   upper_b_we <= bram_we when slot /= C_SLOT_OS else '0';
   lower_b_we <= bram_we when slot  = C_SLOT_OS else '0';

   ----------------------------------------------------------------------------------------------
   -- Lado QNICE: CSR, rom_map y deteccion de la cabecera
   ----------------------------------------------------------------------------------------------

   p_qnice : process (qnice_clk_i)
   begin
      if falling_edge(qnice_clk_i) then

         -- Datos. La escritura duplicada de un mismo byte (QNICE puede mantener we mas de un
         -- ciclo) no altera nada: la BRAM se reescribe con lo mismo, y la suma de la cabecera
         -- solo avanza cuando llega el byte que toca (offset = hdr_next).
         if data_wr = '1' and slot < C_SLOTS then
            if bram_we = '1' then
               present(slot) <= '1';
            end if;

            if offset = 0 then
               hdr_sum    <= x"00" & unsigned(qnice_data_i(7 downto 0));
               hdr_next   <= to_unsigned(1, 7);
               hdr_mode   <= '0';
            elsif offset = hdr_next and offset <= 68 then
               hdr_next <= hdr_next + 1;
               if offset <= 66 then
                  hdr_sum <= hdr_sum + unsigned(qnice_data_i(7 downto 0));
               elsif offset = 67 then
                  hdr_chk_lo <= qnice_data_i(7 downto 0);
               else  -- 68: decidir
                  if hdr_sum /= 0 and hdr_sum = unsigned(std_logic_vector'(qnice_data_i(7 downto 0) & hdr_chk_lo)) then
                     hdr_mode <= '1';
                  end if;
               end if;
            end if;
         end if;

         -- CSR
         if qnice_sel_i = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and is_csr = '1' and slot < C_SLOTS then
            case qnice_addr_i(11 downto 0) is
               when C_CSR_STATUS =>
                  status(slot) <= qnice_data_i(3 downto 0);
                  if qnice_data_i(3 downto 0) = C_REQ_LDNG then
                     present(slot) <= '0';     -- se vuelve a poner con el primer byte
                     too_big(slot) <= '0';
                  elsif qnice_data_i(3 downto 0) = C_REQ_OK then
                     if file_size > C_MAX_FILE then
                        too_big(slot) <= '1';
                        present(slot) <= '0';  -- mejor sin ROM que con media
                     else
                        too_big(slot) <= '0';
                     end if;
                  elsif qnice_data_i(3 downto 0) = C_REQ_ERR then
                     present(slot) <= '0';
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
            status  <= (others => C_REQ_IDLE);
            too_big <= (others => '0');
            -- present NO se borra: las ROMs cargadas siguen ahi aunque QNICE se reinicie
         end if;
      end if;
   end process p_qnice;

   p_qnice_read : process (all)
      variable idx : natural range 0 to 4095;
   begin
      qnice_data_o <= x"0000";
      idx := to_integer(unsigned(qnice_addr_i(11 downto 0)));
      if slot < C_SLOTS then
         if is_csr = '1' then
            case qnice_addr_i(11 downto 0) is
               when C_CSR_STATUS  => qnice_data_o <= x"000" & status(slot);
               when C_CSR_FS_LO   => qnice_data_o <= std_logic_vector(file_size(15 downto 0));
               when C_CSR_FS_HI   => qnice_data_o <= "000000000" & std_logic_vector(file_size(22 downto 16));
               when C_CSR_PARSEST =>
                  if status(slot) = C_REQ_OK then
                     if too_big(slot) = '1' then
                        qnice_data_o <= x"000" & C_RESP_ERROR;
                     else
                        qnice_data_o <= x"000" & C_RESP_READY;
                     end if;
                  else
                     qnice_data_o <= x"000" & C_RESP_IDLE;
                  end if;
               when C_CSR_PARSEE1 => qnice_data_o <= x"000" & "000" & too_big(slot);
               when others =>
                  if idx >= 16#100# and idx < 16#100# + 32 then
                     qnice_data_o <= str2data(C_ERR_TOO_BIG, idx - 16#100#);
                  end if;
            end case;
         elsif slot = C_SLOT_OS then
            qnice_data_o <= x"00" & lower_b_q;
         else
            qnice_data_o <= x"00" & upper_b_q;
         end if;
      end if;
   end process p_qnice_read;

   qnice_loading <= '1' when status(0)  = C_REQ_LDNG or status(1)  = C_REQ_LDNG or
                             status(2)  = C_REQ_LDNG or status(3)  = C_REQ_LDNG or
                             status(4)  = C_REQ_LDNG or status(5)  = C_REQ_LDNG or
                             status(6)  = C_REQ_LDNG or status(7)  = C_REQ_LDNG or
                             status(8)  = C_REQ_LDNG or status(9)  = C_REQ_LDNG or
                             status(10) = C_REQ_LDNG or status(11) = C_REQ_LDNG or
                             status(12) = C_REQ_LDNG or status(13) = C_REQ_LDNG or
                             status(14) = C_REQ_LDNG or status(15) = C_REQ_LDNG or
                             status(16) = C_REQ_LDNG
                    else '0';

   ----------------------------------------------------------------------------------------------
   -- Memorias
   ----------------------------------------------------------------------------------------------

   i_rom_lower : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH => 14,
         DATA_WIDTH => 8,
         FALLING_A  => false,   -- CPU: flanco de subida, clk_main_i
         FALLING_B  => true     -- QNICE: flanco de bajada (contrato S73 de la Porting Guide)
      )
      port map (
         clock_a   => clk_main_i,
         address_a => cpu_addr_i,
         data_a    => (others => '0'),   -- el Z80 nunca escribe en ROM
         wren_a    => '0',
         q_a       => lower_q_o,

         clock_b   => qnice_clk_i,
         address_b => std_logic_vector(eff_offset(13 downto 0)),
         data_b    => qnice_data_i(7 downto 0),
         wren_b    => lower_b_we,
         q_b       => lower_b_q
      ); -- i_rom_lower

   -- Los 16 bancos de ROM alta: banco (4 bits) & direccion dentro del banco (14 bits)
   i_rom_upper : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH => 18,
         DATA_WIDTH => 8,
         FALLING_A  => false,
         FALLING_B  => true
      )
      port map (
         clock_a   => clk_main_i,
         address_a => rom_bank_i & cpu_addr_i,
         data_a    => (others => '0'),
         wren_a    => '0',
         q_a       => upper_q_o,

         clock_b   => qnice_clk_i,
         address_b => qnice_slot_i(3 downto 0) & std_logic_vector(eff_offset(13 downto 0)),
         data_b    => qnice_data_i(7 downto 0),
         wren_b    => upper_b_we,
         q_b       => upper_b_q
      ); -- i_rom_upper

   ----------------------------------------------------------------------------------------------
   -- Cruce al dominio del core. Las dos senales son casi estaticas: rom_map solo cambia
   -- mientras se carga una ROM, y en ese rato el CPC esta en reset (loading_o).
   ----------------------------------------------------------------------------------------------

   i_cdc_rom_map : xpm_cdc_array_single
      generic map (
         WIDTH => 17
      )
      port map (
         src_clk               => qnice_clk_i,
         src_in(15 downto 1)   => present(15 downto 1),
         src_in(0)             => '1',              -- BASIC: el banco 0 existe siempre
         src_in(16)            => qnice_loading,
         dest_clk              => clk_main_i,
         dest_out(15 downto 0) => rom_map_o,
         dest_out(16)          => loading_o
      ); -- i_cdc_rom_map

end architecture synthesis;
