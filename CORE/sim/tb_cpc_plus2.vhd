-- CPC4MEGA65 (v1.5, M9 fases 2 y 3): banco de pruebas de sprites, interrupciones del ASIC y DMA
-- de sonido (cpc_plus.vhd + cpc_plus_spr.vhd + cpc_plus_dma.vhd). Lo lanza run_sim.sh
-- (TBS="tb_cpc_plus2").
--
--   1. Sprites: el sprite 0 (zoom x1) y el 1 (zoom x2 en X) solapados; se modela el haz (VSYNC y
--      lineas de 640 pixeles con disp) y se mira el color que sale pixel a pixel.
--   2. Interrupcion raster programable (PRI) y vector IM 2 (IVR).
--   3. DMA: una lista con LOAD, PAUSE, REPEAT/LOOP, INT y STOP en una RAM de juguete.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_cpc_plus2 is end entity;
architecture sim of tb_cpc_plus2 is
   signal clk : std_logic := '0';
   signal done : boolean := false;
   signal reset : std_logic := '1';
   signal addr : std_logic_vector(15 downto 0) := (others => '0');
   signal dout : std_logic_vector(7 downto 0) := (others => '0');
   signal iorq, zwr, mrd, mwr, m1 : std_logic := '0';
   signal unl, crd, asel, intr, gaoff : std_logic;
   signal page : std_logic_vector(3 downto 0);
   signal aq, ivec : std_logic_vector(7 downto 0);
   signal ce : std_logic := '0';
   signal pen : std_logic_vector(5 downto 0) := "000000";
   signal disp, hs, vs, hs_b, hs_t : std_logic := '0';
   signal row : std_logic_vector(6 downto 0) := (others => '0');
   signal ra : std_logic_vector(4 downto 0) := (others => '0');
   signal r, g, b : std_logic_vector(7 downto 0);
   signal pwe, dreq : std_logic;
   signal dack : std_logic := '0';
   signal preg : std_logic_vector(3 downto 0);
   signal pdat : std_logic_vector(7 downto 0);
   signal daddr, ddata : std_logic_vector(15 downto 0);
   type ram_t is array (0 to 255) of std_logic_vector(15 downto 0);
   signal ram : ram_t := (others => x"4020");   -- STOP por defecto
   type psg_t is array (0 to 15) of natural;
   signal psg : psg_t := (others => 0);
   signal psg_writes : natural := 0;
   signal beam_on : boolean := false;
   signal line_no : natural := 0;
   type rgbl_t is array (0 to 639) of std_logic_vector(11 downto 0);
   signal seen : rgbl_t;          -- color de cada pixel de la linea vigilada
   signal watch : integer := -1;  -- linea (desde el VSYNC) que se guarda en "seen"
   signal cnt : natural := 0;
