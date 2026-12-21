----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.7, auditoria): banco de pruebas de cpc_dan.vhd (CPLD del Dandanator + cache)
--
-- Un Z80 de mentira genera ciclos de bus (M1, lectura, escritura) con phi_en_p/phi_en_n como
-- los del Amstrad_motherboard y ejecuta las secuencias de comandos del manual de 12Tone:
-- FD FD FD + LD (IY+d),B / C / A. Los rellenos de la cache los sirve un modelo que apunta que
-- pagina hay en cada hueco; cada lectura del Dandanator se comprueba contra ese modelo.
--
-- Prueba:
--   1. Tras el reset: slot 0 en &0000, la zona 1 apagada.
--   2. LD (IY+d),B: zona 0 al slot 5. LD (IY+d),C: zona 1 (&4000) al slot 3.
--   3. A3-04: con una ROM de 256 KB el slot 20 se lee como el 4; con una de 128 KB, el 10 como el 2.
--   4. ROM de 512 KB, cache llena: un fallo de la zona 0 no expulsa el slot de la zona 1.
--   5. LD (IY+d),A con el bit 6: apagar las dos zonas espera al siguiente RET.
--   6. Sin ROM (dan_i = 0) no hay lecturas del Dandanator.
-- Lo lanza run_sim.sh (TBS="tb_cpc_dan"), < 1 s con GHDL.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_cpc_dan is
end entity tb_cpc_dan;

architecture sim of tb_cpc_dan is

   signal clk     : std_logic := '0';
   signal cnt     : unsigned(2 downto 0) := (others => '0');
   signal phi_p   : std_logic := '0';
   signal phi_n   : std_logic := '0';
   signal reset   : std_logic := '1';
   signal dan     : std_logic := '0';
   signal addr    : std_logic_vector(15 downto 0) := (others => '0');
   signal data    : std_logic_vector(7 downto 0) := (others => '0');
   signal m1, mreq, rd, wr : std_logic := '0';
   signal ready   : std_logic;
   signal pages   : std_logic_vector(31 downto 0) := x"0000FFFF";

   signal d_rd    : std_logic;
   signal d_slot  : std_logic_vector(3 downto 0);
   signal d_wait  : std_logic;
   signal f_tgl   : std_logic;
   signal f_page  : std_logic_vector(4 downto 0);
   signal f_slot  : std_logic_vector(3 downto 0);
   signal f_done  : std_logic := '0';

   type t_model is array (0 to 15) of integer;
   signal model   : t_model := (others => -1);
   signal fills   : natural := 0;
   signal stop    : boolean := false;

