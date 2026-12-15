-- CPC4MEGA65 (v1.5, M9): banco de pruebas del cartucho .CPR en HyperRAM con cache de paginas
-- (cpc_cart.vhd + cpc_plus.vhd). Lo lanza run_sim.sh (TBS="tb_cpc_cart").
--
-- Carga un .CPR con las paginas 0-3, 16, 17, 18, 20 y 31 por el bus QNICE (como el Shell de
-- M2M), y luego hace de Z80: desbloquea el ASIC, pone la ROM baja en la pagina 2 y recorre
-- paginas de la ROM alta hasta forzar expulsiones de la cache. En cada lectura comprueba que el
-- byte de la BRAM de la cache es el del fichero. La BRAM se modela aqui (16 huecos de 16 KB).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
use work.qbus_pkg.all;
entity tb_cpc_cart is end entity;
architecture sim of tb_cpc_cart is
   signal qclk, mclk, hclk : std_logic := '0';
   signal qrst, hrst : std_logic := '1';
   signal sel  : std_logic := '0';
   signal ssel : std_logic := '0';                  -- M9203: cartucho de sistema
   signal sys_mode : std_logic := '0';
   signal cold : std_logic;
   signal salt : natural := 0;                      -- distingue los datos del de sistema
   signal begins, unloads : natural := 0;
   signal q    : qbus_t := QBUS_IDLE;
   signal qdo  : std_logic_vector(15 downto 0);
   signal qwait : std_logic;
   signal done : boolean := false;

   -- cpc_cart -> BRAM / cpc_roms
   signal b_we : std_logic;
   signal b_addr : std_logic_vector(17 downto 0);
   signal b_data : std_logic_vector(7 downto 0);
   signal c_begin, c_unload, c_loading, c_plus : std_logic;

   -- core
   signal plus : std_logic := '0';
   signal reset : std_logic := '1';
   signal addr : std_logic_vector(15 downto 0) := (others => '0');
   signal dout : std_logic_vector(7 downto 0) := (others => '0');
   signal iorq, zwr, mrd, mwr : std_logic := '0';
   signal unl, crd, asel, cwait : std_logic;
   signal slot : std_logic_vector(3 downto 0);
   signal aq : std_logic_vector(7 downto 0);
   signal pages : std_logic_vector(31 downto 0);
   signal f_tgl, f_done : std_logic;
   signal f_page : std_logic_vector(4 downto 0);
   signal f_slot : std_logic_vector(3 downto 0);
   signal r, g, b : std_logic_vector(7 downto 0);

   -- HyperRAM
   signal hw, hr, hwait, hvalid : std_logic;
   signal haddr : std_logic_vector(31 downto 0);
   signal hwd, hrd : std_logic_vector(15 downto 0);
   signal hbe : std_logic_vector(1 downto 0);
   signal hbc : std_logic_vector(7 downto 0);
   signal hcnt : natural := 0;
   constant BASE : natural := 16#380000#;
   constant SBASE : natural := 16#3E0000#;
   type hmem_t is array (0 to 524287) of std_logic_vector(15 downto 0);   -- 1 MB
   signal hmem : hmem_t := (others => x"DEAD");

   type bram_t is array (0 to 262143) of natural range 0 to 255;
   signal bram : bram_t := (others => 0);

   type plist_t is array (natural range <>) of natural;
   constant PRESENT : plist_t := (0, 1, 2, 3, 16, 17, 18, 20, 31);
   signal fills : natural := 0;

   function pat(p, o : natural; k : natural := 0) return natural is
   begin
      return (o + p * 37 + (o / 256) * 3 + k) mod 256;
   end function;
   function is_present(p : natural) return boolean is
   begin
      for i in PRESENT'range loop
         if PRESENT(i) = p then return true; end if;
      end loop;
      return false;
   end function;
