----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.6): CPC Dandanator Mini, la EEPROM de 512 KB (32 slots de 16 KB)
--
-- Peticion de Dani (2026-12-15): cargar ROMs de Dandanator como el core de MiSTer.
--
-- Dos partes:
--
--   1. La logica del CPLD del Dandanator. Es una transcripcion a senales (VHDL-2008) de
--      rtl/dandanator/cpc_dandanator.vhd del submodulo (Daniel Leon "Dandare" / 12Tone, revision
--      1.8, el mismo fichero que usa Amstrad_MiSTer). El original usa "shared variables" que
--      Vivado y GHDL --std=08 no aceptan; cada una se escribe en un solo proceso, asi que aqui
--      son registros con el mismo comportamiento. Igual que en MiSTer: botones sin pulsar
--      (arranca con el slot 0 en &0000), sin NMI, sin puerto serie (CHG_Txd = 1) y Romdis /
--      Ramdis no se usan: la lectura del Dandanator tiene prioridad en el mux de main.vhd.
--
--      Comandos: tres o mas prefijos FD seguidos y la instruccion que viene detras:
--        LD (IY+n),B  zona 0: bit 5 = apagada, bits 4:0 = slot
--        LD (IY+n),C  zona 1: igual
--        LD (IY+n),A  configuracion (bit 7 = 0: serie, escritura EEPROM, FollowRomEn;
--                     bit 7 = 1: donde van las zonas, apagado de comandos, y con el bit 6 todo
--                     espera al siguiente RET)
--      Zona 0 en &0000 o &8000, zona 1 en &4000 o &C000.
--
--   2. La cache. Los 512 KB estan en la HyperRAM (cpc_cart.vhd, modo bruto) y las 16 ranuras de
--      la BRAM de los bancos de ROM alta (cpc_roms.vhd) guardan 16 slots, igual que la cache del
--      cartucho del CPC+ (cpc_plus.vhd). BASIC y AMSDOS no se pierden: se leen de sus copias de
--      serie (cpc_roms.vhd, punto 5). La cache empieza vacia: el primer acceso a cada slot para
--      al Z80 (wait_o) mientras cpc_cart copia los 16 KB (~0,35 ms). Al elegir hueco se respetan
--      los dos ultimos slots leidos por la mitad baja y por la alta del mapa (las dos zonas).
--
-- Escrituras en la EEPROM: no (solo lectura, decision de Dani para la v1.6). Si el software
-- las activa, el byte se pierde (la RAM recibe la escritura como siempre).
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_dan is
   port (
      clk_i          : in  std_logic;
      reset_i        : in  std_logic;                       -- reset del CPC
      dan_i          : in  std_logic;                       -- hay ROM de Dandanator cargada

      -- Bus del Z80 (Amstrad_motherboard)
      phi_en_p_i     : in  std_logic;
      phi_en_n_i     : in  std_logic;
      ready_i        : in  std_logic;                       -- WAIT efectivo del Z80 ('1' = sin espera)
      cpu_addr_i     : in  std_logic_vector(15 downto 0);
      cpu_data_i     : in  std_logic_vector(7 downto 0);    -- lo que hay en el bus (lectura o escritura)
      m1_i           : in  std_logic;
      mreq_i         : in  std_logic;
      rd_i           : in  std_logic;
      wr_i           : in  std_logic;
      romen_i        : in  std_logic;                       -- ROMEN del Gate Array ('1' = activo)

      rd_o           : out std_logic;                       -- esta lectura es del Dandanator
      slot_o         : out std_logic_vector(3 downto 0);    -- hueco de la cache (banco de la BRAM)
      wait_o         : out std_logic;                       -- slot fuera de la cache: Z80 en WAIT
      fill_tgl_o     : out std_logic;                       -- cambia = copiar fill_page_o a fill_slot_o
      fill_page_o    : out std_logic_vector(4 downto 0);
      fill_slot_o    : out std_logic_vector(3 downto 0);
      fill_done_i    : in  std_logic;                       -- pulso: copia terminada
      pages_i        : in  std_logic_vector(31 downto 0)    -- v1.7 (A3-04): slots que trae la ROM
   );
end entity cpc_dan;

