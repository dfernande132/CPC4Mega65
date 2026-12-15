-- CPC4MEGA65 (v1.5, M9): modelo VHDL de CORE/plus/asic_unlock.v SOLO para simular cpc_plus.vhd
-- con GHDL (que no compila Verilog). Misma maquina de estados que la rama write_strobe del
-- original; las entradas sna_* se ignoran. El original se prueba aparte con iverilog.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity asic_unlock is
   port (clk : in std_logic; RESET_N : in std_logic; write_strobe : in std_logic;
         write_data : in std_logic_vector(7 downto 0); unlocked : out std_logic;
         sna_load : in std_logic; sna_unlock : in std_logic; sna_seq_state : in std_logic_vector(4 downto 0);
         snap_unlock_progress : out std_logic_vector(5 downto 0));
end entity;
architecture sim of asic_unlock is
   type t is array (0 to 12) of std_logic_vector(7 downto 0);
   constant SEQ : t := (x"FF", x"77", x"B3", x"51", x"A8", x"D4", x"62", x"39", x"9C", x"46", x"2B", x"15", x"8A");
   signal u, m, pn : std_logic := '0';
   signal idx : natural range 0 to 13 := 0;
begin
   unlocked <= u; snap_unlock_progress <= (others => '0');
   process (clk, RESET_N)
   begin
      if RESET_N = '0' then u <= '0'; m <= '0'; pn <= '0'; idx <= 0;
      elsif rising_edge(clk) then
         if write_strobe = '1' then
            pn <= '1' when write_data /= x"00" else '0';
            if m = '0' then
               if pn = '1' and write_data = x"00" then m <= '1'; idx <= 0; end if;
            elsif idx < 13 then
               if write_data = SEQ(idx) then idx <= idx + 1;
               elsif idx = 0 and write_data = x"00" then m <= '1'; idx <= 0;
               else m <= pn when write_data = x"00" else '0'; idx <= 0; end if;
            else
               u <= '1' when write_data = x"CD" else '0';
               m <= pn when write_data = x"00" else '0'; idx <= 0;
            end if;
         end if;
      end if;
   end process;
end architecture;
