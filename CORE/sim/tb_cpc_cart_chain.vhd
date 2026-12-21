-- CPC4MEGA65 (v1.5, M9206): arranque en frio del modelo "CPC 6128 Plus" con la cadena de la
-- HyperRAM como en el MEGA65: cpc_cart -> avm_arbit (cinta quieta) -> avm_arbit_general (con un
-- maestro de video pidiendo rafagas sin parar) -> HyperRAM que, como hyperram_ctrl, solo acepta
-- una orden estando libre. Carga automatica del de sistema (sin CSR) y el Z80 leyendo &0000 desde
-- el reset. Encontro que se perdia el ultimo byte del cartucho de sistema. Lo lanza run_sim.sh.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
use work.qbus_pkg.all;
entity tb_cpc_cart_chain is end entity;
architecture sim of tb_cpc_cart_chain is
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
   signal cw, cr, cvalid, cwait_h, kw, kr, kvalid, kwait, vr, vvalid, vwait : std_logic;
   signal caddr, kaddr : std_logic_vector(31 downto 0);
   signal cwd, crd_d, kwd, krd : std_logic_vector(15 downto 0);
   signal cbe, kbe : std_logic_vector(1 downto 0);
   signal cbc, kbc : std_logic_vector(7 downto 0);
   signal busy : natural := 0;
   signal inflight : std_logic := '0';
   signal d16a, d16b : std_logic_vector(15 downto 0);
   signal d1a, d1b : std_logic;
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
      hr_clk_i => hclk, hr_rst_i => hrst, hr_write_o => cw, hr_read_o => cr, hr_address_o => caddr,
      hr_writedata_o => cwd, hr_byteenable_o => cbe, hr_burstcount_o => cbc,
      hr_readdata_i => crd_d, hr_readdatavalid_i => cvalid, hr_waitrequest_i => cwait_h);

   -- arbitro local de mega65.vhd: s0 = cinta (quieta), s1 = cartucho
   i_loc : entity work.avm_arbit generic map (G_PREFER_SWAP => false, G_ADDRESS_SIZE => 32, G_DATA_SIZE => 16)
   port map (clk_i => hclk, rst_i => hrst,
      s0_avm_write_i => '0', s0_avm_read_i => '0', s0_avm_address_i => (others => '0'),
      s0_avm_writedata_i => (others => '0'), s0_avm_byteenable_i => "00", s0_avm_burstcount_i => x"01",
      s0_avm_readdata_o => open, s0_avm_readdatavalid_o => open, s0_avm_waitrequest_o => open,
      s1_avm_write_i => cw, s1_avm_read_i => cr, s1_avm_address_i => caddr,
      s1_avm_writedata_i => cwd, s1_avm_byteenable_i => cbe, s1_avm_burstcount_i => cbc,
      s1_avm_readdata_o => crd_d, s1_avm_readdatavalid_o => cvalid, s1_avm_waitrequest_o => cwait_h,
      m_avm_write_o => kw, m_avm_read_o => kr, m_avm_address_o => kaddr, m_avm_writedata_o => kwd,
      m_avm_byteenable_o => kbe, m_avm_burstcount_o => kbc, m_avm_readdata_i => krd,
      m_avm_readdatavalid_i => kvalid, m_avm_waitrequest_i => kwait);

   -- arbitro del framework: 2 = video (rafagas de lectura sin parar), 1 = core, 0 = QNICE (quieto)
   i_gen : entity work.avm_arbit_general generic map (G_NUM_SLAVES => 3, G_ADDRESS_SIZE => 32, G_DATA_SIZE => 16)
   port map (clk_i => hclk, rst_i => hrst,
      s_avm_write_i => '0' & kw & '0', s_avm_read_i => vr & kr & '0',
      s_avm_address_i => x"00010000" & kaddr & x"00000000",
      s_avm_writedata_i => x"0000" & kwd & x"0000", s_avm_byteenable_i => "11" & kbe & "11",
      s_avm_burstcount_i => x"20" & kbc & x"01",
      s_avm_readdata_o(47 downto 32) => d16a, s_avm_readdata_o(31 downto 16) => krd, s_avm_readdata_o(15 downto 0) => d16b,
      s_avm_readdatavalid_o(2) => vvalid, s_avm_readdatavalid_o(1) => kvalid, s_avm_readdatavalid_o(0) => d1a,
      s_avm_waitrequest_o(2) => vwait, s_avm_waitrequest_o(1) => kwait, s_avm_waitrequest_o(0) => d1b,
      m_avm_write_o => hw, m_avm_read_o => hr, m_avm_address_o => haddr, m_avm_writedata_o => hwd,
      m_avm_byteenable_o => hbe, m_avm_burstcount_o => hbc, m_avm_readdata_i => hrd,
      m_avm_readdatavalid_i => hvalid, m_avm_waitrequest_i => hwait);

   -- maestro de video: pide rafagas de 32 en cuanto acaba la anterior
   p_vid : process (hclk)
      variable left : natural := 0;
   begin
      if rising_edge(hclk) then
         if hrst = '1' then vr <= '0'; left := 0;
         elsif vr = '1' then
            if vwait = '0' then vr <= '0'; left := 32; end if;
         else
            if vvalid = '1' then left := left - 1; end if;
            if left = 0 then vr <= '1'; end if;
         end if;
      end if;
   end process;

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
      variable wleft : natural := 0;
      variable ia : integer;
   begin
      if rising_edge(hclk) then
         hcnt <= hcnt + 1;
         hvalid <= '0';
         if pend > 0 then pend := pend - 1;
         elsif pend = 0 and left > 0 then
            ia := paddr - BASE;
            if ia >= 0 and ia < 524288 then hrd <= hmem(ia); else hrd <= x"BEEF"; end if;
            hvalid <= '1'; paddr := paddr + 1; left := left - 1;
            if left = 0 then busy <= 4; pend := -1; end if;
         elsif busy > 0 then busy <= busy - 1;
         end if;
         if hwait = '0' then
            if hw = '1' then
               assert unsigned(hbc) = 1 report "burst de escritura" severity failure;
               ia := to_integer(unsigned(haddr)) - BASE;
               if ia >= 0 and ia < 524288 then
                  if hbe(0) = '1' then hmem(ia)(7 downto 0) <= hwd(7 downto 0); end if;
                  if hbe(1) = '1' then hmem(ia)(15 downto 8) <= hwd(15 downto 8); end if;
               end if;
               busy <= 8;
            elsif hr = '1' then
               paddr := to_integer(unsigned(haddr)); left := to_integer(unsigned(hbc)); pend := 12;
            end if;
         end if;
         if pend >= 0 or left > 0 then inflight <= '1'; else inflight <= '0'; end if;
      end if;
   end process;
   hwait <= '1' when busy > 0 or inflight = '1' or hrst = '1' else '0';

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
      -- Arranque en frio: modelo Plus ya elegido, carga automatica del de sistema nada mas salir
      -- del reset, y el Z80 leyendo &0000 en cuanto sale de su reset (como en el MEGA65)
      sys_mode <= '1';
      wait for 200 ns; qrst <= '0'; hrst <= '0';
      wait for 5 us;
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
      salt <= 99;
      -- el Z80 pide &0000 todo el rato, tambien en reset
      addr <= x"0000"; mrd <= '1';
      wait until plus = '1' for 2 ms;
      assert plus = '1' report "no entra el modo Plus" severity failure;
      assert cold = '1' report "no es cache fria" severity failure;
      report "Plus encendido, unloads=" & integer'image(unloads) & " begins=" & integer'image(begins);
      wait for 1300 us;                             -- reset del CPC de cpc_roms
      reset <= '0';
      mrd <= '0'; clks(4);
      peek(16#0000#, 0, "arranque pagina 0"); peek(16#2345#, 0, "arranque pagina 0");
      for i in SEQ'range loop outp(16#BC00#, SEQ(i)); end loop;
      outp(16#DF00#, 128 + 3); peek(16#C123#, 3, "pagina 3"); peek(16#FFFF#, 3, "pagina 3");
      outp(16#DF00#, 128 + 1); peek(16#C000#, 1, "pagina 1"); peek(16#E777#, 1, "pagina 1");
      report "OK: arranque, rellenos " & integer'image(fills);
      report "TB_CART_BOOT PASADO";
      done <= true;
      wait;
   end process;

   p_timeout : process begin wait for 400 ms; assert done report "TIMEOUT" severity failure; wait; end process;
end architecture;
