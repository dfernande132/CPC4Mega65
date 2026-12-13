-- CPC4MEGA65 v1.4: banco de pruebas de snapshots. Lo lanza run_sim.sh (TBS="tb_cpc_sna").
-- El bus QNICE se modela como lo usa el Shell de M2M (tb_qbus_pkg.vhd).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
use work.qbus_pkg.all;
entity tb_cpc_sna is end entity;
architecture sim of tb_cpc_sna is
   signal qclk, mclk : std_logic := '0';
   signal qrst : std_logic := '1';
   signal sel  : std_logic := '0';
   signal q    : qbus_t := QBUS_IDLE;
   signal qdo  : std_logic_vector(15 downto 0);
   signal qwait : std_logic;
   signal hold, we, load : std_logic;
   signal ra : std_logic_vector(16 downto 0);
   signal rd_data : std_logic_vector(7 downto 0);
   signal cpu_dir : std_logic_vector(211 downto 0);
   signal crtc_regs : std_logic_vector(143 downto 0);
   signal pal : std_logic_vector(135 downto 0);
   signal psg : std_logic_vector(127 downto 0);
   signal ramcfg, romsel, gacfg : std_logic_vector(7 downto 0);
   signal smodel : std_logic_vector(1 downto 0);   -- v1.5
   signal smodel_ok : std_logic;
   signal done : boolean := false;
   type ram_t is array (0 to 131071) of natural range 0 to 255;
   signal ram : ram_t := (others => 0);
   signal loads : natural := 0;
   signal hold_seen_with_load : boolean := false;
   type file_t is array (natural range <>) of natural range 0 to 255;
   function pat(i : natural) return natural is begin return (i * 31 + i / 512 + 7) mod 256; end;