architecture synthesis of cpc_dan is

   ----------------------------------------------------------------------------------------------
   -- CPLD (nombres del original)
   ----------------------------------------------------------------------------------------------
   type t_zone is array (0 to 1) of std_logic_vector(4 downto 0);

   signal nRst               : std_logic;
   signal WaitSignal         : std_logic := '1';
   signal OpFetchD           : std_logic_vector(7 downto 0) := (others => '0');
   signal DataFetchD         : std_logic_vector(7 downto 0) := (others => '0');
   signal OpReady            : std_logic := '0';
   signal RETOpCode          : std_logic := '0';
   signal LDAHLOpCode        : std_logic := '0';
   signal CmdTrigger         : std_logic := '0';
   signal CommandReady       : std_logic := '0';
   signal FDCnt              : natural range 0 to 3 := 0;
   signal Disable_Commands   : std_logic := '0';
   signal nm1delay           : std_logic := '1';

   signal FRZone             : std_logic_vector(1 downto 0) := "00";
   signal Dly_ZoneSlotCE     : std_logic_vector(1 downto 0) := "00";
   signal Dly_ZoneAlloc      : std_logic_vector(1 downto 0) := "00";
   signal Dly_ReqDisable     : std_logic := '0';
   signal Dly_FollowRomEN    : std_logic := '0';
   signal RetWait            : std_logic := '0';
   signal SerialOps          : std_logic := '0';
   signal nWrE               : std_logic := '1';
   signal FollowRomEN        : std_logic := '0';
   signal ZoneSlotCE         : std_logic_vector(1 downto 0) := "10";
   signal ZoneAlloc          : std_logic_vector(1 downto 0) := "00";
   signal ZoneSlotN          : t_zone := (others => (others => '0'));

   signal nM1, nMreq, nRd, nWr, nRomEN, A14, A15 : std_logic;
   signal nEepAct            : std_logic;
   signal nEpChipE           : std_logic;
   signal BusHack            : std_logic;
   signal ep_slot            : std_logic_vector(4 downto 0);

   ----------------------------------------------------------------------------------------------
   -- Cache
   ----------------------------------------------------------------------------------------------
   type t_last    is array (0 to 1) of std_logic_vector(4 downto 0);
   signal last_pg            : t_last := (others => (others => '0'));
   signal dan_rd             : std_logic;
   signal miss               : std_logic;

