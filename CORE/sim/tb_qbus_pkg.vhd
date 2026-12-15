-- Modelo minimo del bus de dispositivos QNICE tal y como lo usa el Shell de M2M
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
package qbus_pkg is
   type qbus_t is record
      addr : std_logic_vector(27 downto 0);
      data : std_logic_vector(15 downto 0);
      ce   : std_logic;
      we   : std_logic;
   end record;
   constant QBUS_IDLE : qbus_t := ((others => '0'), (others => '0'), '0', '0');
   function qaddr(win : natural; off : natural) return std_logic_vector;
   function baddr(n : natural) return std_logic_vector;   -- byte n de la ventana de datos
end package;
package body qbus_pkg is
   function qaddr(win : natural; off : natural) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned(win, 16)) & std_logic_vector(to_unsigned(off, 12));
   end function;
   function baddr(n : natural) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned(n, 28));
   end function;
end package body;
