----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.7, auditoria R4): protocolo comun del CSR de carga de ficheros de M2M
--
-- cpc_roms, cpc_cart, cpc_tape y cpc_sna hablan con el firmware QNICE (M2M/rom/crts-and-roms.asm)
-- por la misma ventana de registros. Hasta la v1.6 cada uno tenia su copia de estas constantes
-- y de str2data; un cambio del protocolo habia que hacerlo en cuatro sitios.
--
--   Ventana: direcciones con qnice_addr(27 downto 12) = C_CSR_WINDOW.
--   C_CSR_STATUS  (escritura) peticion del firmware: C_REQ_IDLE / LDNG / ERR / OK
--                 (lectura)   la misma peticion, tal como se guardo
--   C_CSR_FS_LO/HI            tamano del fichero en bytes
--   C_CSR_PARSEST (lectura)   estado del analisis: C_RESP_IDLE / PARSING / READY / ERROR
--   C_CSR_PARSEE1 (lectura)   codigo de error propio de cada dispositivo (0 = sin error)
--   C_CSR_ERRSTR..+C_CSR_ERRLEN-1  mensaje de error, un caracter por palabra, acabado en 0
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package cpc_csr_pkg is

   constant C_CSR_WINDOW     : std_logic_vector(15 downto 0) := x"FFFF";
   constant C_CSR_STATUS     : std_logic_vector(11 downto 0) := x"000";
   constant C_CSR_FS_LO      : std_logic_vector(11 downto 0) := x"001";
   constant C_CSR_FS_HI      : std_logic_vector(11 downto 0) := x"002";
   constant C_CSR_PARSEST    : std_logic_vector(11 downto 0) := x"010";
   constant C_CSR_PARSEE1    : std_logic_vector(11 downto 0) := x"011";
   constant C_CSR_ERRSTR     : natural := 16#100#;
   constant C_CSR_ERRLEN     : natural := 32;

   constant C_REQ_IDLE       : std_logic_vector(3 downto 0) := "0000";
   constant C_REQ_LDNG       : std_logic_vector(3 downto 0) := "0001";
   constant C_REQ_ERR        : std_logic_vector(3 downto 0) := "0010";
   constant C_REQ_OK         : std_logic_vector(3 downto 0) := "0011";

   constant C_RESP_IDLE      : std_logic_vector(3 downto 0) := "0000";
   constant C_RESP_PARSING   : std_logic_vector(3 downto 0) := "0001";
   constant C_RESP_READY     : std_logic_vector(3 downto 0) := "0010";
   constant C_RESP_ERROR     : std_logic_vector(3 downto 0) := "0011";

   -- Caracter "index" (desde 0) de un mensaje, o 0 pasado el final
   pure function str2data(str : string; index : integer) return std_logic_vector;

   -- La palabra idx de la ventana es del mensaje de error
   pure function is_errstr(idx : natural) return boolean;

end package cpc_csr_pkg;

package body cpc_csr_pkg is

   pure function str2data(str : string; index : integer) return std_logic_vector is
   begin
      if index >= 0 and index + 1 <= str'length then
         return std_logic_vector(to_unsigned(character'pos(str(str'low + index)), 16));
      else
         return x"0000";
      end if;
   end function str2data;

   pure function is_errstr(idx : natural) return boolean is
   begin
      return idx >= C_CSR_ERRSTR and idx < C_CSR_ERRSTR + C_CSR_ERRLEN;
   end function is_errstr;

end package body cpc_csr_pkg;
