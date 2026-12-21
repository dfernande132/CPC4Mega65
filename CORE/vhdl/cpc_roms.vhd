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
--   5. Descargar (v1.4, M7002, peticion de Dani). Espacio sobre una linea de ROM cargada hace
--      que el firmware escriba IDLE en el CSR (M2M/rom/shell.asm, "M2M-UPSTREAM crtrom-unload").
--      Una ranura libre se vacia (fuera de rom_map). Las tres que traen ROM de serie (OS,
--      BASIC = banco 0 y AMSDOS = banco 7) vuelven a la ROM de serie: la carga automatica del
--      arranque se escribe TAMBIEN en una copia aparte (i_dflt_*), que es la que se lee
--      mientras use_dflt esta a '1'. La carga automatica es la unica que escribe con el CSR en
--      IDLE (el Shell pone IDLE a todos los dispositivos en CRTROM_INIT, antes de cargar, y una
--      carga manual pone siempre LDNG antes del primer byte), asi que basta con mirar el
--      estado. Al descargar, el CPC pasa un momento por reset (unload_cnt) para que deje de
--      ver la ROM quitada. Coste: 12 RAMB36 mas.
--
--   6. Modelos (v1.5, M8). model_i elige la maquina: 6128, 664, 464 o 464 con DDI-1. Las ROMs
--      de serie del 464 (OS 1.0 y BASIC 1.0) y del 664 (OS y BASIC 1.1 del 664) van en dos
--      BRAMs de 32 KB (OS y BASIC, cada una con el 464 en la mitad baja y el 664 en la alta;
--      16 RAMB36 en total). Llegan por la carga automatica del arranque (ranuras 17..20,
--      dispositivos C_DEV_CPC_ROM_OS464..BAS664) y son opcionales: si falta una, ese modelo usa
--      la del 6128 en su lugar. Solo sustituyen a la ROM DE SERIE: una ROM cargada a mano en
--      OS o en el banco 0 manda en cualquier modelo, igual que en la v1.4. El AMSDOS de serie
--      (banco 7) existe en el 6128, el 664 y el 464 con DDI-1; en el 464 a secas el banco 7
--      no se declara, salvo que se cargue una ROM en el desde el menu. El AMSDOS es el mismo
--      amsdos.rom para todos (el 664 traia la 0.5 y el 6128 la 0.7; el software no lo nota y
--      asi no se gastan 4 RAMB36 mas).
--
--   7. Cartucho del CPC+ (v1.5, M9). El cartucho lo carga cpc_cart.vhd (entero a la HyperRAM)
--      y usa la BRAM de 256 KB de la ROM alta como cache de 16 paginas: la escribe por el puerto
--      cart_* (dominio QNICE). Mientras hay cartucho plus_o = '1' y main.vhd hace del CPC un
--      6128+ (cpc_plus.vhd): la ROM baja y la alta salen de la cache (rom_bank_i trae el hueco,
--      sin pasar por las copias de serie). Cargar un cartucho machaca los bancos 0..15 (decision
--      de Dani): las ROMs 1..15 que hubiera se pierden hasta el proximo arranque, y BASIC y
--      AMSDOS vuelven a su copia de serie. Espacio sobre la linea del cartucho lo descarga.
--
--   8. Dandanator (v1.6). Igual que el cartucho: la ROM entera en la HyperRAM (cpc_cart.vhd) y
--      esta BRAM de cache de 16 slots (cpc_dan.vhd). Al cargarla tambien se pierden las ROMs
--      1..15 y BASIC y AMSDOS pasan a su copia de serie, pero el CPC sigue siendo un CPC normal.
--      cache_rd_i = '1' es una lectura del Dandanator: rom_bank_i trae el hueco y sale la BRAM
--      tal cual, sin pasar por las copias de serie.
--
--   9. ROMs con la cache en uso (v1.7, auditoria A3-01). Mientras hay cartucho del CPC+ (o el
--      modelo 6128+ con su cartucho de sistema) o ROM de Dandanator (cache_busy_i = '1'), los
--      bancos 0..15 son huecos de la cache. Cargar ahi una ROM desde el menu machacaba un hueco
--      sin que la cache lo supiera, y el juego seguia con datos ajenos. Ahora esa carga se
--      rechaza entera: no se escribe nada, el CPC no se resetea y el menu da el error
--      "Unload the cartridge first". Las ranuras 16 (OS) y 17..20 (modelos) no son cache.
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
      model_i           : in  std_logic_vector(1 downto 0);    -- v1.5: 00 6128, 01 664, 10 464, 11 464+DDI-1
      cache_rd_i        : in  std_logic;                       -- v1.6: lectura del Dandanator (hueco en rom_bank_i)
      lower_q_o         : out std_logic_vector(7 downto 0);
      upper_q_o         : out std_logic_vector(7 downto 0);
      rom_map_o         : out std_logic_vector(15 downto 0);   -- bancos que existen
      loading_o         : out std_logic;                       -- '1' = carga manual en marcha: CPC en reset
      plus_o            : out std_logic;                       -- v1.5 (M9): hay un cartucho .CPR cargado

      -- v1.5 (M9): cpc_cart.vhd (dominio QNICE)
      cart_we_i         : in  std_logic;
      cart_addr_i       : in  std_logic_vector(17 downto 0);   -- hueco & desplazamiento
      cart_data_i       : in  std_logic_vector(7 downto 0);
      cart_begin_i      : in  std_logic;                       -- empieza una carga
      cart_unload_i     : in  std_logic;                       -- se descarga un cartucho bueno
      cart_loading_i    : in  std_logic;                       -- carga en marcha
      cart_plus_i       : in  std_logic;                       -- hay cartucho bueno
      cache_busy_i      : in  std_logic                        -- v1.7: cartucho o Dandanator usan los bancos 0..15
   );