begin

   nRst   <= not reset_i;
   nM1    <= not m1_i;
   nMreq  <= not mreq_i;
   nRd    <= not rd_i;
   nWr    <= not wr_i;
   nRomEN <= not romen_i;
   A14    <= cpu_addr_i(14);
   A15    <= cpu_addr_i(15);

   -- Espera como la ve el Z80 (en el flanco de bajada de PHI)
   p_wait : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if phi_en_n_i = '1' then
            WaitSignal <= ready_i;
         end if;
      end if;
   end process p_wait;

   -- Captura del opcode (M1). nm1delay se salta el primer flanco con M1 = 0 (T2).
   p_fetch : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if phi_en_p_i = '1' then
            if nRst = '1' then
               nm1delay <= nM1;
               if nRd = '0' and nm1delay = '0' and nMreq = '0' and WaitSignal = '1' then
                  OpFetchD <= cpu_data_i;
                  OpReady  <= '1';
                  RETOpCode   <= '1' when cpu_data_i = x"C9" else '0';
                  LDAHLOpCode <= '1' when cpu_data_i = x"7E" else '0';
               else
                  OpReady <= '0';
               end if;
            else
               OpReady     <= '0';
               RETOpCode   <= '0';
               LDAHLOpCode <= '0';
            end if;
         end if;
      end if;
   end process p_fetch;

   -- Disparo: tres o mas FD seguidos
   p_trigger : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if phi_en_n_i = '1' then
            if nRst = '1' then
               if OpReady = '1' then
                  if OpFetchD = x"FD" then
                     if FDCnt < 3 then
                        FDCnt <= FDCnt + 1;
                     end if;
                     CmdTrigger <= '0';
                  else
                     if FDCnt > 2 then
                        CmdTrigger <= '1';
                     else
                        CmdTrigger <= '0';
                     end if;
                     FDCnt <= 0;
                  end if;
               end if;
            else
               FDCnt      <= 0;
               CmdTrigger <= '0';
            end if;
         end if;
      end if;
   end process p_trigger;

   -- Dato del comando: la escritura de la instruccion disparada
   p_data : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if phi_en_p_i = '1' then
            if nRst = '1' then
               if nMreq = '0' and nWr = '0' and CmdTrigger = '1' and WaitSignal = '1' then
                  DataFetchD   <= cpu_data_i;
                  CommandReady <= '1';
               else
                  CommandReady <= '0';
               end if;
            else
               CommandReady <= '0';
            end if;
         end if;
      end if;
   end process p_data;

   -- Comandos
   p_cmd : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if phi_en_n_i = '1' then
            if nRst = '1' then
               if RETOpCode = '0' or RetWait = '0' then
                  if Disable_Commands = '0' and CommandReady = '1' then
                     RetWait <= '0';   -- un comando cancela la accion pendiente
                     case OpFetchD is
                        when x"77" =>                    -- LD (IY+n),A: configuracion
                           if DataFetchD(7) = '0' then
                              SerialOps <= DataFetchD(0);
                              nWrE      <= not DataFetchD(1);
                              FRZone    <= DataFetchD(4 downto 3);
                           elsif DataFetchD(6) = '1' then -- espera al siguiente RET
                              RetWait         <= '1';
                              Dly_ReqDisable  <= DataFetchD(5);
                              Dly_FollowRomEN <= DataFetchD(4);
                              Dly_ZoneAlloc   <= DataFetchD(3 downto 2);
                              Dly_ZoneSlotCE  <= DataFetchD(1 downto 0);
                           else                          -- ya
                              Disable_Commands <= DataFetchD(5);
                              ZoneAlloc        <= DataFetchD(3 downto 2);
                              ZoneSlotCE       <= DataFetchD(1 downto 0);
                           end if;
                        when x"70" =>                    -- LD (IY+n),B: zona 0
                           ZoneSlotCE(0) <= DataFetchD(5);
                           ZoneSlotN(0)  <= DataFetchD(4 downto 0);
                        when x"71" =>                    -- LD (IY+n),C: zona 1
                           ZoneSlotCE(1) <= DataFetchD(5);
                           ZoneSlotN(1)  <= DataFetchD(4 downto 0);
                        when others =>
                           null;
                     end case;
                  end if;
               else                                      -- RET con una accion pendiente
                  RetWait          <= '0';
                  ZoneSlotCE       <= Dly_ZoneSlotCE;
                  ZoneAlloc        <= Dly_ZoneAlloc;
                  Disable_Commands <= Dly_ReqDisable;
                  FollowRomEN      <= Dly_FollowRomEN;
                  if Dly_FollowRomEN = '1' then
                     ZoneSlotN(0) <= "111" & FRZone;
                  end if;
               end if;
            else
               -- Reset: botones sin pulsar (Button = Button2 = 1)
               SerialOps        <= '0';
               nWrE             <= '1';
               ZoneSlotN        <= (others => (others => '0'));
               ZoneSlotCE       <= "10";
               ZoneAlloc        <= "00";
               FRZone           <= "00";
               FollowRomEN      <= '0';
               Disable_Commands <= '0';
               RetWait          <= '0';
               Dly_FollowRomEN  <= '0';
               Dly_ReqDisable   <= '0';
               Dly_ZoneSlotCE   <= "00";
               Dly_ZoneAlloc    <= "00";
            end if;
         end if;
      end if;
   end process p_cmd;

   -- Mapeador (combinacional, igual que el CPLD)
   BusHack  <= '1' when nM1 = '1' and LDAHLOpCode = '1' and nMreq = '0' and nRd = '0' and SerialOps = '1'
               else '0';

   nEepAct  <= '1' when FollowRomEN = '1' and nRomEN = '1' and A14 = A15 else
               '0' when nMreq = '0' and A14 = '0' and A15 = ZoneAlloc(0) and ZoneSlotCE(0) = '0' else
               '0' when nMreq = '0' and A14 = '1' and A15 = ZoneAlloc(1) and ZoneSlotCE(1) = '0' else
               '1';

   nEpChipE <= '0' when nEepAct = '0' and nRd = '0' and BusHack = '0' else
               '0' when nEepAct = '0' and nWrE = '0' and nWr = '0' and BusHack = '0' else
               '1';

   ep_slot  <= ZoneSlotN(0) when A14 = '0' and A15 = ZoneAlloc(0) else ZoneSlotN(1);

   ----------------------------------------------------------------------------------------------
   -- Cache (v1.7, R2: page_cache.vhd, la misma que el cartucho del CPC+)
   ----------------------------------------------------------------------------------------------

   dan_rd  <= dan_i and not nEpChipE and rd_i;
   rd_o    <= dan_rd;
   wait_o  <= miss;

   -- Se protegen los ultimos slots leidos por cada mitad del mapa (las dos zonas)
   p_last : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if dan_i = '0' then
            last_pg <= (others => (others => '0'));
         elsif dan_rd = '1' and miss = '0' then
            last_pg(to_integer(unsigned'('0' & A14))) <= ep_slot;
         end if;
      end if;
   end process p_last;

   i_cache : entity work.page_cache
      port map (
         clk_i       => clk_i,
         active_i    => dan_i,
         warm_i      => '0',
         pages_i     => pages_i,
         rd_i        => dan_rd,
         req_page_i  => ep_slot,
         prot0_i     => last_pg(0),
         prot1_i     => last_pg(1),
         slot_o      => slot_o,
         eff_page_o  => open,
         miss_o      => miss,
         fill_tgl_o  => fill_tgl_o,
         fill_page_o => fill_page_o,
         fill_slot_o => fill_slot_o,
         fill_done_i => fill_done_i
      ); -- i_cache

end architecture synthesis;
