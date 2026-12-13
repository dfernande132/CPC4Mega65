----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.5, Milestone 9, fase 1): el ASIC del CPC+ (6128+), lo minimo para arrancar
-- el cartucho de sistema
--
-- Con un cartucho .CPR cargado (cpc_roms.vhd, plus_i = '1') el CPC es un 6128+: no tiene ROMs
-- propias, la ROM baja y la alta salen de las paginas de 16 KB del cartucho, y el Gate Array
-- pinta con la paleta de 12 bits del ASIC. Este bloque mira el bus del Z80 (no lo conduce, salvo
-- las lecturas de la pagina del ASIC) y decide:
--
--   1. Desbloqueo del ASIC. La secuencia de 17 bytes escrita en el selector de registro del
--      CRTC (&BCxx): asic_unlock.v, copiado tal cual del fork de renaudguerin.
--
--   2. MMU del cartucho (reglas del ASIC, igual que rtl/plus/plus_mmu.v de ese fork):
--        ROM alta (&C000-&FFFF), elegida con el puerto de seleccion de ROM (&DFxx, A13=0):
--          128..255 -> pagina valor(4:0); 7 -> pagina 3 (AMSDOS); el resto -> pagina 1 (BASIC)
--        ROM baja: RMR2 (Gate Array, 101xxxxx, solo con el ASIC desbloqueado):
--          bits 4:3 = posicion (00 &0000, 01 &4000, 10 &8000, 11 &0000 + pagina del ASIC en
--          &4000-&7FFF), bits 2:0 = pagina del cartucho (0..7).
--        Las dos se apagan con los bits 2 y 3 del MRER del Gate Array (100xxxxx), igual que en
--        un CPC normal. El Gate Array ya no ve las escrituras 101xxxxx con el ASIC desbloqueado
--        (PLUS_UNLOCKED en ga40010.sv).
--      La BRAM solo guarda 16 paginas (256 KB): las paginas 16..31 se reflejan en las 0..15, como
--      en un cartucho real que no conecta esas lineas de direccion.
--
--   3. Pagina del ASIC (&4000-&7FFF con RMR2 posicion 11). En la fase 1 solo existe la paleta,
--      &6400-&643F (32 entradas: plumas 0..15, borde 16 y plumas de sprites 17..31). Cada entrada
--      son dos bytes: el par {R, B} y el impar {0, G}, de 4 bits cada componente. Las lecturas
--      del resto de la pagina devuelven &FF y las escrituras se ignoran (sprites, interrupciones
--      programables, scroll y DMA son las fases 2 y 3). Mientras la pagina esta abierta la RAM de
--      debajo no se lee ni se escribe.
--
--   4. Escrituras de color del Gate Array (01xxxxxx). En un Plus de verdad el ASIC las recoge y
--      escribe en su paleta el color equivalente de 12 bits. La tabla de equivalencias es la de
--      asic_regs.v (legacy_colour_gbr) del mismo fork.
--
--   5. Video. En modo Plus el Gate Array pinta con tintas identidad (pluma i -> codigo i, borde
--      -> 16) y saca ese codigo por pen_i; aqui se busca en la paleta y sale RGB de 8 bits, con
--      la misma latencia que color_mix.sv (un registro con ce_pix).
--
-- Origen: las reglas del ASIC (MMU, RMR2, desbloqueo, formato y tabla de la paleta) vienen del
-- fork Plus/GX4000 de renaudguerin (https://github.com/renaudguerin/Amstrad_MiSTer, GPL, ver su
-- CREDITS.md), que a su vez cita la documentacion Arnold V del ASIC y CPCWiki. Solo se ha
-- copiado asic_unlock.v; lo demas esta reescrito aqui en VHDL para este core.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_plus is
   port (
      clk_i          : in  std_logic;
      reset_i        : in  std_logic;                       -- reset del CPC
      plus_i         : in  std_logic;                       -- hay cartucho: modo 6128+

      -- Bus del Z80 (Amstrad_motherboard)
      cpu_addr_i     : in  std_logic_vector(15 downto 0);
      cpu_dout_i     : in  std_logic_vector(7 downto 0);
      iorq_i         : in  std_logic;
      wr_i           : in  std_logic;
      mem_rd_i       : in  std_logic;
      mem_wr_i       : in  std_logic;

      unlocked_o     : out std_logic;                       -- al Gate Array (PLUS_UNLOCKED)
      cart_rd_o      : out std_logic;                       -- esta lectura es del cartucho
      cart_page_o    : out std_logic_vector(3 downto 0);    -- pagina del cartucho (BRAM)
      asic_sel_o     : out std_logic;                       -- el acceso es a la pagina del ASIC
      asic_q_o       : out std_logic_vector(7 downto 0);    -- lo que lee el Z80 de ella

      -- Video
      ce_pix_i       : in  std_logic;
      pen_i          : in  std_logic_vector(5 downto 0);    -- {blank, codigo} del Gate Array
      red_o          : out std_logic_vector(7 downto 0);
      green_o        : out std_logic_vector(7 downto 0);
      blue_o         : out std_logic_vector(7 downto 0)
   );
