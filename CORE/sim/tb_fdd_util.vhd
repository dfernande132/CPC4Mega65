----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: banco de pruebas de las utilidades del menu (fdd_util dentro de cpc_fdd)
-- contra drive_model: COPY de una imagen .DSK y de una EDSK desde el buffer de montaje, FORMAT,
-- imagen invalida y disquete protegido. Lo grabado se relee por el camino del u765.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.drive_model_pkg.all;

entity tb_fdd_util is
end entity tb_fdd_util;

architecture sim of tb_fdd_util is

   constant C_HZ   : natural := 16_000_000;
   constant C_CLK  : time := 1 sec / C_HZ;

   signal clk      : std_logic := '0';
   signal rst      : std_logic := '1';
   signal done_sim : boolean := false;

   signal motor    : std_logic := '0';
   signal req      : std_logic := '0';
   signal op       : std_logic_vector(1 downto 0) := "00";
   signal rc, rh, rr : std_logic_vector(7 downto 0) := x"00";
   signal pcn      : std_logic_vector(7 downto 0) := x"00";
   signal done     : std_logic;
   signal err      : std_logic_vector(15 downto 0);
   signal deleted  : std_logic;
   signal addr     : std_logic_vector(8 downto 0) := (others => '0');
   signal q        : std_logic_vector(7 downto 0);
   signal ready, wp : std_logic;

   signal u_fmt, u_copy : std_logic := '0';
   signal u_active, u_done, u_refused, u_nodisk, u_bad, u_wrote : std_logic;
   signal b_addr   : std_logic_vector(17 downto 0);
   signal b_q      : std_logic_vector(7 downto 0) := (others => '0');

   type t_mem is array (0 to 65535) of natural range 0 to 255;
   signal mem      : t_mem := (others => 0);

   signal sel_n, motor_n, step_n, dir, side1_n, wdata_n, wgate_n : std_logic;
   signal trk0_n, index_n, chg_n, rdata_n, wprot_n : std_logic;
   signal wprot    : boolean := false;
   signal head     : integer;
   signal wr_ok, wr_bad, fmt_ok, fmt_bad, fmt_gap3, fmt_nsec, fmt_fill, steps : natural;
   signal wr_last_del : boolean;

   signal errors   : natural := 0;
   signal ref_seen : std_logic := '0';    -- refused al terminar (cae al desmarcar la opcion)

   -- los datos de la imagen: pista t, R, byte i (v = imagen)
   function ipat(t, r, i, v : natural) return natural is
   begin
      return (11 * t + 3 * r + i + 101 * v) mod 256;
   end function ipat;

   constant C_ORDER : t_bytes(0 to 8) := (16#C1#, 16#C6#, 16#C2#, 16#C7#, 16#C3#, 16#C8#,
                                          16#C4#, 16#C9#, 16#C5#);
begin

   clk <= not clk after C_CLK / 2 when not done_sim;

   -- el buffer de montaje: puerto de lectura registrado
   p_buf : process (clk)
   begin
      if rising_edge(clk) then
         if unsigned(b_addr) < 65536 then
            b_q <= std_logic_vector(to_unsigned(mem(to_integer(unsigned(b_addr))), 8));
         else
            b_q <= x"00";
         end if;
      end if;
   end process p_buf;

   i_dut : entity work.cpc_fdd
      generic map (
         G_CLK_HZ     => C_HZ,
         G_FMT_TRACKS => 2
      )
      port map (
         clk_i        => clk,
         rst_i        => rst,
         enable_i     => '1',
         cpc_motor_i  => motor,
         ph_req_i     => req,
         ph_op_i      => op,
         ph_c_i       => rc,
         ph_h_i       => rh,
         ph_r_i       => rr,
         ph_n_i       => x"02",
         ph_side_i    => '0',
         ph_pcn_i     => pcn,
         ph_done_o    => done,
         ph_err_o     => err,
         ph_deleted_o => deleted,
         ph_id_o      => open,
         ph_addr_i    => addr,
         ph_q_o       => q,
         ph_del_i     => '0',
         ph_we_i      => '0',
         ph_wd_i      => x"00",
         ready_o      => ready,
         util_fmt_i   => u_fmt,
         util_copy_i  => u_copy,
         util_active_o  => u_active,
         util_done_o    => u_done,
         util_refused_o => u_refused,
         util_nodisk_o  => u_nodisk,
         util_bad_o     => u_bad,
         util_wrote_o   => u_wrote,
         buf_addr_o   => b_addr,
         buf_q_i      => b_q,
         wp_o         => wp,
         spin_o       => open,
         busy_o       => open,
         error_o      => open,
         stat_o       => open,
         f_density_o  => open,
         f_motora_o   => motor_n,
         f_motorb_o   => open,
         f_selecta_o  => sel_n,
         f_selectb_o  => open,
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
         wprot => wprot, done_sim => done_sim, head_o => head,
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

      procedure put(a : natural; s : string) is
      begin
         for i in s'range loop
            mem(a + i - s'low) <= character'pos(s(i));
         end loop;
      end procedure put;

      procedure clear_mem is
      begin
         mem <= (others => 0);
         wait for 0 ns;
      end procedure clear_mem;

      -- una imagen: .DSK (edsk = false) o EDSK. ntr pistas de una cara, 9 sectores C1..C9 en el
      -- orden fisico del CPC. EDSK: la pista 1 vacia, en la 0 el C4 borrado y el C7 sin datos.
      procedure make_image(edsk : boolean; ntr : natural; v : natural) is
         variable o, d : natural;
      begin
         clear_mem;
         if edsk then
            put(0, "EXTENDED CPC DSK File" & CR & LF & "Disk-Info" & CR & LF);
         else
            put(0, "MV - CPCEMU Disk-File" & CR & LF & "Disk-Info" & CR & LF);
            mem(16#32#) <= 0;
            mem(16#33#) <= 16#13#;                  -- 0x1300 = 256 + 9 x 512
         end if;
         mem(16#30#) <= ntr;
         mem(16#31#) <= 1;
         o := 256;
         for t in 0 to ntr - 1 loop
            if edsk then
               if t = 1 then
                  mem(16#34# + t) <= 0;
               else
                  mem(16#34# + t) <= 16#13#;
               end if;
            end if;
            if not (edsk and t = 1) then
               put(o, "Track-Info" & CR & LF);
               mem(o + 16#10#) <= t;
               mem(o + 16#11#) <= 0;
               mem(o + 16#14#) <= 2;
               mem(o + 16#15#) <= 9;
               mem(o + 16#16#) <= 16#52#;
               mem(o + 16#17#) <= 16#E5#;
               d := o + 256;
               for k in 0 to 8 loop
                  mem(o + 16#18# + 8 * k)     <= t;
                  mem(o + 16#18# + 8 * k + 1) <= 0;
                  mem(o + 16#18# + 8 * k + 2) <= C_ORDER(k);
                  mem(o + 16#18# + 8 * k + 3) <= 2;
                  if edsk then
                     mem(o + 16#18# + 8 * k + 6) <= 0;
                     mem(o + 16#18# + 8 * k + 7) <= 2;   -- 512
                     if t = 0 and C_ORDER(k) = 16#C4# then
                        mem(o + 16#18# + 8 * k + 5) <= 16#40#;   -- ST2 CM: borrado
                     end if;
                     if t = 0 and C_ORDER(k) = 16#C7# then
                        mem(o + 16#18# + 8 * k + 4) <= 16#01#;   -- ST1 MA
                        mem(o + 16#18# + 8 * k + 5) <= 16#01#;   -- ST2 MD: sin datos
                     end if;
                  end if;
                  for i in 0 to 511 loop
                     mem(d + i) <= ipat(t, C_ORDER(k), i, v);
                  end loop;
                  d := d + 512;
               end loop;
               o := o + 16#1300#;
            end if;
         end loop;
         wait for 0 ns;
      end procedure make_image;

      procedure run_util(fmt : boolean; what : string; maxt : time := 30 sec) is
         variable v_t : time := now;
      begin
         if fmt then
            u_fmt <= '1';
         else
            u_copy <= '1';
         end if;
         wait until u_done = '1' for maxt;
         check(u_done = '1', what & ": termina en " & integer'image((now - v_t) / 1 ms) & " ms" &
               " (rechazada " & std_logic'image(u_refused) & ", sin disco " &
               std_logic'image(u_nodisk) & ", fallos " & std_logic'image(u_bad) &
               ", grabo " & std_logic'image(u_wrote) & ")");
         ref_seen <= u_refused;
         wait for 1 ms;
         u_fmt  <= '0';
         u_copy <= '0';
         wait for 1 ms;
         check(u_done = '0' and u_active = '0', what & ": opcion desmarcada, utilidad libre");
      end procedure run_util;

      -- leer un sector por el camino del u765 y comprobar los datos
      procedure ask(c, r : natural; want : std_logic_vector(15 downto 0); what : string;
                    v : integer := -1; fillv : integer := -1; want_del : std_logic := '0') is
         variable v_t   : time;
         variable v_bad : natural := 0;
         variable v_exp : natural;
      begin
         pcn <= std_logic_vector(to_unsigned(c, 8));
         op  <= "00";
         rc  <= std_logic_vector(to_unsigned(c, 8));
         rh  <= x"00";
         rr  <= std_logic_vector(to_unsigned(r, 8));
         wait until rising_edge(clk);
         req <= not req;
         v_t := now;
         wait until rising_edge(clk);
         while done /= req and now - v_t < 5 sec loop
            wait until rising_edge(clk);
         end loop;
         check(done = req and err = want and deleted = want_del, what & ": estado " &
               to_hstring(err) & " borrado " & std_logic'image(deleted));
         if want = x"0000" and err = want then
            for i in 0 to 512 loop
               if i <= 511 then
                  addr <= std_logic_vector(to_unsigned(i, 9));
               end if;
               wait until rising_edge(clk);
               if i > 0 then
                  if fillv >= 0 then
                     v_exp := fillv;
                  else
                     v_exp := ipat(c, r, i - 1, v);
                  end if;
                  if to_integer(unsigned(q)) /= v_exp then
                     v_bad := v_bad + 1;
                  end if;
               end if;
            end loop;
            check(v_bad = 0, what & ": datos (" & integer'image(v_bad) & " mal)");
         end if;
      end procedure ask;

   begin
      wait for 1 us;
      rst <= '0';
      wait for 1 ms;

      -- COPY de un .DSK de 3 pistas (sin el motor del CPC: la utilidad enciende la mecanica)
      make_image(false, 3, 1);
      run_util(false, "COPY .DSK de 3 pistas");
      check(u_refused = '0' and u_bad = '0' and u_wrote = '1', "COPY .DSK: sin fallos");
      check(fmt_ok = 3 and fmt_bad = 0 and fmt_nsec = 9 and fmt_gap3 = 16#52# and fmt_fill = 16#E5#,
            "COPY .DSK: 3 pistas formateadas (" & integer'image(fmt_ok) & ")");
      check(wr_ok = 27 and wr_bad = 0, "COPY .DSK: 27 sectores grabados (" & integer'image(wr_ok) &
            " bien, " & integer'image(wr_bad) & " mal)");
      motor <= '1';
      wait for 1200 ms;
      ask(0, 16#C1#, x"0000", "releer 0/C1", v => 1);
      ask(2, 16#C9#, x"0000", "releer 2/C9", v => 1);
      ask(1, 16#C5#, x"0000", "releer 1/C5", v => 1);
      motor <= '0';
      wait for 10 ms;

      -- COPY de una EDSK: la pista 1 vacia, un sector borrado, uno sin datos
      make_image(true, 3, 2);
      run_util(false, "COPY EDSK de 3 pistas (la 1 vacia)");
      check(u_refused = '0' and u_bad = '0', "COPY EDSK: sin fallos");
      check(fmt_ok = 5, "COPY EDSK: 2 pistas mas formateadas (" & integer'image(fmt_ok) & ")");
      check(wr_ok = 27 + 17, "COPY EDSK: 17 sectores mas grabados, el C7 sin datos no (" &
            integer'image(wr_ok) & ")");
      motor <= '1';
      wait for 1200 ms;
      ask(0, 16#C4#, x"0000", "releer 0/C4: borrado", v => 2, want_del => '1');
      ask(0, 16#C2#, x"0000", "releer 0/C2", v => 2);
      ask(2, 16#C3#, x"0000", "releer 2/C3", v => 2);
      ask(1, 16#C5#, x"0000", "la pista 1 se dejo como estaba (la del .DSK)", v => 1);
      motor <= '0';
      wait for 10 ms;

      -- imagen invalida: se rechaza sin tocar el disquete
      clear_mem;
      put(0, "NO ES UN DSK");
      run_util(false, "COPY de algo que no es una imagen");
      check(ref_seen = '1' and fmt_ok = 5 and wr_ok = 44, "rechazada sin grabar nada");

      -- FORMAT (2 pistas en el banco)
      run_util(true, "FORMAT");
      check(u_refused = '0' and u_bad = '0' and u_wrote = '1' and fmt_ok = 7 and fmt_nsec = 9 and
            fmt_gap3 = 16#52# and fmt_fill = 16#E5#, "FORMAT: 2 pistas DATA (" &
            integer'image(fmt_ok) & ")");
      motor <= '1';
      wait for 1200 ms;
      ask(1, 16#C3#, x"0000", "tras FORMAT, 1/C3 = E5", fillv => 16#E5#);
      check(ready = '1', "el u765 ve la unidad lista tras la utilidad");
      motor <= '0';
      wait for 10 ms;

      -- protegido
      wprot <= true;
      run_util(true, "FORMAT protegido");
      check(ref_seen = '1' and fmt_ok = 7, "FORMAT protegido: rechazado, nada grabado");
      wprot <= false;

      if errors = 0 then
         report "PASS";
      else
         report "FAILED: " & integer'image(errors) severity failure;
      end if;
      done_sim <= true;
      wait;
   end process p_main;

end architecture sim;
