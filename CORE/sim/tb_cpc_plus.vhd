-- CPC4MEGA65 (v1.5, M9): banco de pruebas de cpc_plus.vhd (ASIC del 6128+, fase 1).
-- Lo lanza run_sim.sh (TBS="tb_cpc_plus"). Modela el bus del Z80 con OUT y LD a memoria.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_cpc_plus is end entity;
architecture sim of tb_cpc_plus is
   signal clk : std_logic := '0';
   signal done : boolean := false;
   signal reset, plus : std_logic := '1';
   signal addr : std_logic_vector(15 downto 0) := (others => '0');
   signal dout : std_logic_vector(7 downto 0) := (others => '0');
   signal iorq, wr, mrd, mwr : std_logic := '0';
   signal unl, crd, asel : std_logic;
   signal page : std_logic_vector(3 downto 0);
   signal aq : std_logic_vector(7 downto 0);
   signal ce : std_logic := '0';
   signal pen : std_logic_vector(5 downto 0) := "100000";
   signal r, g, b : std_logic_vector(7 downto 0);
   function h(v : std_logic_vector) return string is begin return integer'image(to_integer(unsigned(v))); end;
begin
   clk <= not clk after 7.8 ns when not done;
   dut : entity work.cpc_plus port map (
      clk_i => clk, reset_i => reset, plus_i => plus, cpu_addr_i => addr, cpu_dout_i => dout,
      iorq_i => iorq, wr_i => wr, mem_rd_i => mrd, mem_wr_i => mwr, unlocked_o => unl,
      cart_rd_o => crd, cart_page_o => page, wait_o => open, pages_i => x"0000FFFF", cold_i => '0',
      fill_tgl_o => open, fill_page_o => open, fill_slot_o => open, fill_done_i => '0',
      asic_sel_o => asel,
      m1_i => '0', crtc_hs_i => '0', crtc_vs_i => '0', crtc_row_i => "0000000", crtc_ra_i => "00000",
      crtc_in_adj_i => '0', ga_int_i => '0', splt_o => open, ssa_o => open, vscroll_o => open,
      int_o => open, ga_int_off_o => open, ivec_o => open, psg_we_o => open, psg_reg_o => open,
      psg_data_o => open, dma_req_o => open, dma_addr_o => open, dma_ack_i => '0', dma_data_i => x"0000",
      disp_i => '1', asic_q_o => aq,
      ce_pix_i => ce, pen_i => pen, red_o => r, green_o => g, blue_o => b);
   p : process
      procedure clks(n : natural) is begin for i in 1 to n loop wait until rising_edge(clk); end loop; end;
      procedure outp(a : natural; d : natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); dout <= std_logic_vector(to_unsigned(d, 8));
         clks(2); iorq <= '1'; wr <= '1'; clks(8); iorq <= '0'; wr <= '0'; clks(4);
      end;
      procedure poke(a : natural; d : natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); dout <= std_logic_vector(to_unsigned(d, 8));
         clks(2); mwr <= '1'; clks(8); mwr <= '0'; clks(4);
      end;
      procedure peek(a : natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); mrd <= '1'; clks(3);
      end;
      procedure endpeek is begin mrd <= '0'; clks(2); end;
      type seq_t is array (0 to 16) of natural;
      constant SEQ : seq_t := (16#FF#, 0, 16#FF#, 16#77#, 16#B3#, 16#51#, 16#A8#, 16#D4#, 16#62#,
                               16#39#, 16#9C#, 16#46#, 16#2B#, 16#15#, 16#8A#, 16#CD#, 16#EE#);
   begin
      clks(4); reset <= '0'; clks(4);
      -- Tras el reset: ROM baja = pagina 0 en &0000, ROM alta = pagina 1 (BASIC)
      peek(16#0123#); assert crd = '1' and page = "0000" report "ROM baja tras reset" severity failure; endpeek;
      peek(16#C123#); assert crd = '1' and page = "0001" report "ROM alta tras reset" severity failure; endpeek;
      peek(16#4123#); assert crd = '0' report "&4000 deberia ser RAM" severity failure; endpeek;
      -- Seleccion de ROM: 7 -> 3 (AMSDOS), &83 -> 3, &85 -> 5, 2 -> 1
      outp(16#DF00#, 7);     peek(16#C000#); assert page = "0011" report "ROM 7 -> pagina 3" severity failure; endpeek;
      outp(16#DF00#, 16#85#); peek(16#C000#); assert page = "0101" report "&85 -> pagina 5" severity failure; endpeek;
      outp(16#DF00#, 2);     peek(16#C000#); assert page = "0001" report "ROM 2 -> pagina 1" severity failure; endpeek;
      -- MRER: apagar la ROM alta (bit 3) y la baja (bit 2)
      outp(16#7F00#, 16#8C#); peek(16#C000#); assert crd = '0' report "ROM alta apagada" severity failure; endpeek;
      peek(16#0000#); assert crd = '0' report "ROM baja apagada" severity failure; endpeek;
      outp(16#7F00#, 16#80#);
      -- Bloqueado: 101xxxxx es MRER (bit 2 = 1 apaga la ROM baja), no RMR2
      outp(16#7F00#, 16#A4#); peek(16#0000#); assert crd = '0' and unl = '0' report "bloqueado: A4 es MRER" severity failure; endpeek;
      outp(16#7F00#, 16#80#);
      -- Desbloquear
      for i in 0 to 16 loop outp(16#BC00#, SEQ(i)); end loop;
      assert unl = '1' report "no se desbloquea el ASIC" severity failure;
      -- RMR2: ROM baja pagina 6 en &8000
      outp(16#7F00#, 16#B6#);
      peek(16#8010#); assert crd = '1' and page = "0110" report "RMR2: pagina 6 en &8000" severity failure; endpeek;
      peek(16#0010#); assert crd = '0' report "RMR2: &0000 ya no es ROM" severity failure; endpeek;
      -- RMR2 posicion 11: pagina del ASIC en &4000, ROM baja (pagina 2) en &0000
      outp(16#7F00#, 16#BA#);
      peek(16#0010#); assert crd = '1' and page = "0010" report "RMR2 11: ROM baja en &0000" severity failure; endpeek;
      -- Paleta: pluma 3 = {G=A, R=5, B=C}
      poke(16#6406#, 16#5C#); poke(16#6407#, 16#FA#);
      peek(16#6406#); assert asel = '1' and aq = x"5C" report "leer paleta par: " & h(aq) severity failure; endpeek;
      peek(16#6407#); assert aq = x"0A" report "leer paleta impar: " & h(aq) severity failure; endpeek;
      peek(16#5000#); assert asel = '1' and aq = x"FF" report "resto de la pagina: FF" severity failure; endpeek;
      -- Video: pluma 3
      pen <= "000011"; ce <= '1'; clks(1); ce <= '0'; clks(1);
      assert r = x"55" and g = x"AA" and b = x"CC" report "video pluma 3: " & h(r) & " " & h(g) & " " & h(b) severity failure;
      -- Color del Gate Array: pluma 3 <- color hardware 20 (negro), borde <- 11 (blanco 12 bits FFF)
      outp(16#7F00#, 3); outp(16#7F00#, 16#40# + 20);
      outp(16#7F00#, 16#10#); outp(16#7F00#, 16#40# + 11);
      pen <= "000011"; ce <= '1'; clks(1); ce <= '0'; clks(1);
      assert r = x"00" and g = x"00" and b = x"00" report "GA: pluma 3 negra" severity failure;
      pen <= "010000"; ce <= '1'; clks(1); ce <= '0'; clks(1);
      assert r = x"FF" and g = x"FF" and b = x"FF" report "GA: borde blanco" severity failure;
      pen <= "100000"; ce <= '1'; clks(1); ce <= '0'; clks(1);
      assert r = x"00" report "blank" severity failure;
      -- Cerrar la pagina del ASIC
      outp(16#7F00#, 16#A0#);
      peek(16#6406#); assert asel = '0' report "pagina del ASIC cerrada" severity failure; endpeek;
      -- Sin cartucho no hace nada
      plus <= '0'; clks(2);
      peek(16#C000#); assert crd = '0' report "sin cartucho no hay cart_rd" severity failure; endpeek;
      report "TB_PLUS PASADO"; done <= true; wait;
   end process;
end architecture;