begin
   qclk <= not qclk after 10 ns when not done;
   mclk <= not mclk after 7.8 ns when not done;

   dut : entity work.cpc_sna port map (
      qnice_clk_i => qclk, qnice_rst_i => qrst, qnice_sel_i => sel,
      qnice_addr_i => q.addr, qnice_data_i => q.data, qnice_ce_i => q.ce, qnice_we_i => q.we,
      qnice_data_o => qdo, qnice_wait_o => qwait,
      clk_main_i => mclk, hold_o => hold, ram_addr_o => ra, ram_data_o => rd_data, ram_we_o => we,
      sna_load_o => load, sna_cpu_dir_o => cpu_dir, sna_crtc_addr_o => open, sna_crtc_regs_o => crtc_regs,
      sna_ga_inksel_o => open, sna_ga_palette_o => pal, sna_ga_config_o => gacfg, sna_ram_config_o => ramcfg,
      sna_rom_select_o => romsel, sna_ppi_a_o => open, sna_ppi_b_o => open, sna_ppi_c_o => open,
      sna_ppi_control_o => open, sna_psg_addr_o => open, sna_psg_regs_o => psg,
      sna_model_o => smodel, sna_model_ok_o => smodel_ok);

   p_ram : process (mclk)
   begin
      if rising_edge(mclk) then
         if we = '1' then
            assert hold = '1' report "escritura en RAM sin el CPC en reset" severity failure;
            ram(to_integer(unsigned(ra))) <= to_integer(unsigned(rd_data));
         end if;
         if load = '1' then
            loads <= loads + 1;
            if hold = '1' then hold_seen_with_load <= true; end if;
         end if;
      end if;
   end process;

   p : process
      variable f : file_t(0 to 140000);
      variable n : natural;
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
         wait until falling_edge(qclk);
         v := to_integer(unsigned(qdo));
         wait until rising_edge(qclk);
         q <= QBUS_IDLE;
      end procedure;
      procedure send(len : natural; expect : natural) is
         variable v : natural;
      begin
         sel <= '1';
         wr(qaddr(16#FFFF#, 0), 1);
         for i in 0 to len - 1 loop
            wr(baddr(i), f(i));
            if i mod 16384 = 0 then report "enviado byte " & integer'image(i); end if;
         end loop;
         wr(qaddr(16#FFFF#, 1), len mod 65536);
         wr(qaddr(16#FFFF#, 2), len / 65536);
         wr(qaddr(16#FFFF#, 0), 3);
         for k in 0 to 200 loop
            rdq(qaddr(16#FFFF#, 16#10#), v);
            exit when v /= 1;
         end loop;
         assert v = expect report "PARSEST=" & integer'image(v) & " esperado " & integer'image(expect) severity failure;
         sel <= '0';
      end procedure;
      procedure header(ver : natural; memk : natural) is
         constant sig : string := "MV - SNA";
      begin
         for i in 0 to 255 loop f(i) := 0; end loop;
         for i in 0 to 7 loop f(i) := character'pos(sig(i + 1)); end loop;
         f(16#10#) := ver;
         f(16#11#) := 16#44#; f(16#12#) := 16#A1#;      -- F, A
         f(16#23#) := 16#34#; f(16#24#) := 16#12#;      -- PC = 1234
         f(16#21#) := 16#F0#; f(16#22#) := 16#BF#;      -- SP = BFF0
         f(16#25#) := 1;                                 -- IM 1
         for i in 0 to 16 loop f(16#2F# + i) := 16#40# + i; end loop;
         f(16#40#) := 16#8D#; f(16#41#) := 16#C4#;
         for i in 0 to 17 loop f(16#43# + i) := i * 3; end loop;
         f(16#55#) := 7;
         for i in 0 to 15 loop f(16#5B# + i) := 200 - i; end loop;
         f(16#6B#) := memk mod 256; f(16#6C#) := memk / 256;
      end procedure;
      procedure check_regs is
      begin
         assert cpu_dir(79 downto 64) = x"1234" report "PC mal" severity failure;
         assert cpu_dir(63 downto 48) = x"BFF0" report "SP mal" severity failure;
         assert cpu_dir(7 downto 0) = x"A1" and cpu_dir(15 downto 8) = x"44" report "AF mal" severity failure;
         assert cpu_dir(209 downto 208) = "01" report "IM mal" severity failure;
         assert pal(16 * 8 + 7 downto 16 * 8) = x"50" report "borde mal" severity failure;
         assert crtc_regs(17 * 8 + 7 downto 17 * 8) = std_logic_vector(to_unsigned(51, 8)) report "R17 mal" severity failure;
         assert psg(7 downto 0) = std_logic_vector(to_unsigned(200, 8)) report "PSG mal" severity failure;
         assert ramcfg = x"C4" and gacfg = x"8D" and romsel = x"07" report "config mal" severity failure;
      end procedure;
      variable l0 : natural;
      variable run_n, run_v : natural;
      variable exp : natural;
   begin
      wait for 100 ns; qrst <= '0';

      -- 1) v1, 64K sin comprimir
      header(1, 64);
      for i in 0 to 65535 loop f(256 + i) := pat(i); end loop;
      send(256 + 65536, 2);
      wait for 2 us;
      assert loads = 1 report "sna_load no se dio una vez: " & integer'image(loads) severity failure;
      assert not hold_seen_with_load report "sna_load con el CPC aun en reset" severity failure;
      assert hold = '0' report "hold sigue activo" severity failure;
      for i in 0 to 65535 loop
         assert ram(i) = pat(i) report "v1: RAM mal en " & integer'image(i) & " = " & integer'image(ram(i)) & " esperado " & integer'image(pat(i)) severity failure;
      end loop;
      check_regs;
      assert smodel_ok = '0' report "una v1 no dice modelo" severity failure;
      report "OK: SNA v1 64K";

      -- 2) v3 sin volcado plano: MEM0 comprimido (RLE) + MEM1 plano de 64K
      header(3, 0);
      f(16#6D#) := 0;   -- v1.5: hecha en un 464
      n := 256;
      -- MEM0
      f(n) := character'pos('M'); f(n+1) := character'pos('E'); f(n+2) := character'pos('M'); f(n+3) := character'pos('0');
      l0 := n + 4; n := n + 8;
      exp := 0;
      -- Patron: bloques de 16 literales, un E5 literal (E5 00), y una racha de 40 de un valor
      while exp < 65536 loop
         for k in 0 to 15 loop
            if exp < 65536 then f(n) := (exp * 5 + 1) mod 229; n := n + 1; exp := exp + 1; end if;  -- nunca E5 (229)
         end loop;
         if exp < 65536 then f(n) := 16#E5#; f(n+1) := 0; n := n + 2; exp := exp + 1; end if;
         run_n := 40; if exp + run_n > 65536 then run_n := 65536 - exp; end if;
         if run_n > 0 then f(n) := 16#E5#; f(n+1) := run_n; f(n+2) := (exp / 57) mod 256; n := n + 3; exp := exp + run_n; end if;
      end loop;
      f(l0) := (n - l0 - 4) mod 256; f(l0+1) := ((n - l0 - 4) / 256) mod 256; f(l0+2) := (n - l0 - 4) / 65536; f(l0+3) := 0;
      -- un bloque desconocido de 5 bytes que hay que saltarse
      f(n) := character'pos('X'); f(n+1) := character'pos('Y'); f(n+2) := character'pos('Z'); f(n+3) := character'pos('Z');
      f(n+4) := 5; f(n+5) := 0; f(n+6) := 0; f(n+7) := 0; f(n+8) := 1; f(n+9) := 2; f(n+10) := 3; f(n+11) := 4; f(n+12) := 5;
      n := n + 13;
      -- MEM1 plano
      f(n) := character'pos('M'); f(n+1) := character'pos('E'); f(n+2) := character'pos('M'); f(n+3) := character'pos('1');
      f(n+4) := 0; f(n+5) := 0; f(n+6) := 1; f(n+7) := 0; n := n + 8;
      for i in 0 to 65535 loop f(n + i) := (i * 3 + 11) mod 256; end loop;
      n := n + 65536;
      report "v3: fichero de " & integer'image(n) & " bytes";
      send(n, 2);
      wait for 2 us;
      assert loads = 2 report "sna_load v3 no llego" severity failure;
      -- comprobar MEM0
      exp := 0;
      while exp < 65536 loop
         for k in 0 to 15 loop
            if exp < 65536 then assert ram(exp) = (exp * 5 + 1) mod 229 report "v3 MEM0 literal mal en " & integer'image(exp) severity failure; exp := exp + 1; end if;
         end loop;
         if exp < 65536 then assert ram(exp) = 16#E5# report "v3 E5 literal mal en " & integer'image(exp) severity failure; exp := exp + 1; end if;
         run_n := 40; if exp + run_n > 65536 then run_n := 65536 - exp; end if;
         for k in 0 to run_n - 1 loop
            assert ram(exp + k) = ((exp) / 57) mod 256 report "v3 racha mal en " & integer'image(exp + k) severity failure;
         end loop;
         exp := exp + run_n;
      end loop;
      for i in 0 to 65535 loop
         assert ram(65536 + i) = (i * 3 + 11) mod 256 report "v3 MEM1 mal en " & integer'image(i) severity failure;
      end loop;
      check_regs;
      assert smodel_ok = '1' and smodel = "10" report "modelo de la v3 (464) mal" severity failure;
      report "OK: SNA v3 con RLE (modelo 464)";

      -- 3) fichero que no es un snapshot
      header(1, 64); f(3) := character'pos('X');
      send(256 + 16, 3);
      wait for 2 us;
      assert loads = 2 report "se aplico un fichero invalido" severity failure;
      assert hold = '0' report "hold sigue activo tras el rechazo" severity failure;
      report "OK: rechazo";
      done <= true; report "TB_SNA PASADO"; wait;
   end process;
   p_timeout : process begin wait for 60 ms; assert done report "TIMEOUT" severity failure; wait; end process;
end architecture;