end entity cpc_plus;

architecture synthesis of cpc_plus is

   -- {G, R, B}, 4 bits cada uno (asic_regs.v, legacy_colour_gbr)
   type t_pal is array (0 to 31) of std_logic_vector(11 downto 0);
   constant C_LEGACY : t_pal := (
      x"666", x"666", x"F06", x"FF6", x"006", x"0F6", x"606", x"6F6",
      x"0F6", x"FF6", x"FF0", x"FFF", x"0F0", x"0FF", x"6F0", x"6FF",
      x"006", x"F06", x"F00", x"F0F", x"000", x"00F", x"600", x"60F",
      x"066", x"F66", x"F60", x"F6F", x"060", x"06F", x"660", x"66F");

   signal pal          : t_pal := (others => x"000");

   signal io_wr        : std_logic;
   signal io_wr_d      : std_logic := '0';
   signal io_wr_rise   : std_logic;
   signal mem_wr_d     : std_logic := '0';
   signal mem_wr_rise  : std_logic;

   signal unlocked     : std_logic;
   signal crtc_strobe  : std_logic;

   signal rmr2         : std_logic_vector(4 downto 0) := (others => '0');
   signal romsel       : std_logic_vector(7 downto 0) := (others => '0');
   signal lrom_off     : std_logic := '0';
   signal hrom_off     : std_logic := '0';
   signal pensel       : std_logic_vector(4 downto 0) := (others => '0');

   signal low_loc      : std_logic_vector(1 downto 0);
   signal aspage_on    : std_logic;
   signal asic_sel     : std_logic;
   signal high_page    : std_logic_vector(4 downto 0);
   signal pal_idx      : natural range 0 to 31;

   signal rgb          : std_logic_vector(11 downto 0) := (others => '0');
   signal reset_n_r    : std_logic := '0';

