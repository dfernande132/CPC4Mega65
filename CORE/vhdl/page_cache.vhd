----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.7, auditoria R2): cache de paginas de 16 KB comun al cartucho del CPC+
-- (cpc_plus.vhd) y al Dandanator (cpc_dan.vhd)
--
-- Hasta la v1.6 las dos entidades tenian cada una su copia de la misma logica (slot_of,
-- page_of, resident, turno rotatorio con dos paginas protegidas y relleno por toggle). Ahora
-- esta aqui una sola vez.
--
-- Las 32 paginas (512 KB) estan en la HyperRAM (cpc_cart.vhd). Los 16 huecos son los 16 bancos
-- de la BRAM de ROM alta (cpc_roms.vhd). Una lectura de una pagina que no esta en ningun hueco
-- (miss_o) para al Z80 mientras cpc_cart copia la pagina al hueco elegido (~0,35 ms).
--
--   1. Pagina efectiva. Antes de buscarla, la pagina pedida se refleja segun las paginas que
--      trae el fichero (pages_i): primero modulo el tamano del cartucho redondeado a potencia
--      de 2 (un cartucho de 128 KB repite las paginas 0..7 en 8..15, como uno real sin esas
--      lineas de direccion: A2-12), y si aun falta y es de 16..31, la de 0..15 (la regla de
--      la v1.5). Asi una ROM de Dandanator mas pequena que 512 KB ya no lee lo que dejo en la
--      HyperRAM el fichero anterior (A3-04). La mascara se registra: pages_i no cambia
--      mientras active_i esta a '1'.
--
--   2. Eleccion del hueco. Por turnos, saltando los huecos de las dos paginas protegidas
--      (prot0_i/prot1_i: el CPC+ pasa las de la ROM baja y alta, el Dandanator las ultimas de
--      cada zona). Si no, una rutina que salta entre las dos se pisaria a si misma.
--
--   3. Estado inicial. Con active_i = '0' la cache se vacia. Con warm_i = '1' empieza con la
--      pagina n en el hueco n para n = 0..15 (el cartucho de juego del CPC+, que cpc_cart
--      carga directamente en la BRAM). Con warm_i = '0' empieza vacia (cartucho de sistema y
--      Dandanator). used marca los huecos con pagina, para no invalidar otra al expulsar uno
--      vacio (en la v1.6 el CPC+ en frio podia invalidar sin motivo una pagina ya copiada).
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity page_cache is
   port (
      clk_i          : in  std_logic;
      active_i       : in  std_logic;                       -- '0' = cache vacia (sin cartucho/ROM)
      warm_i         : in  std_logic;                       -- '1' = paginas 0..15 ya en sus huecos
      pages_i        : in  std_logic_vector(31 downto 0);   -- paginas que trae el fichero

      rd_i           : in  std_logic;                       -- lectura de la pagina req_page_i
      req_page_i     : in  std_logic_vector(4 downto 0);
      prot0_i        : in  std_logic_vector(4 downto 0);    -- paginas que no se expulsan
      prot1_i        : in  std_logic_vector(4 downto 0);

      slot_o         : out std_logic_vector(3 downto 0);    -- hueco de la pagina pedida
      eff_page_o     : out std_logic_vector(4 downto 0);    -- pagina pedida ya reflejada
      miss_o         : out std_logic;                       -- '1' = Z80 en WAIT

      fill_tgl_o     : out std_logic;                       -- cambia = copiar fill_page_o a fill_slot_o
      fill_page_o    : out std_logic_vector(4 downto 0);
      fill_slot_o    : out std_logic_vector(3 downto 0);
      fill_done_i    : in  std_logic                        -- pulso: copia terminada
   );
end entity page_cache;