begin
   qclk <= not qclk after 10 ns when not done;       -- 50 MHz
   mclk <= not mclk after 7.8125 ns when not done;   -- 64 MHz
   hclk <= not hclk after 5 ns when not done;        -- 100 MHz

   i_cart : entity work.cpc_cart generic map (G_BASE_ADDRESS => std_logic_vector(to_unsigned(BASE, 22)),
                                              G_SYS_BASE_ADDRESS => std_logic_vector(to_unsigned(SBASE, 22)))
   port map (
      qnice_clk_i => qclk, qnice_rst_i => qrst, qnice_sel_i => sel, qnice_sys_sel_i => ssel,
      qnice_addr_i => q.addr, qnice_data_i => q.data, qnice_ce_i => q.ce, qnice_we_i => q.we,
      qnice_data_o => qdo, qnice_wait_o => qwait,
      bram_we_o => b_we, bram_addr_o => b_addr, bram_data_o => b_data,
      begin_o => c_begin, unload_o => c_unload, loading_o => c_loading, plus_o => c_plus,
      main_clk_i => mclk, main_sys_mode_i => sys_mode, main_pages_o => pages, main_cold_o => cold,
      main_fill_tgl_i => f_tgl,
      main_fill_page_i => f_page, main_fill_slot_i => f_slot, main_fill_done_o => f_done,
      hr_clk_i => hclk, hr_rst_i => hrst, hr_write_o => hw, hr_read_o => hr, hr_address_o => haddr,
      hr_writedata_o => hwd, hr_byteenable_o => hbe, hr_burstcount_o => hbc,
      hr_readdata_i => hrd, hr_readdatavalid_i => hvalid, hr_waitrequest_i => hwait);

   i_plus : entity work.cpc_plus port map (
      clk_i => mclk, reset_i => reset, plus_i => plus, cpu_addr_i => addr, cpu_dout_i => dout,
      iorq_i => iorq, wr_i => zwr, mem_rd_i => mrd, mem_wr_i => mwr, unlocked_o => unl,
      cart_rd_o => crd, cart_page_o => slot, wait_o => cwait, pages_i => pages, cold_i => cold,
      fill_tgl_o => f_tgl, fill_page_o => f_page, fill_slot_o => f_slot, fill_done_i => f_done,
      asic_sel_o => asel, asic_q_o => aq,
      m1_i => '0', crtc_hs_i => '0', crtc_vs_i => '0', crtc_row_i => "0000000", crtc_ra_i => "00000",
      crtc_in_adj_i => '0', ga_int_i => '0', splt_o => open, ssa_o => open, vscroll_o => open,
      int_o => open, ga_int_off_o => open, ivec_o => open, psg_we_o => open, psg_reg_o => open,
      psg_data_o => open, dma_req_o => open, dma_addr_o => open, dma_ack_i => '0', dma_data_i => x"0000",
      disp_i => '0',
      ce_pix_i => '0', pen_i => "100000", red_o => r, green_o => g, blue_o => b);

   -- plus llega al core por una CDC en cpc_roms: aqui basta con registrarlo en mclk
   p_plus : process (mclk) begin if rising_edge(mclk) then plus <= c_plus; end if; end process;

   -- BRAM de los bancos (puerto B, dominio QNICE)
   p_bram : process (qclk)
   begin
      if rising_edge(qclk) then
         if b_we = '1' then
            bram(to_integer(unsigned(b_addr))) <= to_integer(unsigned(b_data));
         end if;
      end if;
   end process;

   p_fills : process (mclk) begin if rising_edge(mclk) then if f_done = '1' then fills <= fills + 1; end if; end if; end process;
   p_pulses : process (qclk) begin
      if falling_edge(qclk) then
         if c_begin = '1' then begins <= begins + 1; end if;
         if c_unload = '1' then unloads <= unloads + 1; end if;
      end if;
   end process;

   -- HyperRAM de juguete: waitrequest a ratos, rafagas de lectura con 6 ciclos de latencia y
   -- algun hueco entre palabras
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
      procedure w32(d : natural) is
      begin
         wb(d mod 256); wb((d / 256) mod 256); wb((d / 65536) mod 256); wb(0);
      end;
      variable v : natural;
      -- Z80
      procedure clks(k : natural) is begin for i in 1 to k loop wait until rising_edge(mclk); end loop; end;
      procedure outp(a : natural; d : natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); dout <= std_logic_vector(to_unsigned(d, 8));
         clks(2); iorq <= '1'; zwr <= '1'; clks(8); iorq <= '0'; zwr <= '0'; clks(4);
      end;
      -- Lee la direccion a y comprueba el byte de la pagina p (si p esta en el cartucho)
      procedure peek(a : natural; p : natural; tag : string) is
         variable o, s, t : natural;
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); mrd <= '1';
         clks(1);
         t := 0;
         while cwait = '1' loop
            clks(1); t := t + 1;
            assert t < 200000 report "WAIT eterno: " & tag severity failure;
         end loop;
         clks(1);
         assert crd = '1' report "no es lectura del cartucho: " & tag severity failure;
         o := a mod 16384; s := to_integer(unsigned(slot));
         if is_present(p) then
            assert bram(s * 16384 + o) = pat(p, o, salt)
               report "dato mal: " & tag & " pagina " & integer'image(p) & " ofs " & integer'image(o) &
                      " hueco " & integer'image(s) & " lee " & integer'image(bram(s * 16384 + o)) &
                      " espera " & integer'image(pat(p, o, salt))
               severity failure;
         end if;
         mrd <= '0'; clks(2);
      end;
      type seq_t is array (0 to 16) of natural;
      constant SEQ : seq_t := (16#FF#, 0, 16#FF#, 16#77#, 16#B3#, 16#51#, 16#A8#, 16#D4#, 16#62#,
                               16#39#, 16#9C#, 16#46#, 16#2B#, 16#15#, 16#8A#, 16#CD#, 16#EE#);
      -- Paginas de la ROM alta a visitar: primero las de arriba (fallos), luego 1..13 para que
      -- la cache de la vuelta y expulse la 16, y otra vez arriba
      constant VISIT : plist_t := (16, 17, 18, 20, 31, 19, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
                                   16, 17, 31, 20, 18, 1, 2, 3, 16);
      constant FLEN : natural := 12 + 8 + 4 + PRESENT'length * (8 + 16384);
      variable p, fills0 : natural;
   begin
      wait for 200 ns; qrst <= '0'; hrst <= '0';
      sel <= '1';
      -- Cabecera RIFF/AMS!, un trozo "fmt " de 3 bytes (con relleno) y las paginas
      wr(qaddr(16#FFFF#, 0), 1);
      wb(16#52#); wb(16#49#); wb(16#46#); wb(16#46#); w32(FLEN - 8);
      wb(16#41#); wb(16#4D#); wb(16#53#); wb(16#21#);
      wb(16#66#); wb(16#6D#); wb(16#74#); wb(16#20#); w32(3); wb(1); wb(2); wb(3); wb(0);
      for i in PRESENT'range loop
         p := PRESENT(i);
         wb(16#63#); wb(16#62#); wb(48 + p / 10); wb(48 + p mod 10); w32(16384);
         for o in 0 to 16383 loop wb(pat(p, o)); end loop;
      end loop;
      report "fichero de " & integer'image(n) & " bytes enviado";
      wr(qaddr(16#FFFF#, 1), n mod 65536); wr(qaddr(16#FFFF#, 2), n / 65536); wr(qaddr(16#FFFF#, 0), 3);
      rdq(qaddr(16#FFFF#, 16#10#), v);
      assert v = 2 report "el cartucho no da READY: " & integer'image(v) severity failure;
      sel <= '0';
      report "OK: carga del .CPR";
      -- paginas 0..15 directas a su hueco
      for i in 0 to 3 loop
         assert bram(i * 16384 + 5000) = pat(i, 5000) report "pagina baja mal en la BRAM" severity failure;
      end loop;

      wait for 200 us;   -- plus_o tarda C_HOLD ciclos de QNICE en encenderse
      assert plus = '1' report "no hay modo Plus" severity failure;
      assert cold = '0' report "el de juego no es cache fria" severity failure;
      assert pages = x"80170" & x"00F" report "mapa de paginas mal" severity failure;
      clks(4); reset <= '0'; clks(4);

      -- Desbloqueo del ASIC y ROM baja = pagina 2 en &0000 (RMR2 = 101 00 010)
      for i in SEQ'range loop outp(16#BC00#, SEQ(i)); end loop;
      assert unl = '1' report "ASIC sin desbloquear" severity failure;
      outp(16#7F00#, 16#A2#);
      peek(16#0000#, 2, "ROM baja"); peek(16#3FFF#, 2, "ROM baja");

      for i in VISIT'range loop
         p := VISIT(i);
         fills0 := fills;
         outp(16#DF00#, 128 + p);
         peek(16#C000#, p, "visita " & integer'image(i));
         peek(16#D234#, p, "visita " & integer'image(i));
         peek(16#FFFF#, p, "visita " & integer'image(i));
         if p = 19 then   -- no esta: es la 3
            peek(16#C100#, 3, "espejo 19->3");
         end if;
         peek(16#1234#, 2, "ROM baja tras visita " & integer'image(i));
         report "visita " & integer'image(i) & ": pagina " & integer'image(p) & ", rellenos " & integer'image(fills - fills0);
      end loop;
      report "rellenos totales: " & integer'image(fills);
      assert fills >= 10 report "la cache no ha expulsado nada" severity failure;

      -- Descarga: vuelta al modo normal
      sel <= '1'; wr(qaddr(16#FFFF#, 0), 0); sel <= '0';
      wait for 1 us;
      assert plus = '0' report "sigue en modo Plus tras descargar" severity failure;
      report "OK: descarga";

      -- M9203: cartucho de sistema, carga automatica (sin CSR, solo bytes desde la posicion 0),
      -- paginas 0, 1, 3 con otros datos (salt), modelo Plus elegido
      wait for 100 us;
      v := unloads;
      p := bram(0 * 16384 + 5000);
      ssel <= '1'; n := 0;
      wb(16#52#); wb(16#49#); wb(16#46#); wb(16#46#); w32(4 + 3 * (8 + 16384));
      wb(16#41#); wb(16#4D#); wb(16#53#); wb(16#21#);
      for p2 in 0 to 3 loop
         if p2 /= 2 then
            wb(16#63#); wb(16#62#); wb(48); wb(48 + p2); w32(16384);
            for o in 0 to 16383 loop wb(pat(p2, o, 99)); end loop;
         end if;
      end loop;
      ssel <= '0';
      report "cartucho de sistema enviado: " & integer'image(n) & " bytes";
      wait for 200 us;
      assert plus = '0' report "Plus con el de sistema sin el modelo Plus" severity failure;
      fills0 := begins;
      sys_mode <= '1';
      wait for 200 us;
      assert plus = '1' report "el modelo Plus no enciende el de sistema" severity failure;
      assert cold = '1' report "el de sistema deberia ser cache fria" severity failure;
      assert pages = x"0000000B" report "mapa de paginas del de sistema mal" severity failure;
      assert begins = fills0 + 1 report "falta begin_o al entrar el de sistema" severity failure;
      assert bram(0 * 16384 + 5000) = p report "la carga del de sistema ha tocado la BRAM" severity failure;
      salt <= 99;
      fills0 := fills;
      for i in SEQ'range loop outp(16#BC00#, SEQ(i)); end loop;
      outp(16#7F00#, 16#A0#);                       -- ROM baja = pagina 0
      peek(16#0000#, 0, "sistema pagina 0"); peek(16#2345#, 0, "sistema pagina 0");
      outp(16#DF00#, 128 + 3);
      peek(16#C123#, 3, "sistema pagina 3");
      outp(16#DF00#, 128 + 1);
      peek(16#FFFF#, 1, "sistema pagina 1");
      assert fills - fills0 >= 3 report "el de sistema no rellena desde la HyperRAM" severity failure;
      report "OK: cartucho de sistema, rellenos " & integer'image(fills - fills0);

      -- Fuera del modelo Plus: se apaga y avisa con unload_o
      sys_mode <= '0';
      wait for 200 us;
      assert plus = '0' report "sigue en Plus fuera del modelo Plus" severity failure;
      assert unloads > v + 1 report "falta unload_o al salir del de sistema" severity failure;
      report "TB_CART PASADO";
      done <= true;
      wait;
   end process;

   p_timeout : process begin wait for 400 ms; assert done report "TIMEOUT" severity failure; wait; end process;
end architecture;