begin

   io_wr       <= iorq_i and wr_i;
   io_wr_rise  <= io_wr and not io_wr_d;
   mem_wr_rise <= mem_wr_i and not mem_wr_d;

   -- Selector de registro del CRTC: &BC00 (A14 = 0, A9 = 0, A8 = 0)
   crtc_strobe <= io_wr_rise and plus_i and not cpu_addr_i(14) and not cpu_addr_i(9) and not cpu_addr_i(8);

   i_asic_unlock : entity work.asic_unlock
      port map (
         clk                  => clk_i,
         RESET_N              => reset_n_r,
         write_strobe         => crtc_strobe,
         write_data           => cpu_dout_i,
         unlocked             => unlocked,
         sna_load             => '0',
         sna_unlock           => '0',
         sna_seq_state        => (others => '0'),
         snap_unlock_progress => open
      ); -- i_asic_unlock

   unlocked_o <= unlocked and plus_i;

   -- asic_unlock.v tiene reset asincrono: se le da registrado, sin glitches
   p_reset : process (clk_i)
   begin
      if rising_edge(clk_i) then
         reset_n_r <= not reset_i;
      end if;
   end process p_reset;

   ----------------------------------------------------------------------------------------------
   -- Registros que el ASIC espia del bus
   ----------------------------------------------------------------------------------------------

   p_regs : process (clk_i)
   begin
      if rising_edge(clk_i) then
         io_wr_d  <= io_wr;
         mem_wr_d <= mem_wr_i;

         if io_wr_rise = '1' then
            -- Gate Array: A15 = 0, A14 = 1
            if cpu_addr_i(15 downto 14) = "01" then
               case cpu_dout_i(7 downto 6) is
                  when "00" =>                                     -- seleccion de pluma
                     pensel <= cpu_dout_i(4 downto 0);
                  when "01" =>                                     -- color de la pluma
                     if pensel(4) = '1' then
                        pal(16) <= C_LEGACY(to_integer(unsigned(cpu_dout_i(4 downto 0))));
                     else
                        pal(to_integer(unsigned(pensel(3 downto 0)))) <=
                           C_LEGACY(to_integer(unsigned(cpu_dout_i(4 downto 0))));
                     end if;
                  when "10" =>
                     if cpu_dout_i(5) = '1' and unlocked = '1' then
                        rmr2 <= cpu_dout_i(4 downto 0);                -- RMR2
                     else
                        lrom_off <= cpu_dout_i(2);                     -- MRER
                        hrom_off <= cpu_dout_i(3);
                     end if;
                  when others =>
                     null;                                             -- RAM (lo hace la MMU)
               end case;
            end if;

            -- Seleccion de ROM alta: A13 = 0
            if cpu_addr_i(13) = '0' then
               romsel <= cpu_dout_i;
            end if;
         end if;

         -- Paleta en la pagina del ASIC: &6400-&643F
         if mem_wr_rise = '1' and asic_sel = '1' and cpu_addr_i(13 downto 6) = "10010000" then
            if cpu_addr_i(0) = '0' then
               pal(pal_idx)(7 downto 0)  <= cpu_dout_i;                -- {R, B}
            else
               pal(pal_idx)(11 downto 8) <= cpu_dout_i(3 downto 0);    -- G
            end if;
         end if;

         if reset_i = '1' then
            rmr2     <= (others => '0');
            romsel   <= (others => '0');
            lrom_off <= '0';
            hrom_off <= '0';
            pensel   <= (others => '0');
            -- Un reset del Gate Array deja las plumas en el color 0 (gris) y el borde en el 16
            for i in 0 to 15 loop
               pal(i) <= C_LEGACY(0);
            end loop;
            pal(16) <= C_LEGACY(16);
         end if;
      end if;
   end process p_regs;

   pal_idx <= to_integer(unsigned(cpu_addr_i(5 downto 1)));

   ----------------------------------------------------------------------------------------------
   -- Decodificacion de memoria (combinacional, igual que el Gate Array)
   ----------------------------------------------------------------------------------------------

   aspage_on <= plus_i and unlocked when rmr2(4 downto 3) = "11" else '0';
   asic_sel  <= aspage_on and (mem_rd_i or mem_wr_i) when cpu_addr_i(15 downto 14) = "01" else '0';
   asic_sel_o <= asic_sel;

   low_loc   <= "00" when rmr2(4 downto 3) = "11" else rmr2(4 downto 3);

   high_page <= romsel(4 downto 0) when romsel(7) = '1' else
                "00011"            when romsel = x"07" else
                "00001";

   p_decode : process (all)
   begin
      cart_rd_o   <= '0';
      cart_page_o <= (others => '0');
      if plus_i = '1' and mem_rd_i = '1' and asic_sel = '0' then
         if cpu_addr_i(15 downto 14) = "11" and hrom_off = '0' then
            cart_rd_o   <= '1';
            cart_page_o <= high_page(3 downto 0);
         elsif cpu_addr_i(15 downto 14) = low_loc and lrom_off = '0' then
            cart_rd_o   <= '1';
            cart_page_o <= '0' & rmr2(2 downto 0);
         end if;
      end if;
      -- La BRAM necesita la pagina tambien fuera del ciclo de lectura (su dato sale un ciclo
      -- despues de la direccion): se da siempre la de la zona a la que apunta el Z80.
      if plus_i = '1' and mem_rd_i = '0' then
         if cpu_addr_i(15 downto 14) = "11" then
            cart_page_o <= high_page(3 downto 0);
         else
            cart_page_o <= '0' & rmr2(2 downto 0);
         end if;
      end if;
   end process p_decode;

   p_asic_read : process (all)
   begin
      asic_q_o <= x"FF";
      if cpu_addr_i(13 downto 6) = "10010000" then
         if cpu_addr_i(0) = '0' then
            asic_q_o <= pal(pal_idx)(7 downto 0);
         else
            asic_q_o <= x"0" & pal(pal_idx)(11 downto 8);
         end if;
      end if;
   end process p_asic_read;

   ----------------------------------------------------------------------------------------------
   -- Video: pluma -> paleta de 12 bits
   ----------------------------------------------------------------------------------------------

   p_video : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if ce_pix_i = '1' then
            if pen_i(5) = '1' then
               rgb <= (others => '0');
            else
               rgb <= pal(to_integer(unsigned(pen_i(4 downto 0))));
            end if;
         end if;
      end if;
   end process p_video;

   -- 4 bits -> 8 bits: 0..15 -> 0..255
   green_o <= rgb(11 downto 8) & rgb(11 downto 8);
   red_o   <= rgb(7 downto 4)  & rgb(7 downto 4);
   blue_o  <= rgb(3 downto 0)  & rgb(3 downto 0);

end architecture synthesis;
