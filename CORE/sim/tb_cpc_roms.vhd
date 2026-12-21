-- CPC4MEGA65 v1.4: banco de pruebas de ROMs. Lo lanza run_sim.sh (TBS="tb_cpc_roms").
-- El bus QNICE se modela como lo usa el Shell de M2M (tb_qbus_pkg.vhd).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
use work.qbus_pkg.all;
entity tb_cpc_roms is end entity;
architecture sim of tb_cpc_roms is
   signal qclk, mclk : std_logic := '0';
   signal qrst : std_logic := '1';
   signal sel  : std_logic := '0';
   signal slot : std_logic_vector(4 downto 0) := (others => '0');
   signal q    : qbus_t := QBUS_IDLE;
   signal qdo  : std_logic_vector(15 downto 0);
   signal cpu_addr : std_logic_vector(13 downto 0) := (others => '0');
   signal bank : std_logic_vector(3 downto 0) := (others => '0');
   signal model : std_logic_vector(1 downto 0) := "00";   -- v1.5: 00 6128, 01 664, 10 464, 11 464+DDI-1
   signal lq, uq : std_logic_vector(7 downto 0);
   signal rmap : std_logic_vector(15 downto 0);
   signal loading : std_logic;
   signal plus : std_logic;
   -- v1.5 (M9): cpc_cart.vhd delante, con una HyperRAM que acepta todo y no devuelve nada
   signal csel : std_logic := '0';
   signal cdo : std_logic_vector(15 downto 0);
   signal cwait, c_we, c_begin, c_unload, c_loading, c_plus, hw, hr : std_logic;
   signal c_addr : std_logic_vector(17 downto 0);
   signal c_data : std_logic_vector(7 downto 0);
   signal qdo_r : std_logic_vector(15 downto 0);
   signal done : boolean := false;
   function pat(i : natural; seed : natural) return std_logic_vector is
   begin return std_logic_vector(to_unsigned((i * 7 + seed + i / 256) mod 256, 8)); end;
