-- CPC4MEGA65 (v1.6, M10002): banco de pruebas del banco 2 de cpc_cart.vhd (ROM del Dandanator).
-- Lo lanza run_sim.sh (TBS="tb_cpc_cart_dan").
--
-- Carga por el bus QNICE (dispositivo C_DEV_CPC_DAN) una ROM en bruto de 3 slots de 16 KB y luego
-- hace de cpc_dan.vhd: pide rellenos de la cache (fill_tgl / fill_page / fill_slot) y comprueba
-- que llega fill_done y que la BRAM del hueco tiene los bytes del slot. La M10001 se colgaba
-- justo aqui: el final de p_fill devolvia F_IDLE cada ciclo con plus_r = '0' y el relleno no
-- arrancaba nunca (el Z80 se quedaba en WAIT en &0000).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
use work.qbus_pkg.all;
entity tb_cpc_cart_dan is end entity;
architecture sim of tb_cpc_cart_dan is
   signal qclk, mclk, hclk : std_logic := '0';
   signal qrst, hrst : std_logic := '1';
   signal dsel : std_logic := '0';
   signal q    : qbus_t := QBUS_IDLE;
   signal qdo  : std_logic_vector(15 downto 0);
   signal qwait : std_logic;
   signal done : boolean := false;

   signal b_we : std_logic;
   signal b_addr : std_logic_vector(17 downto 0);
   signal b_data : std_logic_vector(7 downto 0);
   signal c_begin, c_unload, c_loading, c_plus, c_dan : std_logic;
   signal pages : std_logic_vector(31 downto 0);
   signal cold, mdan : std_logic;
   signal f_tgl : std_logic := '0';
   signal f_page : std_logic_vector(4 downto 0) := (others => '0');
   signal f_slot : std_logic_vector(3 downto 0) := (others => '0');
   signal f_done : std_logic;
   signal fills : natural := 0;

   signal hw, hr, hwait, hvalid : std_logic;
   signal haddr : std_logic_vector(31 downto 0);
   signal hwd, hrd : std_logic_vector(15 downto 0);
   signal hbe : std_logic_vector(1 downto 0);
   signal hbc : std_logic_vector(7 downto 0);
   signal hcnt : natural := 0;
   constant BASE : natural := 16#380000#;
   constant SBASE : natural := 16#3E0000#;
   type hmem_t is array (0 to 524287) of std_logic_vector(15 downto 0);
   signal hmem : hmem_t := (others => x"DEAD");

   type bram_t is array (0 to 262143) of natural range 0 to 255;
   signal bram : bram_t := (others => 0);

   constant NSLOTS : natural := 3;
   function pat(p, o : natural) return natural is
   begin
      return (o + p * 53 + (o / 256) * 5 + 7) mod 256;
   end function;