begin
   clk <= not clk after 7.8125 ns when not done;   -- 64 MHz
   dut : entity work.cpc_plus port map (
      clk_i => clk, reset_i => reset, plus_i => '1', cpu_addr_i => addr, cpu_dout_i => dout,
      iorq_i => iorq, wr_i => zwr, mem_rd_i => mrd, mem_wr_i => mwr, unlocked_o => unl,
      cart_rd_o => crd, cart_page_o => page, wait_o => open, pages_i => x"0000FFFF", cold_i => '0',
      fill_tgl_o => open, fill_page_o => open, fill_slot_o => open, fill_done_i => '0',
      asic_sel_o => asel, asic_q_o => aq,
      m1_i => m1, crtc_hs_i => hs, crtc_vs_i => vs, crtc_row_i => row, crtc_ra_i => ra,
      crtc_in_adj_i => '0', ga_int_i => '0', splt_o => open, ssa_o => open, vscroll_o => open,
      int_o => intr, ga_int_off_o => gaoff, ivec_o => ivec, psg_we_o => pwe, psg_reg_o => preg,
      psg_data_o => pdat, dma_req_o => dreq, dma_addr_o => daddr, dma_ack_i => dack, dma_data_i => ddata,
      ce_pix_i => ce, pen_i => pen, disp_i => disp, red_o => r, green_o => g, blue_o => b);

   hs <= hs_b or hs_t;
   -- ce de 16 MHz
   p_ce : process (clk) begin
      if rising_edge(clk) then
         cnt <= (cnt + 1) mod 4;
         if cnt = 3 then ce <= '1'; else ce <= '0'; end if;
      end if;
   end process;

   -- RAM de juguete para el DMA: 3 ciclos de latencia
   p_ram : process (clk)
      variable wt : natural := 0;
   begin
      if rising_edge(clk) then
         dack <= '0';
         if dreq = '1' and dack = '0' then
            if wt = 3 then
               ddata <= ram(to_integer(unsigned(daddr(8 downto 1)))); dack <= '1'; wt := 0;
            else wt := wt + 1; end if;
         end if;
         if pwe = '1' then
            psg(to_integer(unsigned(preg))) <= to_integer(unsigned(pdat));
            psg_writes <= psg_writes + 1;
         end if;
      end if;
   end process;

   -- Haz: lineas de 64 us = 1024 ce; pantalla en los ce 100..739 (640 pixeles), HSYNC 800..863.
   -- VSYNC en las lineas 0..3, pantalla de la 8 en adelante. pen = (x mod 4), sin blank.
   p_beam : process (clk)
      variable h : natural := 0;
   begin
      if rising_edge(clk) then
         if ce = '1' and beam_on then
            -- lo que sale ahora (rgb) corresponde al pixel de hace 1 ce
            if watch >= 0 and line_no = watch + 4 + 4 and h >= 101 and h <= 740 then
               seen(h - 101) <= g(3 downto 0) & r(3 downto 0) & b(3 downto 0);
            end if;
            h := h + 1;
            if h = 1024 then
               h := 0;
               line_no <= (line_no + 1) mod 64;
            end if;
            if line_no < 4 then vs <= '1'; else vs <= '0'; end if;
            if h >= 100 and h < 740 and line_no >= 8 then
               disp <= '1'; pen <= "000" & std_logic_vector(to_unsigned(h mod 4, 3));
            else
               disp <= '0'; pen <= "010000";
            end if;
            if h >= 800 and h < 864 then hs_b <= '1'; else hs_b <= '0'; end if;
         end if;
      end if;
   end process;

   p : process
      procedure clks(n : natural) is begin for i in 1 to n loop wait until rising_edge(clk); end loop; end;
      procedure outp(a : natural; d : natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); dout <= std_logic_vector(to_unsigned(d, 8));
         clks(2); iorq <= '1'; zwr <= '1'; clks(8); iorq <= '0'; zwr <= '0'; clks(4);
      end;
      procedure poke(a : natural; d : natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); dout <= std_logic_vector(to_unsigned(d, 8));
         clks(2); mwr <= '1'; clks(8); mwr <= '0'; clks(4);
      end;
      procedure peek(a : natural; v : out natural) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); mrd <= '1'; clks(4);
         v := to_integer(unsigned(aq)); mrd <= '0'; clks(2);
      end;
      type seq_t is array (0 to 16) of natural;
      constant SEQ : seq_t := (16#FF#, 0, 16#FF#, 16#77#, 16#B3#, 16#51#, 16#A8#, 16#D4#, 16#62#,
                               16#39#, 16#9C#, 16#46#, 16#2B#, 16#15#, 16#8A#, 16#CD#, 16#EE#);
      variable v : natural;
      variable exp : std_logic_vector(11 downto 0);
      procedure col(x : natural; e : std_logic_vector(11 downto 0); tag : string) is
      begin
         assert seen(x) = e report tag & ": pixel " & integer'image(x) & " = " &
            integer'image(to_integer(unsigned(seen(x)))) & ", se esperaba " & integer'image(to_integer(unsigned(e)))
            severity failure;
      end;
   begin
      clks(8); reset <= '0'; clks(8);
      for i in SEQ'range loop outp(16#BC00#, SEQ(i)); end loop;
      assert unl = '1' report "sin desbloquear" severity failure;
      outp(16#7F00#, 16#B8#);          -- RMR2: pagina del ASIC en &4000

      -- Paleta: plumas 0..3 = 001..004, borde 00F, sprite 5 (entrada 21) = A5A, sprite 7 = 7E7
      for i in 0 to 3 loop poke(16#6400# + 2 * i, i + 1); poke(16#6401# + 2 * i, 0); end loop;
      poke(16#6420#, 16#0F#); poke(16#6421#, 0);
      poke(16#6400# + 42, 16#5A#); poke(16#6401# + 42, 16#0A#);
      poke(16#6400# + 46, 16#E7#); poke(16#6401# + 46, 16#07#);

      -- Sprite 0: filas 2 y 3 de color 5 (columnas 0..15); en (20, 3), x1
      for c in 0 to 15 loop poke(16#4000# + 2 * 16 + c, 5); poke(16#4000# + 3 * 16 + c, 5); end loop;
      peek(16#4000# + 2 * 16 + 7, v); assert v mod 16 = 5 report "RAM de sprites no se lee" severity failure;
      poke(16#6000#, 20); poke(16#6001#, 0); poke(16#6002#, 3); poke(16#6003#, 0); poke(16#6004#, 2#0101#);
      peek(16#6000#, v); assert v = 20 report "X del sprite 0 no se lee" severity failure;
      -- Sprite 1: fila 0 color 7 solo en las columnas 0 y 15; en (16, 5), x2 en X, x1 en Y
      poke(16#4100#, 7); poke(16#4100# + 15, 7);
      poke(16#6008#, 16); poke(16#6009#, 0); poke(16#600A#, 5); poke(16#600B#, 0); poke(16#600C#, 2#1001#);
      -- v1.7 (A2-03): sprite 2 con coordenadas negativas: X = &03FC (-4), Y = &01FB (-5). Su fila 10
      -- cae en la linea 5 y su columna 15 en x = 11 (color 7)
      poke(16#4200# + 10 * 16 + 15, 7);
      poke(16#6010#, 16#FC#); poke(16#6011#, 16#03#); poke(16#6012#, 16#FB#); poke(16#6013#, 16#01#); poke(16#6014#, 2#0101#);

      beam_on <= true;
      -- Linea 5: sprite 0 fila 2 (20..35) y sprite 1 fila 0 (16,17 y 46,47); el 0 va delante
      watch <= 5;
      wait until line_no = 5 + 4 + 4 + 1; clks(10);
      col(10, x"003", "pantalla");               -- pluma 10 mod 4 = 2 -> 003
      col(16, x"7E7", "sprite 1 x2");
      col(17, x"7E7", "sprite 1 x2");
      col(18, x"003", "pantalla tras sprite 1");
      col(20, x"A5A", "sprite 0");
      col(35, x"A5A", "sprite 0 fin");
      col(36, x"001", "pantalla tras sprite 0");
      col(46, x"7E7", "sprite 1 col 15 x2");
      col(47, x"7E7", "sprite 1 col 15 x2");
      col(48, x"001", "fin sprite 1");
      col(11, x"7E7", "sprite 2 con X e Y negativos (A2-03)");
      col(12, x"001", "tras sprite 2");
      report "OK: sprites, prioridad y zoom";

      -- Linea 7: el sprite 0 no tiene la fila 4 pintada -> pantalla
      watch <= 7;
      wait until line_no = 7 + 4 + 4 + 1; clks(10);
      col(25, x"002", "fila vacia del sprite 0");
      report "OK: fila transparente";

      -- Scroll fino de 4 pixeles con borde en los 16 primeros
      poke(16#6804#, 16#84#);
      watch <= 6;
      wait until line_no = 6 + 4 + 4 + 1; clks(10);
      col(3, x"00F", "borde de SSCR bit 7");
      report "OK: SSCR";
      poke(16#6804#, 0);

      -- 2. PRI: interrupcion al empezar el HSYNC de la linea VC=2, RC=3 -> PRI = 2*8+3 = 19
      beam_on <= false; clks(100);
      poke(16#6805#, 16#40#);          -- IVR: vector &40, borrado automatico del DMA
      poke(16#6800#, 19);
      assert gaoff = '1' report "con PRI la interrupcion del GA deberia apagarse" severity failure;
      row <= "0000010"; ra <= "00011";
      hs_t <= '1'; clks(10); hs_t <= '0'; clks(4);
      assert intr = '1' report "no salta la PRI" severity failure;
      peek(16#6C0F#, v); assert v >= 128 report "DCSR bit 7 no marca la raster" severity failure;
      addr <= x"0000"; m1 <= '1'; clks(2); iorq <= '1'; clks(4);
      assert ivec = x"46" report "vector raster mal: " & integer'image(to_integer(unsigned(ivec))) severity failure;
      iorq <= '0'; m1 <= '0'; clks(4);
      assert intr = '0' report "el reconocimiento no borra la PRI" severity failure;
      peek(16#6C0F#, v); assert v >= 128 report "DCSR bit 7 debe seguir a 1 tras reconocer la raster" severity failure;
      row <= "0000011"; hs_t <= '1'; clks(10); hs_t <= '0'; clks(4);
      assert intr = '0' report "PRI en otra linea" severity failure;
      report "OK: PRI e IVR";

      -- 3. DMA canal 1 en &0040: LOAD R8=&0F, REPEAT 2, LOAD R0=&11, LOOP, PAUSE 2, INT|STOP
      ram(16#20#) <= x"080F"; ram(16#21#) <= x"2002"; ram(16#22#) <= x"0011"; ram(16#23#) <= x"4001";
      ram(16#24#) <= x"1002"; ram(16#25#) <= x"4030";
      poke(16#6C04#, 16#40#); poke(16#6C05#, 0); poke(16#6C06#, 0);   -- SAR = &0040, preescalado 0
      poke(16#6C0F#, 2#010#);                                         -- canal 1
      for l in 1 to 14 loop hs_t <= '1'; clks(30); hs_t <= '0'; clks(30); end loop;
      assert psg(8) = 16#0F# report "LOAD R8 no llega" severity failure;
      assert psg(0) = 16#11# report "LOAD R0 no llega" severity failure;
      assert psg_writes = 3 report "REPEAT 2 deberia dar 2 LOAD R0 (v1.7, A2-01): escrituras " & integer'image(psg_writes) severity failure;
      assert intr = '1' report "INT del DMA no salta" severity failure;
      peek(16#6C0F#, v);
      assert (v / 32) mod 2 = 1 report "DCSR bit 5 (canal 1) no marca" severity failure;
      assert (v / 2) mod 2 = 0 report "STOP no apaga el canal 1" severity failure;
      addr <= x"0000"; m1 <= '1'; clks(2); iorq <= '1'; clks(4);
      assert ivec = x"42" report "vector DMA 1 mal: " & integer'image(to_integer(unsigned(ivec))) severity failure;
      iorq <= '0'; m1 <= '0'; clks(4);
      assert intr = '0' report "el reconocimiento no borra la del DMA" severity failure;
      peek(16#6C0F#, v); assert v < 128 report "DCSR bit 7 debe ir a 0 tras reconocer el DMA" severity failure;
      report "OK: DMA";

      -- v1.7 (A2-01): REPEAT N da N vueltas y REPEAT 0 una, como el 6128 Plus real (dmatest.dsk:
      -- 0,1,2,3,4 -> 1,1,2,3,4). Canal 0 en &0080: REPEAT n, LOAD R0=n, LOOP, STOP
      for n in 0 to 4 loop
         ram(16#40#) <= std_logic_vector(to_unsigned(16#2000# + n, 16));
         ram(16#41#) <= std_logic_vector(to_unsigned(n, 16)); ram(16#42#) <= x"4001"; ram(16#43#) <= x"4020";
         exp := std_logic_vector(to_unsigned(psg_writes, 12));
         poke(16#6C00#, 16#80#); poke(16#6C01#, 0); poke(16#6C02#, 0); poke(16#6C0F#, 2#001#);
         for l in 1 to 16 loop hs_t <= '1'; clks(30); hs_t <= '0'; clks(30); end loop;
         peek(16#6C0F#, v); assert v mod 2 = 0 report "STOP no apaga el canal 0" severity failure;
         assert psg_writes - to_integer(unsigned(exp)) = maximum(n, 1) report "REPEAT " & integer'image(n) &
            " da " & integer'image(psg_writes - to_integer(unsigned(exp))) & " vueltas" severity failure;
      end loop;
      report "OK: REPEAT 0..4 = 1,1,2,3,4 vueltas";

      -- v1.7 (A2-05): volver a bloquear el ASIC (la secuencia sin el CD final) no cierra su pagina
      for i in 0 to 14 loop outp(16#BC00#, SEQ(i)); end loop;
      outp(16#BC00#, 16#A5#);
      assert unl = '0' report "el ASIC deberia estar bloqueado" severity failure;
      peek(16#6000#, v); assert v = 20 report "con el ASIC bloqueado la pagina deberia seguir abierta" severity failure;
      report "OK: bloquear el ASIC deja la pagina abierta";

      report "TB_PLUS2 PASADO";
      done <= true; wait;
   end process;
end architecture;
