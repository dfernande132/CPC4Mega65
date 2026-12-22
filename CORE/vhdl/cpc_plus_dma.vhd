----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.5, Milestone 9, fase 3): sonido por DMA del ASIC del CPC+
--
-- Tres canales. Cada uno lee de la RAM (los primeros 64 KB) una instruccion de 16 bits por linea,
-- al empezar el HSYNC, y la ejecuta. Registros (pagina del ASIC):
--   &6C00+4c / +1 : direccion de la lista del canal c (SAR, bit 0 ignorado)
--   &6C02+4c      : preescalado de las pausas (una pausa de N dura N x (preescalado + 1) lineas)
--   &6C0F (DCSR)  : bits 2..0 activan los canales 2..0; escribir 1 en los bits 6..4 borra la
--                   interrupcion de los canales 0..2 (bit 6 = canal 0). Se lee en &6C00-&6C0F.
-- Instrucciones (palabra en formato Z80, byte bajo primero):
--   0RDD  LOAD   registro R del AY <- DD
--   1NNN  PAUSE  N veces el preescalado (0 = NOP)
--   2NNN  REPEAT el bloque siguiente se ejecuta N veces en total, y una con N=0 (marca el inicio)
--   4000  NOP;  bit 0 LOOP (vuelve al REPEAT si quedan vueltas), bit 4 INT (interrupcion del
--         canal), bit 5 STOP (apaga el canal). Se pueden combinar.
-- La escritura en el AY va directa a su registro (YM2149.sv, DMA_WE), sin tocar el registro que el
-- Z80 tiene elegido.
--
-- Escrito desde la especificacion publica del ASIC (Arnold V, CPCWiki).
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_plus_dma is
   port (
      clk_i       : in  std_logic;
      reset_i     : in  std_logic;
      run_i       : in  std_logic;                       -- modo Plus
      hsync_i     : in  std_logic;                       -- HSYNC del CRTC

      -- Z80
      we_i        : in  std_logic;                       -- escritura en &6C00-&6C0F
      addr_i      : in  std_logic_vector(3 downto 0);
      d_i         : in  std_logic_vector(7 downto 0);
      dcsr_o      : out std_logic_vector(6 downto 0);    -- bits 6..4 interrupciones, 2..0 canales
      irq_o       : out std_logic_vector(2 downto 0);    -- interrupcion de cada canal
      irq_clr_i   : in  std_logic_vector(2 downto 0);    -- borrado por el reconocimiento (IM 2)

      -- RAM
      mem_req_o   : out std_logic;
      mem_addr_o  : out std_logic_vector(15 downto 0);   -- direccion de la palabra (bit 0 = 0)
      mem_ack_i   : in  std_logic;                       -- pulso: mem_data_i vale
      mem_data_i  : in  std_logic_vector(15 downto 0);

      -- AY
      psg_we_o    : out std_logic;
      psg_reg_o   : out std_logic_vector(3 downto 0);
      psg_data_o  : out std_logic_vector(7 downto 0)
   );
end entity cpc_plus_dma;

architecture synthesis of cpc_plus_dma is

   type t_u16 is array (0 to 2) of unsigned(15 downto 0);
   type t_u12 is array (0 to 2) of unsigned(11 downto 0);
   type t_u8  is array (0 to 2) of unsigned(7 downto 0);
   signal sar       : t_u16 := (others => (others => '0'));
   signal loop_adr  : t_u16 := (others => (others => '0'));
   signal loop_cnt  : t_u12 := (others => (others => '0'));
   signal pause_cnt : t_u12 := (others => (others => '0'));
   signal presc     : t_u8  := (others => (others => '0'));
   signal presc_cnt : t_u8  := (others => (others => '0'));
   signal en        : std_logic_vector(2 downto 0) := (others => '0');
   signal irq       : std_logic_vector(2 downto 0) := (others => '0');

   type t_state is (D_IDLE, D_CH, D_FETCH, D_EXEC);
   signal st        : t_state := D_IDLE;
   signal ch        : natural range 0 to 2 := 0;
   signal hs_d      : std_logic := '0';
   signal word      : std_logic_vector(15 downto 0) := (others => '0');
   signal req       : std_logic := '0';