begin
   qclk <= not qclk after 10 ns when not done;       -- 50 MHz
   mclk <= not mclk after 7.8125 ns when not done;   -- 64 MHz
   hclk <= not hclk after 5 ns when not done;        -- 100 MHz

   i_cart : entity work.cpc_cart generic map (G_BASE_ADDRESS => std_logic_vector(to_unsigned(BASE, 22)),
                                              G_SYS_BASE_ADDRESS => std_logic_vector(to_unsigned(SBASE, 22)))
   port map (
      qnice_clk_i => qclk, qnice_rst_i => qrst, qnice_sel_i => '0', qnice_sys_sel_i => '0',
      qnice_dan_sel_i => dsel,
      qnice_addr_i => q.addr, qnice_data_i => q.data, qnice_ce_i => q.ce, qnice_we_i => q.we,
      qnice_data_o => qdo, qnice_wait_o => qwait,
      bram_we_o => b_we, bram_addr_o => b_addr, bram_data_o => b_data,
      begin_o => c_begin, unload_o => c_unload, loading_o => c_loading, plus_o => c_plus, dan_o => c_dan,
      main_clk_i => mclk, main_sys_mode_i => '0', main_pages_o => pages, main_cold_o => cold,
      main_dan_o => mdan, main_fill_tgl_i => f_tgl,
      main_fill_page_i => f_page, main_fill_slot_i => f_slot, main_fill_done_o => f_done,
      hr_clk_i => hclk, hr_rst_i => hrst, hr_write_o => hw, hr_read_o => hr, hr_address_o => haddr,
      hr_writedata_o => hwd, hr_byteenable_o => hbe, hr_burstcount_o => hbc,
      hr_readdata_i => hrd, hr_readdatavalid_i => hvalid, hr_waitrequest_i => hwait);

   p_bram : process (qclk)
   begin
      if rising_edge(qclk) then
         if b_we = '1' then
            bram(to_integer(unsigned(b_addr))) <= to_integer(unsigned(b_data));
         end if;
      end if;
   end process;

   p_fills : process (mclk) begin if rising_edge(mclk) then if f_done = '1' then fills <= fills + 1; end if; end if; end process;

   -- La misma HyperRAM de juguete que tb_cpc_cart
   p_hr : process (hclk)
      variable pend : integer := -1;
      variable paddr, left : natural := 0;
   begin
      if rising_edge(hclk) then
         hcnt <= hcnt + 1;
         hvalid <= '0';
         if pend > 0 then pend := pend - 1;
         elsif pend = 0 and left > 0 then
            if (hcnt mod 7) /= 3 then
               hrd <= hmem(paddr); hvalid <= '1'; paddr := paddr + 1; left := left - 1;
            end if;
         end if;
         if hwait = '0' then
            if hw = '1' then
               assert unsigned(hbc) = 1 report "burst de escritura" severity failure;
               assert unsigned(haddr) >= BASE report "escritura fuera de la zona del cartucho" severity failure;
               if hbe(0) = '1' then hmem(to_integer(unsigned(haddr)) - BASE)(7 downto 0) <= hwd(7 downto 0); end if;
               if hbe(1) = '1' then hmem(to_integer(unsigned(haddr)) - BASE)(15 downto 8) <= hwd(15 downto 8); end if;
            elsif hr = '1' then
               assert left = 0 report "rafaga nueva con otra en vuelo" severity failure;
               paddr := to_integer(unsigned(haddr)) - BASE; left := to_integer(unsigned(hbc)); pend := 6;
            end if;
         end if;
      end if;
   end process;
   hwait <= '1' when (hcnt mod 5) = 2 else '0';

   p_main : process
      procedure wr(a : std_logic_vector(27 downto 0); d : natural) is
      begin
         wait until rising_edge(qclk);
         q <= (a, std_logic_vector(to_unsigned(d, 16)), '1', '1');
         loop
            wait until falling_edge(qclk);
            exit when qwait = '0';
         end loop;
         wait until rising_edge(qclk);
         q <= QBUS_IDLE;
      end procedure;
      procedure rdq(a : std_logic_vector(27 downto 0); v : out natural) is
      begin
         wait until rising_edge(qclk);
         q <= (a, (others => '0'), '1', '0');
         loop
            wait until falling_edge(qclk);
            wait until rising_edge(qclk);
            exit when qwait = '0';
         end loop;
         v := to_integer(unsigned(qdo));
         q <= QBUS_IDLE;
      end procedure;
      variable n : natural := 0;
      procedure wb(d : natural) is begin wr(baddr(n), d); n := n + 1; end;
      procedure clks(k : natural) is begin for i in 1 to k loop wait until rising_edge(mclk); end loop; end;
      -- Lo que hace cpc_dan.vhd en un fallo: pedir "copia el slot p al hueco h" y esperar
      procedure fill(p, h : natural) is
         variable f0, t : natural;
      begin
         f0 := fills;
         f_page <= std_logic_vector(to_unsigned(p, 5));
         f_slot <= std_logic_vector(to_unsigned(h, 4));
         clks(2);
         f_tgl <= not f_tgl;
         t := 0;
         while fills = f0 loop
            clks(1); t := t + 1;
            assert t < 200000 report "relleno colgado: slot " & integer'image(p) & " al hueco " &
                                     integer'image(h) & " (el Z80 se quedaria en WAIT)" severity failure;
         end loop;
         clks(4);
         for o in 0 to 16383 loop
            assert bram(h * 16384 + o) = pat(p, o)
               report "dato mal: slot " & integer'image(p) & " ofs " & integer'image(o) & " hueco " &
                      integer'image(h) & " lee " & integer'image(bram(h * 16384 + o)) &
                      " espera " & integer'image(pat(p, o))
               severity failure;
         end loop;
         report "OK: slot " & integer'image(p) & " -> hueco " & integer'image(h) & " en " &
                integer'image(t) & " ciclos";
      end;
      variable v : natural;
   begin
      wait for 200 ns; qrst <= '0'; hrst <= '0';
      dsel <= '1';
      wr(qaddr(16#FFFF#, 0), 1);
      for p in 0 to NSLOTS - 1 loop
         for o in 0 to 16383 loop wb(pat(p, o)); end loop;
      end loop;
      report "ROM del Dandanator de " & integer'image(n) & " bytes enviada";
      wr(qaddr(16#FFFF#, 1), n mod 65536); wr(qaddr(16#FFFF#, 2), n / 65536); wr(qaddr(16#FFFF#, 0), 3);
      rdq(qaddr(16#FFFF#, 16#10#), v);
      assert v = 2 report "el Dandanator no da READY: " & integer'image(v) severity failure;
      dsel <= '0';
      report "OK: carga de la ROM";

      wait for 200 us;   -- dan_o tarda C_HOLD ciclos de QNICE en encenderse
      assert c_dan = '1' and mdan = '1' report "no hay Dandanator" severity failure;
      assert c_plus = '0' report "el Dandanator ha encendido el CPC+" severity failure;
      assert pages = x"00000007" report "mapa de slots mal" severity failure;

      fill(0, 0);        -- el primero: lo que pide el Z80 en &0000 al salir del reset
      fill(2, 5);
      fill(1, 15);
      fill(0, 7);
      assert fills = 4 report "rellenos de mas o de menos" severity failure;

      -- Descarga
      dsel <= '1'; wr(qaddr(16#FFFF#, 0), 0); dsel <= '0';
      wait for 200 us;
      assert c_dan = '0' report "sigue el Dandanator tras descargar" severity failure;
      report "OK: descarga";
      report "TB_CART_DAN PASADO";
      done <= true;
      wait;
   end process;

   p_timeout : process begin wait for 400 ms; assert done report "TIMEOUT" severity failure; wait; end process;
end architecture;