begin
   qclk <= not qclk after 10 ns when not done;   -- 50 MHz
   mclk <= not mclk after 7.8 ns when not done;  -- ~64 MHz

   dut : entity work.cpc_roms port map (
      qnice_clk_i => qclk, qnice_rst_i => qrst, qnice_sel_i => sel, qnice_slot_i => slot,
      qnice_addr_i => q.addr, qnice_data_i => q.data, qnice_ce_i => q.ce, qnice_we_i => q.we,
      qnice_data_o => qdo, clk_main_i => mclk, cpu_addr_i => cpu_addr, rom_bank_i => bank, model_i => model,
      cache_rd_i => '0',
      lower_q_o => lq, upper_q_o => uq, rom_map_o => rmap, loading_o => loading,
      plus_o => plus,
      cart_we_i => c_we, cart_addr_i => c_addr, cart_data_i => c_data, cart_begin_i => c_begin,
      cart_unload_i => c_unload, cart_loading_i => c_loading, cart_plus_i => c_plus,
      cache_busy_i => c_plus);

   i_cart : entity work.cpc_cart generic map (G_BASE_ADDRESS => std_logic_vector(to_unsigned(16#380000#, 22)),
                                              G_SYS_BASE_ADDRESS => std_logic_vector(to_unsigned(16#3E0000#, 22)))
   port map (
      qnice_clk_i => qclk, qnice_rst_i => qrst, qnice_sel_i => csel, qnice_sys_sel_i => '0',
      qnice_addr_i => q.addr, qnice_data_i => q.data, qnice_ce_i => q.ce, qnice_we_i => q.we,
      qnice_data_o => cdo, qnice_wait_o => cwait,
      bram_we_o => c_we, bram_addr_o => c_addr, bram_data_o => c_data,
      begin_o => c_begin, unload_o => c_unload, loading_o => c_loading, plus_o => c_plus,
      main_clk_i => mclk, main_sys_mode_i => '0', main_pages_o => open, main_cold_o => open, main_fill_tgl_i => '0',
      main_fill_page_i => "00000", main_fill_slot_i => "0000", main_fill_done_o => open,
      hr_clk_i => qclk, hr_rst_i => qrst, hr_write_o => hw, hr_read_o => hr, hr_address_o => open,
      hr_writedata_o => open, hr_byteenable_o => open, hr_burstcount_o => open,
      hr_readdata_i => x"0000", hr_readdatavalid_i => '0', hr_waitrequest_i => '0');

   -- el dato que ve el Shell: el del dispositivo elegido
   qdo_r <= cdo when csel = '1' else qdo;

   p : process
      procedure wr(a : std_logic_vector(27 downto 0); d : natural) is
      begin
         wait until rising_edge(qclk);
         q <= (a, std_logic_vector(to_unsigned(d, 16)), '1', '1');
         wait until rising_edge(qclk);   -- dos ciclos: el Shell puede repetir escrituras
         wait until rising_edge(qclk);
         q <= QBUS_IDLE;
      end procedure;
      procedure rd(a : std_logic_vector(27 downto 0); v : out natural) is
      begin
         wait until rising_edge(qclk);
         q <= (a, (others => '0'), '1', '0');
         wait until falling_edge(qclk);
         wait until falling_edge(qclk);
         v := to_integer(unsigned(qdo_r));
         wait until rising_edge(qclk);
         q <= QBUS_IDLE;
      end procedure;
      type bytes_t is array (natural range <>) of natural;
      -- Carga como la hace el Shell de M2M (manual: con CSR)
      procedure load(s : natural; nbytes : natural; hdr : boolean; seed : natural; expect_ok : boolean) is
         variable sum : natural := 0; variable b : natural; variable v : natural;
      begin
         sel <= '1'; slot <= std_logic_vector(to_unsigned(s, 5));
         wr(qaddr(16#FFFF#, 0), 1);                       -- LDNG
         for i in 0 to nbytes - 1 loop
            if hdr and i < 128 then
               if i <= 66 then b := (i * 13 + 5) mod 256; sum := sum + b;
               elsif i = 67 then b := sum mod 256;
               elsif i = 68 then b := sum / 256;
               else b := 16#AA#; end if;
            elsif hdr then
               b := to_integer(unsigned(pat(i - 128, seed)));
            else
               b := to_integer(unsigned(pat(i, seed)));
            end if;
            wr(baddr(i), b);
         end loop;
         wr(qaddr(16#FFFF#, 1), nbytes mod 65536);
         wr(qaddr(16#FFFF#, 2), nbytes / 65536);
         wr(qaddr(16#FFFF#, 0), 3);                       -- OK
         rd(qaddr(16#FFFF#, 16#10#), v);
         if expect_ok then
            assert v = 2 report "PARSEST no es READY: " & integer'image(v) severity failure;
         else
            assert v = 3 report "PARSEST no es ERROR: " & integer'image(v) severity failure;
         end if;
         sel <= '0';
      end procedure;
      -- Carga automatica del arranque (la ROM por defecto): sin CSR, STATUS sigue en IDLE
      procedure autoload(s : natural; seed : natural) is
      begin
         sel <= '1'; slot <= std_logic_vector(to_unsigned(s, 5));
         for i in 0 to 16383 loop
            wr(baddr(i), to_integer(unsigned(pat(i, seed))));
         end loop;
         sel <= '0';
      end procedure;
      -- Descargar con Espacio en el menu: el firmware escribe IDLE en STATUS
      procedure unload(s : natural) is
      begin
         sel <= '1'; slot <= std_logic_vector(to_unsigned(s, 5));
         wr(qaddr(16#FFFF#, 0), 0);
         sel <= '0';
         wait for 2 us;
      end procedure;
      -- v1.5 (M9): un .CPR por el dispositivo del cartucho (cpc_cart.vhd). kind 0 bueno, 1 sin
      -- "RIFF", 2 bueno pero declarado de 2 MB (no cabe en la HyperRAM).
      procedure cart_load(kind : natural; expect_ok : boolean) is
         variable pos : natural := 0; variable v : natural;
         procedure b(x : natural) is begin wr(baddr(pos), x); pos := pos + 1; end procedure;
         procedure s4(c0, c1, c2, c3 : character) is
         begin b(character'pos(c0)); b(character'pos(c1)); b(character'pos(c2)); b(character'pos(c3)); end procedure;
         procedure len(n : natural) is
         begin b(n mod 256); b((n / 256) mod 256); b(n / 65536); b(0); end procedure;
         procedure page(c2, c3 : character; n : natural; seed : natural) is
         begin
            s4('c', 'b', c2, c3); len(n);
            for i in 0 to n - 1 loop b(to_integer(unsigned(pat(i, seed)))); end loop;
            if n mod 2 = 1 then b(0); end if;
         end procedure;
      begin
         csel <= '1';
         wr(qaddr(16#FFFF#, 0), 1);                       -- LDNG
         if kind = 1 then s4('R', 'I', 'F', 'X'); else s4('R', 'I', 'F', 'F'); end if;
         len(0); s4('A', 'M', 'S', '!');
         s4('f', 'm', 't', ' '); len(3); b(1); b(2); b(3); b(0);
         if kind = 2 then
            page('1', '6', 10, 70);
         else
            page('0', '0', 16384, 60);
            page('0', '1', 99, 61);
            page('0', '3', 16384, 63);
         end if;
         wr(qaddr(16#FFFF#, 1), pos mod 65536);
         if kind = 2 then
            wr(qaddr(16#FFFF#, 2), 32);
         else
            wr(qaddr(16#FFFF#, 2), pos / 65536);
         end if;
         wr(qaddr(16#FFFF#, 0), 3);                       -- OK
         rd(qaddr(16#FFFF#, 16#10#), v);
         if expect_ok then
            assert v = 2 report "cartucho: PARSEST no es READY: " & integer'image(v) severity failure;
         else
            assert v = 3 report "cartucho: PARSEST no es ERROR: " & integer'image(v) severity failure;
         end if;
         csel <= '0';
         wait for 2 us;
      end procedure;
      procedure check_upper(bk : natural; seed : natural) is
      begin
         bank <= std_logic_vector(to_unsigned(bk, 4));
         for i in 0 to 16383 loop
            wait until rising_edge(mclk);
            cpu_addr <= std_logic_vector(to_unsigned(i, 14));
            wait until rising_edge(mclk);
            wait until rising_edge(mclk);
            assert uq = pat(i, seed) report "ROM alta " & integer'image(bk) & " mal en " & integer'image(i) severity failure;
         end loop;
      end procedure;
      procedure check_lower(seed : natural) is
      begin
         for i in 0 to 16383 loop
            wait until rising_edge(mclk);
            cpu_addr <= std_logic_vector(to_unsigned(i, 14));
            wait until rising_edge(mclk);
            wait until rising_edge(mclk);
            assert lq = pat(i, seed) report "OS mal en " & integer'image(i) severity failure;
         end loop;
      end procedure;
   begin
      wait for 100 ns; qrst <= '0';
      -- 0) ROMs por defecto del arranque: OS, BASIC (banco 0) y AMSDOS (banco 7)
      autoload(16, 50); autoload(0, 51); autoload(7, 52);
      wait for 1 us;
      assert rmap(7) = '1' and rmap(0) = '1' report "rom_map por defecto mal" severity failure;
      check_lower(50); check_upper(0, 51); check_upper(7, 52);
      report "OK: ROMs por defecto";
      -- 1) ROM 3 con cabecera AMSDOS (16.512 bytes)
      load(3, 16512, true, 11, true);
      wait for 1 us;
      assert rmap(3) = '1' and rmap(0) = '1' and rmap(5) = '0' report "rom_map mal" severity failure;
      assert loading = '0' report "loading sigue activo" severity failure;
      check_upper(3, 11);
      report "OK: ROM 3 con cabecera AMSDOS";
      -- 2) OS sin cabecera
      load(16, 16384, false, 77, true);
      check_lower(77);
      report "OK: OS sin cabecera";
      -- 3) ROM 12 sin cabecera
      load(12, 16384, false, 3, true);
      wait for 1 us;
      assert rmap(12) = '1' report "rom_map(12) mal" severity failure;
      check_upper(12, 3);
      check_upper(3, 11);   -- la 3 sigue intacta
      report "OK: ROM 12";
      -- 4) Fichero demasiado grande en la ranura 5
      load(5, 16600, false, 9, false);
      wait for 1 us;
      assert rmap(5) = '0' report "una ROM rechazada aparece en el mapa" severity failure;
      report "OK: rechazo de ROM grande";
      -- 5) Descargar: la ROM 3 desaparece del mapa; el OS vuelve al de serie
      unload(3);
      assert rmap(3) = '0' and rmap(12) = '1' report "rom_map tras descargar la 3 mal" severity failure;
      unload(16);
      check_lower(50);
      report "OK: descargar ROM 3 y OS";
      -- 6) Sustituir BASIC y AMSDOS y descargarlas: vuelven las de serie
      load(0, 16384, false, 61, true);
      load(7, 16384, false, 62, true);
      check_upper(0, 61); check_upper(7, 62); check_upper(12, 3);
      unload(0); unload(7);
      wait for 1 us;
      assert rmap(7) = '1' and rmap(0) = '1' report "rom_map tras descargar 0/7 mal" severity failure;
      check_upper(0, 51); check_upper(7, 52); check_upper(12, 3);
      report "OK: descargar BASIC y AMSDOS restaura las de serie";
      -- 7) Un error de carga en la ranura 7 deja la AMSDOS de serie
      load(7, 16600, false, 63, false);
      wait for 1 us;
      assert rmap(7) = '1' report "rom_map(7) tras error mal" severity failure;
      check_upper(7, 52);
      report "OK: error en la 7 deja la de serie";
      -- 8) v1.5 (M8): modelos. Sin sus ROMs, 464 y 664 usan las del 6128
      model <= "10"; wait for 1 us;
      check_lower(50); check_upper(0, 51);
      assert rmap(7) = '0' report "el 464 no deberia tener AMSDOS" severity failure;
      model <= "11"; wait for 1 us;
      assert rmap(7) = '1' report "el 464+DDI-1 deberia tener AMSDOS" severity failure;
      check_upper(7, 52);
      report "OK: 464 sin sus ROMs usa las del 6128; AMSDOS solo con DDI-1";
      -- 9) ROMs de serie del 464 (17 OS, 18 BASIC) y del 664 (19 OS, 20 BASIC)
      autoload(17, 90); autoload(18, 91); autoload(19, 92);   -- el 664 sin BASIC propio
      wait for 1 us;
      model <= "10"; wait for 1 us;
      check_lower(90); check_upper(0, 91); check_upper(12, 3);
      model <= "11"; wait for 1 us;
      check_lower(90); check_upper(0, 91); check_upper(7, 52);
      model <= "01"; wait for 1 us;
      check_lower(92); check_upper(0, 51); check_upper(7, 52);
      assert rmap(7) = '1' report "el 664 deberia tener AMSDOS" severity failure;
      autoload(20, 93); wait for 1 us;
      check_upper(0, 93);
      model <= "00"; wait for 1 us;
      check_lower(50); check_upper(0, 51); check_upper(7, 52);
      report "OK: ROMs de serie de 464 y 664";
      -- 10) Una ROM cargada a mano manda sobre la de serie de cualquier modelo
      model <= "10"; wait for 1 us;
      load(16, 16384, false, 33, true);
      load(7, 16384, false, 34, true);
      wait for 1 us;
      check_lower(33); check_upper(0, 91);
      assert rmap(7) = '1' report "una ROM 7 cargada a mano en el 464 deberia verse" severity failure;
      check_upper(7, 34);
      unload(16); unload(7); wait for 1 us;
      check_lower(90);
      assert rmap(7) = '0' report "tras descargar la 7 el 464 no deberia tener AMSDOS" severity failure;
      model <= "00"; wait for 1 us;
      check_lower(50);
      assert rmap(7) = '1' report "el 6128 deberia recuperar AMSDOS" severity failure;
      report "OK: ROM a mano sobre modelo";

      -- 11) v1.5 (M9): cartucho .CPR. Bloque "fmt " de longitud impar (con relleno), cb00 entero,
      --     cb01 corto e impar, y cb03 entero. Pagina N -> banco N de la ROM alta.
      cart_load(0, true);
      wait for 200 us;   -- M9203: plus_o se enciende tras C_HOLD ciclos de QNICE
      assert plus = '1' report "con cartucho plus_o deberia ser 1" severity failure;
      check_upper(0, 60); check_upper(3, 63);
      bank <= x"1";
      for i in 0 to 98 loop
         wait until rising_edge(mclk);
         cpu_addr <= std_logic_vector(to_unsigned(i, 14));
         wait until rising_edge(mclk); wait until rising_edge(mclk);
         assert uq = pat(i, 61) report "cb01 mal en " & integer'image(i) severity failure;
      end loop;
      report "OK: cartucho .CPR cargado";
      -- 11b) v1.7 (A3-01): con cartucho, una ROM en el banco 3 (hueco de la cache) se rechaza
      --      sin tocar el hueco
      load(3, 16384, false, 77, false);
      check_upper(3, 63);
      assert plus = '1' report "una ROM rechazada no deberia quitar el cartucho" severity failure;
      report "OK: ROM rechazada con cartucho, la cache no cambia";
      -- 12) Descargar: fuera el modo Plus, y BASIC y AMSDOS vuelven a los de serie
      csel <= '1'; wr(qaddr(16#FFFF#, 0), 0); csel <= '0'; wait for 3 us;
      assert plus = '0' report "tras descargar plus_o deberia ser 0" severity failure;
      check_upper(0, 51); check_upper(7, 52);
      report "OK: descargar el cartucho restaura BASIC y AMSDOS";
      -- 12b) v1.7 (A3-01): sin cartucho, la misma ROM ya se carga
      load(3, 16384, false, 77, true);
      check_upper(3, 77);
      report "OK: sin cartucho la ROM rechazada antes ya se carga";
      -- 13) Ficheros malos: no es RIFF, y uno de mas de 1 MB
      cart_load(1, false);
      assert plus = '0' report "un .CPR malo no deberia activar el Plus" severity failure;
      cart_load(2, false);
      assert plus = '0' report "un .CPR de mas de 1 MB no deberia activar el Plus" severity failure;
      report "OK: cartuchos malos rechazados";
      done <= true; report "TB_ROMS PASADO"; wait;
   end process;
   -- loading tiene que verse activo durante la carga
   mon : process
   begin
      wait until loading = '1';
      report "loading activo visto";
      wait;
   end process;
end architecture;