architecture synthesis of page_cache is

   type t_slot_of is array (0 to 31) of unsigned(3 downto 0);
   type t_page_of is array (0 to 15) of unsigned(4 downto 0);
   function init_slot_of return t_slot_of is
      variable r : t_slot_of;
   begin
      for p in 0 to 31 loop r(p) := to_unsigned(p mod 16, 4); end loop;
      return r;
   end function;
   function init_page_of return t_page_of is
      variable r : t_page_of;
   begin
      for k in 0 to 15 loop r(k) := to_unsigned(k, 5); end loop;
      return r;
   end function;

   -- Mascara del tamano: 2^k - 1 con 2^k > la pagina mas alta que trae el fichero
   function size_mask(pages : std_logic_vector(31 downto 0)) return unsigned is
   begin
      for k in 4 downto 0 loop
         if pages(31 downto 2**k) /= (31 downto 2**k => '0') then
            return to_unsigned(2**(k+1) - 1, 5);
         end if;
      end loop;
      return "00000";                                         -- solo la pagina 0
   end function size_mask;

   signal mask       : unsigned(4 downto 0) := (others => '1');
   signal slot_of    : t_slot_of := init_slot_of;
   signal page_of    : t_page_of := init_page_of;
   signal used       : std_logic_vector(15 downto 0) := (others => '1');
   signal resident   : std_logic_vector(31 downto 0) := x"0000FFFF";
   signal eff_page   : unsigned(4 downto 0);
   signal eff_p0     : unsigned(4 downto 0);
   signal eff_p1     : unsigned(4 downto 0);
   signal miss       : std_logic;
   signal filling    : std_logic := '0';
   signal fill_tgl   : std_logic := '0';
   signal fill_page  : unsigned(4 downto 0) := (others => '0');
   signal fill_slot  : unsigned(3 downto 0) := (others => '0');
   signal rr         : unsigned(3 downto 0) := (others => '0');

   function mirror(p : std_logic_vector(4 downto 0); m : unsigned(4 downto 0);
                   pages : std_logic_vector(31 downto 0)) return unsigned is
      variable q : unsigned(4 downto 0);
   begin
      if pages = x"00000000" then
         return unsigned(p);
      end if;
      q := unsigned(p) and m;
      if q(4) = '1' and pages(to_integer(q)) = '0' then
         q(4) := '0';
      end if;
      return q;
   end function mirror;

begin

   p_mask : process (clk_i)
   begin
      if rising_edge(clk_i) then
         mask <= size_mask(pages_i);
      end if;
   end process p_mask;

   eff_page <= mirror(req_page_i, mask, pages_i);
   eff_p0   <= mirror(prot0_i, mask, pages_i);
   eff_p1   <= mirror(prot1_i, mask, pages_i);

   miss   <= rd_i and not resident(to_integer(eff_page));
   miss_o <= miss;
   slot_o <= std_logic_vector(slot_of(to_integer(eff_page)));
   eff_page_o <= std_logic_vector(eff_page);

   p_cache : process (clk_i)
      variable v_slot : unsigned(3 downto 0);
      variable v_s0, v_s1 : unsigned(3 downto 0);
      variable v_ok0, v_ok1 : boolean;
   begin
      if rising_edge(clk_i) then
         if active_i = '0' then
            slot_of <= init_slot_of;
            page_of <= init_page_of;
            if warm_i = '1' then
               used     <= (others => '1');
               resident <= x"0000FFFF";
            else
               used     <= (others => '0');
               resident <= (others => '0');
            end if;
            filling <= '0';
            rr      <= (others => '0');
         elsif filling = '0' then
            if miss = '1' then
               v_s0  := slot_of(to_integer(eff_p0));
               v_s1  := slot_of(to_integer(eff_p1));
               v_ok0 := resident(to_integer(eff_p0)) = '1';
               v_ok1 := resident(to_integer(eff_p1)) = '1';
               v_slot := rr;
               for t in 0 to 2 loop
                  if (v_ok0 and v_slot = v_s0) or (v_ok1 and v_slot = v_s1) then
                     v_slot := v_slot + 1;
                  end if;
               end loop;
               if used(to_integer(v_slot)) = '1' then
                  resident(to_integer(page_of(to_integer(v_slot)))) <= '0';   -- el que sale
               end if;
               used(to_integer(v_slot)) <= '0';
               fill_page <= eff_page;
               fill_slot <= v_slot;
               fill_tgl  <= not fill_tgl;
               filling   <= '1';
            end if;
         elsif fill_done_i = '1' then
            slot_of(to_integer(fill_page)) <= fill_slot;
            page_of(to_integer(fill_slot)) <= fill_page;
            used(to_integer(fill_slot))     <= '1';
            resident(to_integer(fill_page)) <= '1';
            rr      <= fill_slot + 1;
            filling <= '0';
         end if;
      end if;
   end process p_cache;

   fill_tgl_o  <= fill_tgl;
   fill_page_o <= std_logic_vector(fill_page);
   fill_slot_o <= std_logic_vector(fill_slot);

end architecture synthesis;