end entity cpc_roms;

architecture synthesis of cpc_roms is

   constant C_SLOTS          : natural := 17;
   constant C_SLOT_OS        : natural := 16;
   constant C_SLOT_M_FIRST   : natural := 17;   -- v1.5: 17 OS464, 18 BASIC464, 19 OS664, 20 BASIC664
   constant C_ALL_SLOTS      : natural := 21;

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
   constant C_ERR_CACHE      : string := "Unload the cartridge first";

   type t_status_array is array (0 to C_SLOTS - 1) of std_logic_vector(3 downto 0);
   signal status             : t_status_array := (others => C_REQ_IDLE);
   signal too_big            : std_logic_vector(C_SLOTS - 1 downto 0) := (others => '0');
   signal present            : std_logic_vector(C_SLOTS - 1 downto 0) := (others => '0');
   signal refused            : std_logic_vector(C_SLOTS - 1 downto 0) := (others => '0');  -- v1.7 (A3-01)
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

   -- Descarga (punto 5 de la cabecera). Indices de use_dflt: 0 = OS, 1 = banco 0, 2 = banco 7.
   signal use_dflt           : std_logic_vector(2 downto 0) := (others => '1');
   signal unload_cnt         : unsigned(15 downto 0) := (others => '0');   -- ~1,3 ms a 50 MHz
   signal dflt_we            : std_logic_vector(2 downto 0);
   signal dflt_os_q          : std_logic_vector(7 downto 0);
   signal dflt_b0_q          : std_logic_vector(7 downto 0);
   signal dflt_b7_q          : std_logic_vector(7 downto 0);
   signal main_use_dflt      : std_logic_vector(2 downto 0);
   signal main_bank_d        : std_logic_vector(3 downto 0) := (others => '0');
   signal lower_act_q        : std_logic_vector(7 downto 0);
   signal upper_act_q        : std_logic_vector(7 downto 0);

   -- Modelos (punto 6 de la cabecera)
   signal m_slot             : unsigned(1 downto 0);    -- ranura - 17
   signal m_we               : std_logic;
   signal m_os_we            : std_logic;
   signal m_bas_we           : std_logic;
   signal m_present          : std_logic_vector(3 downto 0) := (others => '0');
   signal main_m_present     : std_logic_vector(3 downto 0);
   signal main_present7      : std_logic;
   signal main_rom_map       : std_logic_vector(15 downto 0);
   signal model_r            : std_logic_vector(1 downto 0) := (others => '0');
   signal m_half             : std_logic;               -- '1' = mitad del 664
   signal m_os_q             : std_logic_vector(7 downto 0);
   signal m_bas_q            : std_logic_vector(7 downto 0);
   signal m_os_ok            : std_logic;               -- el modelo tiene su OS cargado
   signal m_bas_ok           : std_logic;               -- el modelo tiene su BASIC cargado
   signal dflt_os_sel_q      : std_logic_vector(7 downto 0);
   signal dflt_b0_sel_q      : std_logic_vector(7 downto 0);

   -- Cartucho (punto 7)
   signal upper_b_addr       : std_logic_vector(17 downto 0);
   signal upper_b_data       : std_logic_vector(7 downto 0);
   signal upper_b_wen        : std_logic;
   signal main_plus          : std_logic;
   signal cache_rd_d         : std_logic := '0';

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

   -- v1.5 (M9): puerto B de la BRAM de la ROM alta: o una ROM suelta o la cache del cartucho
   upper_b_addr <= cart_addr_i when cart_we_i = '1' else
                   qnice_slot_i(3 downto 0) & std_logic_vector(eff_offset(13 downto 0));
   upper_b_data <= cart_data_i when cart_we_i = '1' else qnice_data_i(7 downto 0);
   upper_b_wen  <= cart_we_i or upper_b_we;

   -- Mientras no se ha decidido (bytes 0..68) se escribe tal cual. Con cabecera, los bytes
   -- 69..127 se descartan y del 128 en adelante van 128 posiciones mas abajo.
   eff_skip   <= '1' when hdr_mode = '1' and offset > 68 and offset < C_HDR_SIZE else '0';
   eff_offset <= offset - C_HDR_SIZE when hdr_mode = '1' and offset >= C_HDR_SIZE else offset;

   bram_we    <= '1' when data_wr = '1' and eff_skip = '0' and eff_offset < C_ROM_SIZE and slot < C_SLOTS
                          and refused(slot) = '0'
                 else '0';
   upper_b_we <= bram_we when slot /= C_SLOT_OS else '0';   -- (bram_we ya exige slot < 17)
   lower_b_we <= bram_we when slot  = C_SLOT_OS else '0';

   -- v1.5 (M8): ROMs de serie de los otros modelos (ranuras 17..20)
   m_slot   <= to_unsigned(slot - C_SLOT_M_FIRST, 2) when slot >= C_SLOT_M_FIRST and slot < C_ALL_SLOTS
               else "00";
   m_we     <= '1' when data_wr = '1' and eff_skip = '0' and eff_offset < C_ROM_SIZE and
                        slot >= C_SLOT_M_FIRST and slot < C_ALL_SLOTS
               else '0';
   m_os_we  <= m_we and not m_slot(0);
   m_bas_we <= m_we and m_slot(0);

   -- Copia de serie: solo la carga automatica (CSR en IDLE) de las tres ranuras de serie
   dflt_we(0) <= bram_we when slot = C_SLOT_OS and status(C_SLOT_OS) = C_REQ_IDLE else '0';
   dflt_we(1) <= bram_we when slot = 0         and status(0)         = C_REQ_IDLE else '0';
   dflt_we(2) <= bram_we when slot = 7         and status(7)         = C_REQ_IDLE else '0';

   ----------------------------------------------------------------------------------------------
   -- Lado QNICE: CSR, rom_map y deteccion de la cabecera
   ----------------------------------------------------------------------------------------------

   p_qnice : process (qnice_clk_i)
      procedure set_dflt(s : natural; v : std_logic) is
      begin
         if s = C_SLOT_OS then
            use_dflt(0) <= v;
         elsif s = 0 then
            use_dflt(1) <= v;
         elsif s = 7 then
            use_dflt(2) <= v;
         end if;
      end procedure set_dflt;
   begin
      if falling_edge(qnice_clk_i) then
         if unload_cnt /= 0 then
            unload_cnt <= unload_cnt - 1;
         end if;


         -- Datos. La escritura duplicada de un mismo byte (QNICE puede mantener we mas de un
         -- ciclo) no altera nada: la BRAM se reescribe con lo mismo, y la suma de la cabecera
         -- solo avanza cuando llega el byte que toca (offset = hdr_next).
         if data_wr = '1' and slot < C_ALL_SLOTS then
            if bram_we = '1' then
               present(slot) <= '1';
            end if;
            if m_we = '1' then
               m_present(to_integer(m_slot)) <= '1';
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

         -- v1.5 (M9): cartucho (cpc_cart.vhd)
         if cart_begin_i = '1' then
            present(15 downto 0) <= (others => '0');
            too_big(15 downto 0) <= (others => '0');
            use_dflt(2 downto 1) <= "11";   -- BASIC y AMSDOS de serie al descargar
         end if;
         if cart_unload_i = '1' then
            unload_cnt <= (others => '1');
         end if;

         -- CSR
         if qnice_sel_i = '1' and qnice_ce_i = '1' and qnice_we_i = '1' and is_csr = '1' and slot < C_SLOTS then
            case qnice_addr_i(11 downto 0) is
               when C_CSR_STATUS =>
                  status(slot) <= qnice_data_i(3 downto 0);
                  if qnice_data_i(3 downto 0) = C_REQ_LDNG and slot < 16 and cache_busy_i = '1' then
                     -- v1.7 (A3-01): el banco es un hueco de la cache; no se toca nada
                     refused(slot) <= '1';
                  elsif refused(slot) = '1' and qnice_data_i(3 downto 0) /= C_REQ_LDNG then
                     -- OK, ERROR o IDLE de una carga rechazada: el estado del banco no cambia
                     if qnice_data_i(3 downto 0) /= C_REQ_OK then
                        refused(slot) <= '0';
                     end if;
                  elsif qnice_data_i(3 downto 0) = C_REQ_LDNG then
                     refused(slot) <= '0';
                     present(slot) <= '0';     -- se vuelve a poner con el primer byte
                     too_big(slot) <= '0';
                     set_dflt(slot, '0');
                  elsif qnice_data_i(3 downto 0) = C_REQ_OK then
                     if file_size > C_MAX_FILE then
                        too_big(slot) <= '1';
                        present(slot) <= '0';  -- mejor sin ROM que con media
                        set_dflt(slot, '1');   -- las de serie vuelven a la de serie
                     else
                        too_big(slot) <= '0';
                     end if;
                  elsif qnice_data_i(3 downto 0) = C_REQ_ERR then
                     present(slot) <= '0';
                     set_dflt(slot, '1');
                  else                         -- IDLE: descargar (o CRTROM_INIT al arrancar)
                     present(slot) <= '0';
                     too_big(slot) <= '0';
                     set_dflt(slot, '1');
                     unload_cnt    <= (others => '1');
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
            status     <= (others => C_REQ_IDLE);
            too_big    <= (others => '0');
            refused    <= (others => '0');
            use_dflt   <= (others => '1');
            unload_cnt <= (others => '0');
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
                     if too_big(slot) = '1' or refused(slot) = '1' then
                        qnice_data_o <= x"000" & C_RESP_ERROR;
                     else
                        qnice_data_o <= x"000" & C_RESP_READY;
                     end if;
                  else
                     qnice_data_o <= x"000" & C_RESP_IDLE;
                  end if;
               when C_CSR_PARSEE1 => qnice_data_o <= x"000" & "000" & (too_big(slot) or refused(slot));
               when others =>
                  if idx >= 16#100# and idx < 16#100# + 32 then
                     if refused(slot) = '1' then
                        qnice_data_o <= str2data(C_ERR_CACHE, idx - 16#100#);
                     else
                        qnice_data_o <= str2data(C_ERR_TOO_BIG, idx - 16#100#);
                     end if;
                  end if;
            end case;
         elsif slot = C_SLOT_OS then
            qnice_data_o <= x"00" & lower_b_q;
         else
            qnice_data_o <= x"00" & upper_b_q;
         end if;
      end if;
   end process p_qnice_read;

   -- v1.7: con un for (antes 17 comparaciones a mano). Una carga rechazada (A3-01) no resetea el CPC.
   p_qnice_loading : process (all)
      variable v : std_logic;
   begin
      v := '0';
      for i in 0 to C_SLOTS - 1 loop
         if status(i) = C_REQ_LDNG and refused(i) = '0' then
            v := '1';
         end if;
      end loop;
      if cart_loading_i = '1' or unload_cnt /= 0 then
         v := '1';
      end if;
      qnice_loading <= v;
   end process p_qnice_loading;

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
         q_a       => lower_act_q,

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
         q_a       => upper_act_q,

         clock_b   => qnice_clk_i,
         address_b => upper_b_addr,
         data_b    => upper_b_data,
         wren_b    => upper_b_wen,
         q_b       => upper_b_q
      ); -- i_rom_upper

   ----------------------------------------------------------------------------------------------
   -- Cruce al dominio del core. Las dos senales son casi estaticas: rom_map solo cambia
   -- mientras se carga una ROM, y en ese rato el CPC esta en reset (loading_o).
   ----------------------------------------------------------------------------------------------

   -- ROMs de serie del 464 y del 664 (punto 6): mitad baja 464, mitad alta 664
   i_model_os : entity work.dualport_2clk_ram
      generic map (ADDR_WIDTH => 15, DATA_WIDTH => 8, FALLING_A => false, FALLING_B => true)
      port map (
         clock_a => clk_main_i, address_a => m_half & cpu_addr_i, data_a => (others => '0'), wren_a => '0',
         q_a => m_os_q,
         clock_b => qnice_clk_i, address_b => m_slot(1) & std_logic_vector(eff_offset(13 downto 0)),
         data_b => qnice_data_i(7 downto 0), wren_b => m_os_we, q_b => open);

   i_model_basic : entity work.dualport_2clk_ram
      generic map (ADDR_WIDTH => 15, DATA_WIDTH => 8, FALLING_A => false, FALLING_B => true)
      port map (
         clock_a => clk_main_i, address_a => m_half & cpu_addr_i, data_a => (others => '0'), wren_a => '0',
         q_a => m_bas_q,
         clock_b => qnice_clk_i, address_b => m_slot(1) & std_logic_vector(eff_offset(13 downto 0)),
         data_b => qnice_data_i(7 downto 0), wren_b => m_bas_we, q_b => open);

   -- Copias de serie (punto 5): OS, BASIC y AMSDOS tal como los dejo la carga automatica
   i_dflt_os : entity work.dualport_2clk_ram
      generic map (ADDR_WIDTH => 14, DATA_WIDTH => 8, FALLING_A => false, FALLING_B => true)
      port map (
         clock_a => clk_main_i, address_a => cpu_addr_i, data_a => (others => '0'), wren_a => '0',
         q_a => dflt_os_q,
         clock_b => qnice_clk_i, address_b => std_logic_vector(eff_offset(13 downto 0)),
         data_b => qnice_data_i(7 downto 0), wren_b => dflt_we(0), q_b => open);

   i_dflt_b0 : entity work.dualport_2clk_ram
      generic map (ADDR_WIDTH => 14, DATA_WIDTH => 8, FALLING_A => false, FALLING_B => true)
      port map (
         clock_a => clk_main_i, address_a => cpu_addr_i, data_a => (others => '0'), wren_a => '0',
         q_a => dflt_b0_q,
         clock_b => qnice_clk_i, address_b => std_logic_vector(eff_offset(13 downto 0)),
         data_b => qnice_data_i(7 downto 0), wren_b => dflt_we(1), q_b => open);

   i_dflt_b7 : entity work.dualport_2clk_ram
      generic map (ADDR_WIDTH => 14, DATA_WIDTH => 8, FALLING_A => false, FALLING_B => true)
      port map (
         clock_a => clk_main_i, address_a => cpu_addr_i, data_a => (others => '0'), wren_a => '0',
         q_a => dflt_b7_q,
         clock_b => qnice_clk_i, address_b => std_logic_vector(eff_offset(13 downto 0)),
         data_b => qnice_data_i(7 downto 0), wren_b => dflt_we(2), q_b => open);

   -- El dato de la BRAM sale un ciclo despues de la direccion: el banco que elige entre la
   -- copia activa y la de serie tiene que ser el de ese mismo ciclo.
   p_bank_d : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         main_bank_d <= rom_bank_i;
         cache_rd_d  <= cache_rd_i;
         -- v1.5: el modelo solo cambia con el CPC en reset (main.vhd); registrarlo aqui saca
         -- la logica de "que ROM de serie toca" del camino de la CPU.
         model_r  <= model_i;
         m_os_ok  <= '0';
         m_bas_ok <= '0';
         if model_i(1) = '1' then           -- 464 (con o sin DDI-1)
            m_os_ok  <= main_m_present(0);
            m_bas_ok <= main_m_present(1);
         elsif model_i(0) = '1' then        -- 664
            m_os_ok  <= main_m_present(2);
            m_bas_ok <= main_m_present(3);
         end if;
      end if;
   end process p_bank_d;

   m_half <= not model_r(1);   -- solo importa cuando el modelo es 464 (0) o 664 (1)

   -- ROM de serie del modelo, o la del 6128 si ese modelo no tiene la suya
   dflt_os_sel_q <= m_os_q  when m_os_ok  = '1' else dflt_os_q;
   dflt_b0_sel_q <= m_bas_q when m_bas_ok = '1' else dflt_b0_q;

   lower_q_o <= dflt_os_sel_q when main_use_dflt(0) = '1' else lower_act_q;
   -- v1.5 (M9): con cartucho, la BRAM tal cual (rom_bank_i ya es la pagina del cartucho)
   upper_q_o <= upper_act_q   when main_plus = '1' or cache_rd_d = '1' else
                dflt_b0_sel_q when main_use_dflt(1) = '1' and main_bank_d = x"0" else
                dflt_b7_q     when main_use_dflt(2) = '1' and main_bank_d = x"7" else
                upper_act_q;

   -- Banco 7: con el AMSDOS de serie, solo si el modelo lo trae (todos menos el 464 a secas);
   -- con una ROM cargada a mano, si esta cargada.
   rom_map_o(15 downto 8) <= main_rom_map(15 downto 8);
   rom_map_o(7)           <= (not model_r(1) or model_r(0)) when main_use_dflt(2) = '1' else main_present7;
   rom_map_o(6 downto 0)  <= main_rom_map(6 downto 0);

   i_cdc_rom_map : xpm_cdc_array_single
      generic map (
         WIDTH => 25
      )
      port map (
         src_clk                => qnice_clk_i,
         src_in(15 downto 8)    => present(15 downto 8),
         src_in(7)              => present(7),       -- el AMSDOS de serie se decide en el core (modelo)
         src_in(6 downto 1)     => present(6 downto 1),
         src_in(0)              => '1',              -- BASIC: el banco 0 existe siempre
         src_in(16)             => qnice_loading,
         src_in(19 downto 17)   => use_dflt,
         src_in(23 downto 20)   => m_present,
         src_in(24)             => cart_plus_i,
         dest_clk               => clk_main_i,
         dest_out(15 downto 0)  => main_rom_map,
         dest_out(16)           => loading_o,
         dest_out(19 downto 17) => main_use_dflt,
         dest_out(23 downto 20) => main_m_present,
         dest_out(24)           => main_plus
      ); -- i_cdc_rom_map

   plus_o <= main_plus;

   main_present7 <= main_rom_map(7);

end architecture synthesis;