begin

   clk <= not clk after 5 ns when not stop;

   -- Una T de 8 relojes: phi_en_p en la cuenta 0, phi_en_n en la 4
   p_phi : process (clk)
   begin
      if rising_edge(clk) then
         cnt   <= cnt + 1;
         phi_p <= '1' when cnt = 7 else '0';
         phi_n <= '1' when cnt = 3 else '0';
      end if;
   end process p_phi;

   ready <= not d_wait;

   dut : entity work.cpc_dan
      port map (
         clk_i => clk, reset_i => reset, dan_i => dan,
         phi_en_p_i => phi_p, phi_en_n_i => phi_n, ready_i => ready,
         cpu_addr_i => addr, cpu_data_i => data,
         m1_i => m1, mreq_i => mreq, rd_i => rd, wr_i => wr, romen_i => '0',
         rd_o => d_rd, slot_o => d_slot, wait_o => d_wait,
         fill_tgl_o => f_tgl, fill_page_o => f_page, fill_slot_o => f_slot,
         fill_done_i => f_done, pages_i => pages
      );

   -- cpc_cart de mentira: cada relleno tarda 40 relojes
   p_fill : process
      variable last : std_logic := '0';
   begin
      wait until rising_edge(clk);
      if f_tgl /= last then
         last := f_tgl;
         for i in 1 to 40 loop wait until rising_edge(clk); end loop;
         model(to_integer(unsigned(f_slot))) <= to_integer(unsigned(f_page));
         fills  <= fills + 1;
         f_done <= '1';
         wait until rising_edge(clk);
         f_done <= '0';
      end if;
   end process p_fill;

   p_main : process

      procedure tick is
      begin
         wait until rising_edge(clk) and phi_n = '1';
      end procedure;

      procedure idle is
      begin
         m1 <= '0'; mreq <= '0'; rd <= '0'; wr <= '0';
         tick;
      end procedure;

      procedure fetch(a : natural; d : std_logic_vector(7 downto 0)) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); data <= d;
         m1 <= '1'; mreq <= '1'; rd <= '1';
         tick; tick;
         idle;
      end procedure;

      procedure mem_wr(a : natural; d : std_logic_vector(7 downto 0)) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); data <= d;
         mreq <= '1'; wr <= '1';
         tick; tick;
         idle;
      end procedure;

      -- FD FD FD op d, y la escritura del registro (B, C o A) en (IY+d)
      procedure command(op : std_logic_vector(7 downto 0); v : natural) is
      begin
         fetch(16#8000#, x"FD"); fetch(16#8001#, x"FD"); fetch(16#8002#, x"FD");
         fetch(16#8003#, op);
         addr <= x"8004"; data <= x"00"; mreq <= '1'; rd <= '1';      -- el desplazamiento
         tick; tick; idle;
         mem_wr(16#9000#, std_logic_vector(to_unsigned(v, 8)));
         fetch(16#8005#, x"00");                                        -- NOP
      end procedure;

      -- Lectura de la memoria; devuelve si fue del Dandanator y que slot leyo
      procedure mem_rd(a : natural; is_dan : out boolean; slot : out integer) is
      begin
         addr <= std_logic_vector(to_unsigned(a, 16)); data <= x"00";
         mreq <= '1'; rd <= '1';
         tick;
         while d_wait = '1' loop tick; end loop;
         is_dan := d_rd = '1';
         if d_rd = '1' then
            wait for 1 ns;
            slot := model(to_integer(unsigned(d_slot)));
         else
            slot := -1;
         end if;
         tick;
         idle;
      end procedure;

      procedure expect(a : natural; pg : integer; msg : string) is
         variable v_dan : boolean;
         variable v_pg  : integer;
      begin
         mem_rd(a, v_dan, v_pg);
         if pg < 0 then
            assert not v_dan report msg & ": no deberia leer del Dandanator" severity failure;
         else
            assert v_dan report msg & ": no lee del Dandanator" severity failure;
            assert v_pg = pg report msg & ": slot " & integer'image(v_pg) & " en vez de " &
               integer'image(pg) severity failure;
         end if;
      end procedure;

      variable f0 : natural;

   begin
      for i in 1 to 4 loop tick; end loop;
      dan <= '1';
      for i in 1 to 4 loop tick; end loop;
      reset <= '0';
      for i in 1 to 4 loop tick; end loop;

      -- 1. Arranque
      expect(16#0000#, 0, "arranque &0000");
      expect(16#3FFF#, 0, "arranque &3FFF");
      expect(16#4000#, -1, "zona 1 apagada");
      expect(16#C000#, -1, "&C000 no es del Dandanator");
      report "OK: arranque con el slot 0 en &0000";

      -- 2. Zonas
      command(x"70", 5);
      expect(16#0010#, 5, "zona 0 al slot 5");
      command(x"71", 3);
      expect(16#4010#, 3, "zona 1 al slot 3");
      expect(16#0010#, 5, "zona 0 sigue en el 5");
      report "OK: LD (IY+d),B y LD (IY+d),C";

      -- 3. A3-04: ROM de 256 KB, el slot 20 se refleja en el 4
      command(x"70", 20);
      expect(16#0000#, 4, "slot 20 de una ROM de 256 KB");
      -- y con una de 128 KB (A2-12: modulo el tamano) el 10 es el 2 y el 21 el 5
      dan <= '0'; tick; pages <= x"000000FF"; tick; dan <= '1'; tick; tick;
      command(x"70", 10);
      expect(16#0000#, 2, "slot 10 de una ROM de 128 KB");
      command(x"70", 21);
      expect(16#0000#, 5, "slot 21 de una ROM de 128 KB");
      report "OK: slot que la ROM no trae (A3-04)";

      -- 4. ROM de 512 KB: llenar la cache y seguir fallando en la zona 0 con la zona 1 en uso
      dan <= '0'; tick; pages <= x"FFFFFFFF"; tick; dan <= '1'; tick; tick;
      for s in 0 to 15 loop
         command(x"70", s);
         expect(16#0000#, s, "llenado slot " & integer'image(s));
      end loop;
      command(x"71", 9);
      expect(16#4000#, 9, "zona 1 al slot 9");
      for s in 16 to 31 loop
         command(x"70", s);
         expect(16#0000#, s, "zona 0 al slot " & integer'image(s));
         f0 := fills;
         expect(16#4000#, 9, "zona 1 tras el slot " & integer'image(s));
         assert fills = f0 report "un fallo de la zona 0 expulso el slot de la zona 1" severity failure;
      end loop;
      f0 := fills;
      for i in 1 to 8 loop
         expect(16#0100#, 31, "alterna zona 0");
         expect(16#4100#, 9, "alterna zona 1");
      end loop;
      assert fills = f0 report "alternar las dos zonas rellena" severity failure;
      report "OK: cache llena, las paginas de las dos zonas protegidas";

      -- 5. Apagar con espera al RET: bit 7 = 1, bit 6 = 1, zonas en su sitio, las dos apagadas
      command(x"77", 16#C3#);
      expect(16#0000#, 31, "antes del RET sigue encendido");
      fetch(16#8010#, x"C9");                     -- RET
      fetch(16#8011#, x"00");
      expect(16#0000#, -1, "tras el RET, zona 0 apagada");
      expect(16#4000#, -1, "tras el RET, zona 1 apagada");
      report "OK: configuracion diferida hasta el RET";

      -- 6. Sin ROM
      reset <= '1'; tick; tick; reset <= '0'; tick;
      expect(16#0000#, 0, "tras el reset vuelve el slot 0");
      dan <= '0';
      tick; tick;
      expect(16#0000#, -1, "sin ROM no hay Dandanator");
      report "OK: sin ROM";

      report "rellenos totales: " & integer'image(fills);
      report "TB_DAN PASADO";
      stop <= true;
      wait;
   end process p_main;

end architecture sim;
