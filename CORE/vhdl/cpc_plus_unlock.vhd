----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.7): desbloqueo del ASIC del CPC+
--
-- Sustituye a CORE/plus/asic_unlock.v (copiado del fork de renaudguerin, que no tiene fichero de
-- licencia; auditoria de la 1.6, L-01). Es una implementacion propia de la regla publica del
-- ASIC (Arnold V, apartado 2.11, y CPCWiki "Plus ASIC"):
--
--   - Cada byte escrito en el selector de registro del CRTC (&BCxx) entra aqui (strobe_i).
--   - Un byte distinto de 0 seguido de un 0 sincroniza: a partir de ahi se espera la secuencia
--     fija FF 77 B3 51 A8 D4 62 39 9C 46 2B 15 8A. Mas ceros antes del FF siguen esperando (lo
--     hace el cargador de Switchblade).
--   - El byte que sigue a la secuencia decide: CD desbloquea y cualquier otro bloquea. El EE que
--     se suele escribir despues no cuenta.
--   - Un byte equivocado a mitad de la secuencia la anula sin cambiar el estado, y si es un 0
--     despues de un byte distinto de 0 vuelve a sincronizar.
--
-- Comportamiento igual al de asic_unlock.v (comprobado con tb_cpc_plus y tb_cpc_plus2), sin las
-- entradas de instantaneas (este core no carga SNA del Plus). Reset sincrono.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_plus_unlock is
   port (
      clk_i      : in  std_logic;
      reset_i    : in  std_logic;
      strobe_i   : in  std_logic;                      -- escritura en &BCxx
      data_i     : in  std_logic_vector(7 downto 0);
      unlocked_o : out std_logic
   );
end entity cpc_plus_unlock;

architecture synthesis of cpc_plus_unlock is

   type t_seq is array (0 to 12) of std_logic_vector(7 downto 0);
   constant C_SEQ : t_seq := (x"FF", x"77", x"B3", x"51", x"A8", x"D4", x"62",
                              x"39", x"9C", x"46", x"2B", x"15", x"8A");

   signal unlocked : std_logic := '0';
   signal synced   : std_logic := '0';                 -- se ha visto "distinto de 0, 0"
   signal last_nz  : std_logic := '0';                 -- el byte anterior no era 0
   signal pos      : natural range 0 to 13 := 0;       -- bytes de la secuencia ya vistos

begin

   unlocked_o <= unlocked;

   p_unlock : process (clk_i)
      variable v_zero : boolean;
   begin
      if rising_edge(clk_i) then
         if strobe_i = '1' then
            v_zero := data_i = x"00";
            if v_zero then
               last_nz <= '0';
            else
               last_nz <= '1';
            end if;

            if synced = '0' then
               if last_nz = '1' and v_zero then
                  synced <= '1';
                  pos    <= 0;
               end if;
            elsif pos < 13 then
               if data_i = C_SEQ(pos) then
                  pos <= pos + 1;
               elsif pos = 0 and v_zero then
                  null;                                -- otro 0 antes del FF: sigue esperando
               else
                  pos <= 0;
                  if last_nz = '1' and v_zero then
                     synced <= '1';
                  else
                     synced <= '0';
                  end if;
               end if;
            else
               if data_i = x"CD" then
                  unlocked <= '1';
               else
                  unlocked <= '0';
               end if;
               pos <= 0;
               if last_nz = '1' and v_zero then
                  synced <= '1';
               else
                  synced <= '0';
               end if;
            end if;
         end if;

         if reset_i = '1' then
            unlocked <= '0';
            synced   <= '0';
            last_nz  <= '0';
            pos      <= 0;
         end if;
      end if;
   end process p_unlock;

end architecture synthesis;
