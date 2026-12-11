----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: banco de pruebas de cpc_fdd (floppy_phys + fdc_phys) contra drive_model.
--
-- Hace lo que hace el u765 con el parche M5100: motor del CPC, cilindro presente (ph_pcn),
-- peticion por conmutacion, respuesta, y el sector leido por ph_addr/ph_q comprobado byte a
-- byte. Reloj de 16 MHz (las celdas DD son 32 ciclos) para que la simulacion vaya deprisa.
--
--   uso: wsl -d Ubuntu -- bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/run_sim.sh  (TBS=tb_fdc_phys)
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.drive_model_pkg.all;

entity tb_fdc_phys is
end entity tb_fdc_phys;

architecture sim of tb_fdc_phys is

   constant C_HZ   : natural := 16_000_000;
   constant C_CLK  : time := 1 sec / C_HZ;

   signal clk      : std_logic := '0';
   signal rst      : std_logic := '1';
   signal done_sim : boolean := false;

   -- lado u765
   signal enable   : std_logic := '1';
   signal motor    : std_logic := '0';
   signal req      : std_logic := '0';
   signal op       : std_logic_vector(1 downto 0) := "00";
   signal rc, rh, rr, rn : std_logic_vector(7 downto 0) := x"00";
   signal side     : std_logic := '0';
   signal pcn      : std_logic_vector(7 downto 0) := x"00";
   signal done     : std_logic;
   signal err      : std_logic_vector(15 downto 0);
   signal deleted  : std_logic;
   signal id       : std_logic_vector(31 downto 0);
   signal addr     : std_logic_vector(8 downto 0) := (others => '0');
   signal q        : std_logic_vector(7 downto 0);
   signal ready, wp, spin, busy, merr : std_logic;
   signal stat     : std_logic_vector(255 downto 0);

   -- pines
   signal sel_n, motor_n, step_n, dir, side1_n, wdata_n, wgate_n : std_logic;
   signal trk0_n, index_n, chg_n, rdata_n, wprot_n : std_logic;
   signal dens, motb, selb : std_logic;

   -- el modelo
   signal disk_in   : boolean := true;
   signal variant   : natural := 0;
   signal wprot     : boolean := false;
   signal spd       : integer := 0;
   signal jit       : integer := 10;
   signal head_jump : integer := -1;
   signal head      : integer;
   signal wr_ok, wr_bad, fmt_ok, fmt_bad, fmt_gap3, fmt_nsec, fmt_fill, steps : natural;
   signal wr_last_del : boolean;

   signal errors   : natural := 0;
   signal we, wdel : std_logic := '0';
   signal ffirst, flast : std_logic := '0';
   signal fgap, ffill : std_logic_vector(7 downto 0) := x"00";
   signal wd       : std_logic_vector(7 downto 0) := (others => '0');

   function wpat(seed, i : natural) return natural is
   begin
      return (3 * i + 5 * seed + 16#5A#) mod 256;
   end function wpat;

begin

   clk <= not clk after C_CLK / 2 when not done_sim;

   i_dut : entity work.cpc_fdd
      generic map (
         G_CLK_HZ     => C_HZ
      )
      port map (
         clk_i        => clk,
         rst_i        => rst,
         enable_i     => enable,
         cpc_motor_i  => motor,
         ph_req_i     => req,
         ph_op_i      => op,
         ph_c_i       => rc,
         ph_h_i       => rh,
         ph_r_i       => rr,
         ph_n_i       => rn,
         ph_side_i    => side,
         ph_pcn_i     => pcn,
         ph_done_o    => done,
         ph_err_o     => err,
         ph_deleted_o => deleted,
         ph_id_o      => id,
         ph_addr_i    => addr,
         ph_q_o       => q,
         ph_del_i     => wdel,
         ph_we_i      => we,
         ph_wd_i      => wd,
         ph_ffirst_i  => ffirst,
         ph_flast_i   => flast,
         ph_fgap_i    => fgap,
         ph_ffill_i   => ffill,
         ready_o      => ready,
         wp_o         => wp,
         spin_o       => spin,
         busy_o       => busy,
         error_o      => merr,
         stat_o       => stat,
         f_density_o  => dens,
         f_motora_o   => motor_n,
         f_motorb_o   => motb,
         f_selecta_o  => sel_n,
         f_selectb_o  => selb,
         f_side1_o    => side1_n,
         f_stepdir_o  => dir,
         f_step_o     => step_n,
         f_wdata_o    => wdata_n,
         f_wgate_o    => wgate_n,
         f_index_i    => index_n,
         f_track0_i   => trk0_n,
         f_writeprotect_i => wprot_n,
         f_diskchanged_i  => chg_n,
         f_rdata_i    => rdata_n
      );

   i_drive : entity work.drive_model
      port map (
         sel_n => sel_n, motor_n => motor_n, step_n => step_n, dir => dir, side1_n => side1_n,
         wdata_n => wdata_n, wgate_n => wgate_n, trk0_n => trk0_n, index_n => index_n,
         chg_n => chg_n, rdata_n => rdata_n, wprot_n => wprot_n,
         disk_in => disk_in, variant => variant, wprot => wprot, spd => spd, jit => jit,
         head_jump => head_jump, done_sim => done_sim, head_o => head,
         wr_ok => wr_ok, wr_bad => wr_bad, fmt_ok => fmt_ok, fmt_bad => fmt_bad,
         fmt_gap3 => fmt_gap3, fmt_nsec => fmt_nsec, fmt_fill => fmt_fill,
         wr_last_del => wr_last_del, steps => steps
      );

   p_main : process
      procedure check(ok : boolean; what : string) is
      begin
         if ok then
            report "ok   " & what;
         else
            report "FAIL " & what severity error;
            errors <= errors + 1;
         end if;
      end procedure check;

      -- una peticion como la hace el u765; devuelve el tiempo que tardo
      procedure request(o : std_logic_vector(1 downto 0); c, h, r : natural; sd : natural;
                        cyl : natural; maxt : time; t : out time) is
         variable v_t : time;
      begin
         pcn  <= std_logic_vector(to_unsigned(cyl, 8));
         op   <= o;
         rc   <= std_logic_vector(to_unsigned(c, 8));
         rh   <= std_logic_vector(to_unsigned(h, 8));
         rr   <= std_logic_vector(to_unsigned(r, 8));
         rn   <= x"02";
         side <= '1' when sd = 1 else '0';
         wait until rising_edge(clk);
         req <= not req;
         v_t := now;
         wait until rising_edge(clk);
         while done /= req loop
            wait until rising_edge(clk);
            if now - v_t > maxt then
               t := now - v_t;
               return;
            end if;
         end loop;
         t := now - v_t;
      end procedure request;

      -- leer un sector y comprobar estado y datos (want_v: variante del patron; fillv: relleno)
      procedure ask(c, h, r : natural; want : std_logic_vector(15 downto 0); what : string;
                    maxt : time := 4 sec; want_v : natural := 0; fillv : integer := -1;
                    cyl : integer := -1; sd : integer := -1; want_del : std_logic := '0';
                    wseed : integer := -1) is
         variable v_t   : time;
         variable v_bad : natural := 0;
         variable v_cyl, v_sd : natural;
         variable v_exp : natural;
      begin
         v_cyl := c; v_sd := h;
         if cyl >= 0 then v_cyl := cyl; end if;
         if sd >= 0 then v_sd := sd; end if;
         request("00", c, h, r, v_sd, v_cyl, maxt, v_t);
         if done /= req then
            check(false, what & ": sin respuesta en " & integer'image(v_t / 1 ms) & " ms");
            return;
         end if;
         check(err = want and deleted = want_del, what & ": estado " & to_hstring(err) &
               " borrado " & std_logic'image(deleted) & " en " & integer'image(v_t / 1 ms) & " ms");
         if (want = x"0000" or want = x"2020") and err = want then
            for i in 0 to 512 loop
               if i <= 511 then
                  addr <= std_logic_vector(to_unsigned(i, 9));
               end if;
               wait until rising_edge(clk);
               if i > 0 then
                  if wseed >= 0 then
                     v_exp := wpat(wseed, i - 1);
                  elsif fillv >= 0 then
                     v_exp := fillv;
                  else
                     v_exp := pat(c, h, r, i - 1, want_v);
                  end if;
                  if to_integer(unsigned(q)) /= v_exp then
                     v_bad := v_bad + 1;
                  end if;
               end if;
            end loop;
            if want = x"0000" then
               check(v_bad = 0, what & ": datos (" & integer'image(v_bad) & " mal)");
            end if;
         end if;
      end procedure ask;

      -- grabar un sector: los 512 bytes al buffer de escritura (como el u765 en EXEC6) y la peticion
      procedure wr(c, h, r : natural; seed : natural; want : std_logic_vector(15 downto 0);
                   what : string; del : std_logic := '0') is
         variable v_t : time;
      begin
         for i in 0 to 511 loop
            addr <= std_logic_vector(to_unsigned(i, 9));
            wd   <= std_logic_vector(to_unsigned(wpat(seed, i), 8));
            we   <= '1';
            wait until rising_edge(clk);
         end loop;
         we   <= '0';
         wdel <= del;
         request("01", c, h, r, h, c, 4 sec, v_t);
         check(done = req and err = want, what & ": estado " & to_hstring(err) & " en " &
               integer'image(v_t / 1 ms) & " ms");
      end procedure wr;

      -- FORMAT como el u765: una peticion por ID; la ultima graba la pista
      procedure fmt(cyl, h, nsec, r0, gap, fill : natural; want : std_logic_vector(15 downto 0);
                    what : string) is
         variable v_t : time;
         variable v_ok : boolean := true;
      begin
         pcn   <= std_logic_vector(to_unsigned(cyl, 8));
         side  <= '1' when h = 1 else '0';
         fgap  <= std_logic_vector(to_unsigned(gap, 8));
         ffill <= std_logic_vector(to_unsigned(fill, 8));
         for k in 0 to nsec - 1 loop
            op <= "11";
            rc <= std_logic_vector(to_unsigned(cyl, 8));
            rh <= std_logic_vector(to_unsigned(h, 8));
            rr <= std_logic_vector(to_unsigned(r0 + k, 8));
            rn <= x"02";
            ffirst <= '1' when k = 0 else '0';
            flast  <= '1' when k = nsec - 1 else '0';
            wait until rising_edge(clk);
            req <= not req;
            v_t := now;
            wait until rising_edge(clk);
            while done /= req and now - v_t < 4 sec loop
               wait until rising_edge(clk);
            end loop;
            if done /= req then
               v_ok := false;
            end if;
            exit when err /= x"0000";
         end loop;
         ffirst <= '0';
         flast  <= '0';
         check(v_ok and done = req and err = want, what & ": estado " & to_hstring(err) & " en " &
               integer'image((now - v_t) / 1 ms) & " ms");
      end procedure fmt;

      procedure read_id(cyl, sd : natural; want : std_logic_vector(15 downto 0); what : string;
                        want_id : std_logic_vector(31 downto 0) := x"00000000") is
         variable v_t : time;
      begin
         request("10", 0, 0, 0, sd, cyl, 4 sec, v_t);
         check(done = req and err = want and (want /= x"0000" or (id(31 downto 16) = want_id(31 downto 16) and id(7 downto 0) = x"02")),
               what & ": estado " & to_hstring(err) & " ID " & to_hstring(id) & " en " &
               integer'image(v_t / 1 ms) & " ms");
      end procedure read_id;

      variable v_t : time;
      variable v_rc : std_logic_vector(15 downto 0);
   begin
      wait for 1 us;
      rst <= '0';
      wait for 1 ms;
      check(sel_n = '1' and motor_n = '1', "en reposo: ni seleccionada ni motor");

      -- el CPC enciende el motor; AMSDOS espera ~1 s antes de la primera orden
      motor <= '1';
      wait for 1100 ms;
      check(ready = '1', "motor del CPC: hay disquete girando (ready)");
      wait for 300 ms;
      check(head = 0, "arranque: recalibrado a la pista 0 (cabeza en " & integer'image(head) & ")");
      check(chg_n = '1', "DSKCHG borrada con el paso de ida y vuelta");

      -- pista 0: los 9 sectores; despues del primero salen del buffer
      ask(0, 0, 16#C1#, x"0000", "0/0/C1");
      v_t := now;
      for r in 16#C2# to 16#C9# loop
         ask(0, 0, r, x"0000", "0/0/" & to_hstring(to_unsigned(r, 8)), maxt => 300 ms);
      end loop;
      check(now - v_t < 215 ms, "0/0/C2-C9 dentro de la misma vuelta (del buffer): " &
            integer'image((now - v_t) / 1 ms) & " ms");

      -- busqueda (el u765 cambia su cilindro presente) y la cara 1
      ask(3, 0, 16#C5#, x"0000", "3/0/C5 (busqueda)");
      check(head = 3, "cabeza en el cilindro 3 (" & integer'image(head) & ")");
      ask(3, 1, 16#C7#, x"0000", "3/1/C7 (cara 1)");
      ask(3, 1, 16#41#, x"0004", "3/1/41: no esta en la pista (ND)");
      ask(5, 0, 16#C3#, x"2020", "5/0/C3: CRC de datos (DE, DD)");
      ask(5, 0, 16#C4#, x"0000", "5/0/C4 (vecino del malo)");
      ask(6, 0, 16#C4#, x"0000", "6/0/C4: datos borrados (F8)", want_del => '1');
      ask(7, 0, 16#C2#, x"0101", "7/0/C2: ID sin campo de datos (MA, MD)");
      ask(7, 0, 16#C3#, x"0000", "7/0/C3 (vecino)");
      ask(39, 0, 16#C9#, x"0000", "39/0/C9");
      -- el CPC pide un cilindro en el ID que no es donde esta la cabeza
      ask(10, 0, 16#C1#, x"1004", "ID C=10 con la cabeza en 11: ND, WC", cyl => 11);

      -- M5104: como mide el giro CPC Doctor: READ DATA de C=0 R=0 con la cabeza en otra pista,
      -- dos seguidos. El primero acaba en un indice; el segundo dura justo dos vueltas (400 ms
      -- a 300 rpm), como en un 765, y sin recalibrar (los ID son de la pista de la cabeza)
      v_rc := stat(159 downto 144);
      request("00", 0, 0, 0, 0, 11, 4 sec, v_t);
      check(done = req and err = x"1004", "RPM: 0/0/00 con la cabeza en 11: ND, WC (" &
            to_hstring(err) & ")");
      request("00", 0, 0, 0, 0, 11, 4 sec, v_t);
      check(done = req and err = x"1004" and v_t > 390 ms and v_t < 410 ms,
            "RPM: el segundo dura dos vueltas: " & integer'image(v_t / 1 ms) & " ms");
      check(stat(159 downto 144) = v_rc, "RPM: sin recalibrar");

      -- READ ID
      read_id(12, 0, x"0000", "READ ID en 12/0 (el siguiente ID que pase)", x"0C000002");

      -- pasos perdidos: la cabeza en otro sitio; los ID lo dicen; se recalibra una vez
      head_jump <= 17;
      wait for 1 us;
      head_jump <= -1;
      ask(20, 0, 16#C6#, x"0000", "pasos perdidos: 20/0/C6 tras recalibrar");
      check(head = 20, "pasos perdidos: cabeza en 20 (" & integer'image(head) & ")");

      -- ESCRIBIR (paso 4)
      ask(9, 0, 16#C3#, x"0000", "9/0/C3 antes de grabar (al buffer)");
      wr(9, 0, 16#C3#, 1, x"0000", "grabar 9/0/C3");
      check(wr_ok = 1 and wr_bad = 0, "el disco tiene un campo de datos bien grabado (" &
            integer'image(wr_ok) & " bien, " & integer'image(wr_bad) & " mal)");
      ask(9, 0, 16#C3#, x"0000", "9/0/C3 releido: lo grabado, no el buffer viejo", wseed => 1);
      ask(9, 0, 16#C8#, x"0000", "9/0/C8 (el siguiente en la pista) intacto");
      ask(9, 0, 16#C2#, x"0000", "9/0/C2 (el anterior en la pista) intacto");
      wr(9, 0, 16#C5#, 2, x"0000", "grabar BORRADO 9/0/C5", del => '1');
      check(wr_last_del, "el campo grabado lleva la marca F8");
      ask(9, 0, 16#C5#, x"0000", "9/0/C5 releido: borrado", wseed => 2, want_del => '1');
      wr(9, 1, 16#C9#, 3, x"0000", "grabar 9/1/C9 (cara 1, el ultimo de la pista)");
      ask(9, 1, 16#C9#, x"0000", "9/1/C9 releido", wseed => 3);
      wr(9, 0, 16#41#, 4, x"0004", "grabar 9/0/41: no esta (ND)");
      wr(7, 0, 16#C2#, 4, x"0000", "grabar 7/0/C2: el ID esta (sin datos detras): se graba");
      wprot <= true;
      wait for 1 ms;
      wr(9, 0, 16#C1#, 5, x"0002", "protegido: NW");
      check(wp = '1', "wp_o con la pestana puesta");
      wprot <= false;
      wait for 1 ms;
      check(wr_ok = 4 and wr_bad = 0, "campos bien grabados: " & integer'image(wr_ok) &
            ", mal: " & integer'image(wr_bad));
      -- se corta la grabacion: la unidad se apaga a mitad
      for i in 0 to 511 loop
         addr <= std_logic_vector(to_unsigned(i, 9));
         wd   <= std_logic_vector(to_unsigned(wpat(6, i), 8));
         we   <= '1';
         wait until rising_edge(clk);
      end loop;
      we <= '0';
      wdel <= '0';
      pcn <= x"09"; op <= "01"; rc <= x"09"; rh <= x"00"; rr <= x"C4"; side <= '0';
      wait until rising_edge(clk);
      req <= not req;
      wait until wgate_n = '0' for 3 sec;
      wait for 4 ms;
      enable <= '0';
      wait for 1 ms;
      check(done = req and err = x"0010", "grabacion cortada: OR (" & to_hstring(err) & ")");
      check(wgate_n = '1', "WGATE cerrada al cortar");
      check(wr_bad = 1, "el modelo ve el campo cortado como malo");
      enable <= '1';
      wait for 1300 ms;
      ask(9, 0, 16#C4#, x"2020", "9/0/C4 tras el corte: CRC mal (DE, DD)");
      wr(9, 0, 16#C4#, 7, x"0000", "regrabar 9/0/C4");
      ask(9, 0, 16#C4#, x"0000", "9/0/C4 releido tras regrabar", wseed => 7);

      -- FORMAT (paso 5)
      ask(30, 0, 16#C1#, x"0000", "30/0/C1 antes de formatear (al buffer)");
      fmt(30, 0, 9, 16#C1#, 16#52#, 16#E5#, x"0000", "FORMAT 30/0: 9 x 512, C1-C9, gap 52, E5");
      check(fmt_ok = 1 and fmt_bad = 0 and fmt_nsec = 9 and fmt_gap3 = 16#52# and fmt_fill = 16#E5#,
            "pista grabada: " & integer'image(fmt_nsec) & " sectores, gap " & integer'image(fmt_gap3) &
            ", relleno " & integer'image(fmt_fill));
      ask(30, 0, 16#C1#, x"0000", "30/0/C1 tras formatear: E5, no el buffer viejo", fillv => 16#E5#);
      ask(30, 0, 16#C9#, x"0000", "30/0/C9 tras formatear", fillv => 16#E5#);
      wr(30, 0, 16#C4#, 8, x"0000", "grabar 30/0/C4 en la pista recien formateada");
      ask(30, 0, 16#C4#, x"0000", "30/0/C4 releido", wseed => 8);
      ask(30, 0, 16#C5#, x"0000", "30/0/C5 (el siguiente) intacto", fillv => 16#E5#);
      fmt(31, 1, 9, 16#41#, 16#52#, 16#AA#, x"0000", "FORMAT 31/1: SYSTEM (41-49), relleno AA");
      ask(31, 1, 16#45#, x"0000", "31/1/45", fillv => 16#AA#);
      fmt(32, 0, 10, 16#01#, 16#52#, 16#E5#, x"0000", "FORMAT 32/0: 10 sectores, gap 52 no cabe");
      check(fmt_nsec = 10 and fmt_gap3 <= 23 and fmt_gap3 >= 20, "10 sectores con gap acortado a " &
            integer'image(fmt_gap3));
      ask(32, 0, 16#0A#, x"0000", "32/0/0A (el decimo)", fillv => 16#E5#);
      wprot <= true;
      wait for 1 ms;
      fmt(33, 0, 9, 16#C1#, 16#52#, 16#E5#, x"0002", "FORMAT protegido: NW");
      wprot <= false;
      wait for 1 ms;
      check(fmt_bad = 0 and fmt_ok = 3, "pistas bien grabadas: " & integer'image(fmt_ok) & ", mal: " &
            integer'image(fmt_bad));

      -- con jitter alto y el disco un 2 % rapido
      spd <= 2;
      jit <= 25;
      ask(21, 1, 16#C9#, x"0000", "21/1/C9 (2 % rapido, jitter 25 %)");
      spd <= -2;
      ask(22, 0, 16#C1#, x"0000", "22/0/C1 (2 % lento)");
      spd <= 0;
      jit <= 10;

      -- cambio de disquete con el motor girando: el buffer no puede servir el disco viejo
      ask(23, 0, 16#C2#, x"0000", "23/0/C2 (disquete 0)");
      disk_in <= false;
      wait for 300 ms;
      ask(23, 0, 16#C3#, x"0001", "sin disquete: MA", maxt => 5 sec);
      variant <= 1;
      disk_in <= true;
      wait for 400 ms;
      ask(23, 0, 16#C2#, x"0000", "23/0/C2 del disquete NUEVO (no del buffer)", want_v => 1);
      check(chg_n = '1', "DSKCHG borrada tras el cambio");

      -- el CPC para el motor; otro disquete; lo enciende: nada del buffer anterior
      motor <= '0';
      wait for 100 ms;
      check(motor_n = '1' and sel_n = '1', "motor del CPC parado: mecanica parada");
      variant <= 2;
      wait for 100 ms;
      motor <= '1';
      wait for 1200 ms;
      ask(23, 0, 16#C4#, x"0000", "tras parar el motor y cambiar: 23/0/C4 del disquete 2", want_v => 2);

      -- apagar la unidad con una peticion en vuelo: responde igual (con error)
      variant <= 0;
      disk_in <= false;
      pcn  <= x"18";
      rc <= x"18"; rh <= x"00"; rr <= x"C1"; op <= "00";
      wait until rising_edge(clk);
      req <= not req;
      wait for 50 ms;
      enable <= '0';
      wait for 1 ms;
      check(done = req and err = x"0001", "unidad apagada con peticion en vuelo: responde (" & to_hstring(err) & ")");
      enable <= '1';
      disk_in <= true;
      wait for 1300 ms;

      check(merr = '0', "sin error de la mecanica");
      motor <= '0';
      wait for 10 ms;
      report "stat: peticiones " & integer'image(to_integer(unsigned(stat(255 downto 240)))) &
             ", errores " & integer'image(to_integer(unsigned(stat(239 downto 224)))) &
             ", ID " & integer'image(to_integer(unsigned(stat(207 downto 192)))) &
             ", datos " & integer'image(to_integer(unsigned(stat(191 downto 176)))) &
             ", CRC mal " & integer'image(to_integer(unsigned(stat(175 downto 160)))) &
             ", recalibrados " & integer'image(to_integer(unsigned(stat(159 downto 144))));
      if errors = 0 then
         report "PASS";
      else
         report "FAILED: " & integer'image(errors) severity failure;
      end if;
      done_sim <= true;
      wait;
   end process p_main;

end architecture sim;