begin

   dcsr_o     <= irq(0) & irq(1) & irq(2) & '0' & en(2) & en(1) & en(0);
   irq_o      <= irq;
   mem_req_o  <= req;
   mem_addr_o <= std_logic_vector(sar(ch)(15 downto 1)) & '0';

   p_dma : process (clk_i)
      variable c : natural range 0 to 2;
   begin
      if rising_edge(clk_i) then
         psg_we_o <= '0';
         hs_d     <= hsync_i;

         case st is
            when D_IDLE =>
               if hsync_i = '1' and hs_d = '0' and run_i = '1' then
                  ch <= 0;
                  st <= D_CH;
               end if;

            when D_CH =>                                   -- este canal, en esta linea
               if en(ch) = '1' then
                  if pause_cnt(ch) = 1 and presc_cnt(ch) = 0 then
                     -- La pausa acaba en esta linea: la siguiente instruccion se lee ya en ella, asi
                     -- PAUSE N dura N x (preescalado + 1) lineas contando la suya (como el ASIC; antes
                     -- duraba una linea mas y las listas de Sonic se desfasaban 23 lineas por cuadro)
                     pause_cnt(ch) <= (others => '0');
                     req <= '1';
                     st  <= D_FETCH;
                  elsif pause_cnt(ch) /= 0 then
                     if presc_cnt(ch) = 0 then
                        presc_cnt(ch) <= presc(ch);
                        pause_cnt(ch) <= pause_cnt(ch) - 1;
                     else
                        presc_cnt(ch) <= presc_cnt(ch) - 1;
                     end if;
                     if ch = 2 then st <= D_IDLE; else ch <= ch + 1; end if;
                  else
                     req <= '1';
                     st  <= D_FETCH;
                  end if;
               elsif ch = 2 then
                  st <= D_IDLE;
               else
                  ch <= ch + 1;
               end if;

            when D_FETCH =>
               if mem_ack_i = '1' then
                  req      <= '0';
                  word     <= mem_data_i;
                  sar(ch)  <= sar(ch) + 2;
                  st       <= D_EXEC;
               end if;

            when D_EXEC =>
               -- Bit 15 no se usa; los bits 14:12 son operaciones independientes que se pueden
               -- combinar en una misma palabra (LOAD solo si los tres son 0), como en el ASIC.
               if word(14 downto 12) = "000" then          -- LOAD
                  psg_we_o   <= '1';
                  psg_reg_o  <= word(11 downto 8);
                  psg_data_o <= word(7 downto 0);
               else
                  if word(12) = '1' then                   -- PAUSE
                     pause_cnt(ch) <= unsigned(word(11 downto 0));
                     presc_cnt(ch) <= presc(ch);
                  end if;
                  if word(14) = '1' then
                     -- LOOP (STOP lo anula)
                     if word(0) = '1' and word(5) = '0' and loop_cnt(ch) /= 0 then
                        loop_cnt(ch) <= loop_cnt(ch) - 1;
                        sar(ch)      <= loop_adr(ch);
                     end if;
                     if word(4) = '1' then                 -- INT
                        irq(ch) <= '1';
                     end if;
                     if word(5) = '1' then                 -- STOP
                        en(ch) <= '0';
                     end if;
                  end if;
                  if word(13) = '1' then                   -- REPEAT (despues: gana sobre LOOP)
                     -- v1.7 (A2-01): N vueltas en total, LOOP salta N-1 veces; REPEAT 0 = 1 vuelta.
                     -- Medido en un 6128 Plus real con dmatest.dsk (0,1,2,3,4 -> 1,1,2,3,4), igual
                     -- que el fork de renaudguerin. Hasta la 1.6 eran N+1 (como Caprice32).
                     if word(11 downto 0) = x"000" then
                        loop_cnt(ch) <= (others => '0');
                     else
                        loop_cnt(ch) <= unsigned(word(11 downto 0)) - 1;
                     end if;
                     loop_adr(ch) <= sar(ch);              -- ya apunta a la siguiente
                  end if;
               end if;
               if ch = 2 then st <= D_IDLE; else ch <= ch + 1; st <= D_CH; end if;
         end case;

         -- Z80 (despues: gana sobre el motor)
         if we_i = '1' then
            c := to_integer(unsigned(addr_i(3 downto 2)) mod 3);
            if addr_i = "1111" then
               en <= d_i(2 downto 0);
               for k in 0 to 2 loop
                  if d_i(6 - k) = '1' then irq(k) <= '0'; end if;
               end loop;
            elsif addr_i(3 downto 2) /= "11" then
               case addr_i(1 downto 0) is
                  when "00"   => sar(c)(7 downto 0)  <= unsigned(d_i(7 downto 1) & '0');
                  when "01"   => sar(c)(15 downto 8) <= unsigned(d_i);
                  when "10"   => presc(c)            <= unsigned(d_i);
                  when others => null;
               end case;
            end if;
         end if;
         for k in 0 to 2 loop
            if irq_clr_i(k) = '1' then irq(k) <= '0'; end if;
         end loop;

         if reset_i = '1' or run_i = '0' then
            en        <= (others => '0');
            irq       <= (others => '0');
            pause_cnt <= (others => (others => '0'));
            req       <= '0';
            st        <= D_IDLE;
         end if;
      end if;
   end process p_dma;

end architecture synthesis;
