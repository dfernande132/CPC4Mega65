---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: pruebas DIRIGIDAS de req_mask (la mascara de peticiones) con un secuenciador
-- falso que se puede configurar para portarse mal. tb_live comprueba el sistema entero con piezas
-- reales; este comprueba los caminos de error de la mascara que alli no se alcanzan:
--   M1 peticion normal                       M2 peticion PERDIDA (el secuenciador no la acusa)
--   M3 secuenciador muerto: tope de 3,5 s    M4 mecanica parada: la peticion espera
--   M5 el fallo de una pista se olvida al cambiar el disquete
-- y vigila el invariante de seguridad: una peticion liberada no se retira antes del acuse.
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_mask is
end tb_mask;

architecture sim of tb_mask is
   constant CLK_HZ : natural := 1_000_000;
   constant CYC_MS : natural := CLK_HZ / 1000;

   signal clk    : std_logic := '0';
   signal finish : boolean := false;

   signal u_rd, u_wr   : std_logic_vector(1 downto 0) := "00";
   signal u_lba        : std_logic_vector(31 downto 0) := (others => '0');
   signal msk_rd, msk_wr : std_logic_vector(1 downto 0);
   signal live_run     : std_logic := '1';
   signal lz_rdy       : std_logic := '1';
   signal lz_done, lz_acc : std_logic := '0';
   signal fmt_op       : std_logic := '0';
   signal ready        : std_logic := '1';
   signal ready_seq    : integer := 0;
   signal ok_map       : std_logic_vector(39 downto 0) := (others => '0');
   signal swap_evt     : std_logic := '0';
   signal lz_req       : std_logic;
   signal lz_trk       : std_logic_vector(6 downto 0);
   signal lz_cur       : natural range 0 to 39;
   signal mk_req, mk_busy, mk_idle : std_logic;
   signal mk_code      : std_logic_vector(2 downto 0);
   signal t_trkchg, t_maskms, t_maskmx, t_lbabad, t_lzreq, t_lzfail, t_lzmax : unsigned(15 downto 0);

   -- el secuenciador falso: 0 normal, 1 pierde la primera peticion, 2 muerto
   signal fake_mode    : integer := 0;
   signal okclr_seq    : integer := 0;       -- el guion lo incrementa: vaciar ok_map
   signal fake_arm     : integer := 0;       -- el guion lo incrementa: perder la proxima peticion
   signal fake_lost    : integer := 0;       -- cuantas peticiones ha perdido (solo lo escribe fake)
   signal sh_ack       : std_logic := '0';
   signal errors       : integer := 0;
   signal watch_err    : integer := 0;
   signal reads_seen   : integer := 0;       -- lecturas de pista realmente hechas

   function lba_data(t : natural) return natural is
   begin
      return (256 + t * 4864 + 256) / 512;
   end function;
   function lba_info(t : natural) return natural is
   begin
      return (256 + t * 4864) / 512;
   end function;
begin

   clk <= not clk after 500 ns when not finish else clk;

   dut : entity work.req_mask
      generic map (G_CLK_HZ => CLK_HZ)
      port map (
         clk_main_i => clk, reset_hard_i => '0',
         u765_sd_rd => u_rd, u765_sd_wr => u_wr, u765_sd_lba => u_lba,
         floppy_tgt_b_i => '0', fdc_dly_i => "00",
         live_run => live_run, floppy_lz_rdy => lz_rdy, floppy_lz_done => lz_done,
         floppy_lz_acc => lz_acc,
         floppy_fmt_enable_i => fmt_op, floppy_ready => ready, ok_map => ok_map,
         swap_evt_i => swap_evt,
         msk_sd_rd_o => msk_rd, msk_sd_wr_o => msk_wr,
         lz_req_o => lz_req, lz_trk_o => lz_trk, lz_cur_o => lz_cur,
         req_o => mk_req, state_o => mk_code, busy_o => mk_busy, idle_o => mk_idle,
         tlm_trkchg_o => t_trkchg, tlm_maskms_o => t_maskms, tlm_maskmx_o => t_maskmx,
         tlm_lbabad_o => t_lbabad, tlm_lzreq_o => t_lzreq, tlm_lzfail_o => t_lzfail,
         tlm_lzmax_o => t_lzmax);

   ------------------------------------------------------------------ secuenciador falso
   fake : process (clk)
      type t_st is (F_IDLE, F_BUSY_LOST, F_READING);
      variable st  : t_st := F_IDLE;
      variable cnt : natural := 0;
      variable trk : integer := 0;
      variable arm_seen : integer := 0;
      variable okclr_seen : integer := 0;
   begin
      if rising_edge(clk) then
         lz_done <= '0';
         lz_acc  <= '0';
         if okclr_seq /= okclr_seen then
            okclr_seen := okclr_seq;
            ok_map <= (others => '0');
         end if;
         case st is
            when F_IDLE =>
               if fake_mode = 2 then
                  lz_rdy <= '0';                      -- muerto
               else
                  lz_rdy <= '1';
                  if lz_req = '1' then
                     if fake_mode = 1 and fake_arm /= arm_seen then
                        -- ignora la peticion y queda ocupado 20 ms (arrancaba un baile)
                        arm_seen := fake_arm;
                        fake_lost <= fake_lost + 1;
                        lz_rdy <= '0'; cnt := 0; st := F_BUSY_LOST;
                     else
                        lz_acc <= '1';
                        trk := to_integer(unsigned(lz_trk));
                        lz_rdy <= '0'; cnt := 0; st := F_READING;
                     end if;
                  end if;
               end if;
            when F_BUSY_LOST =>
               cnt := cnt + 1;
               if cnt = 20 * CYC_MS then st := F_IDLE; end if;
            when F_READING =>
               cnt := cnt + 1;
               if cnt = 100 * CYC_MS then
                  ok_map(trk) <= '1';
                  lz_done <= '1';
                  reads_seen <= reads_seen + 1;
                  st := F_IDLE;
               end if;
         end case;
      end if;
   end process fake;

   -- la mecanica "arranca": ready baja y vuelve a subir 500 ms despues
   ready_drv : process
      variable seen : integer := 0;
   begin
      wait until rising_edge(clk);
      if ready_seq /= seen then
         seen := ready_seq;
         ready <= '0';
         for i in 1 to 500 * CYC_MS loop wait until rising_edge(clk); end loop;
         ready <= '1';
      end if;
   end process ready_drv;

   ------------------------------------------------------------------ Shell
   shell : process (clk)
      variable cnt : natural := 0;
   begin
      if rising_edge(clk) then
         if (msk_rd(0) or msk_wr(0)) = '1' and sh_ack = '0' then
            cnt := cnt + 1;
            if cnt = 100 then sh_ack <= '1'; cnt := 0; end if;
         elsif sh_ack = '1' then
            cnt := cnt + 1;
            if cnt = 100 then sh_ack <= '0'; cnt := 0; end if;
         else
            cnt := 0;
         end if;
      end if;
   end process shell;

   ------------------------------------------------------------------ invariante
   watch : process (clk)
      variable prev : std_logic := '0';
   begin
      if rising_edge(clk) then
         if prev = '1' and (msk_rd(0) or msk_wr(0)) = '0' and (u_rd(0) or u_wr(0)) = '1' and sh_ack = '0' then
            report "VIGILANCIA: peticion liberada y retirada antes del acuse" severity error;
            watch_err <= watch_err + 1;
         end if;
         prev := msk_rd(0) or msk_wr(0);
      end if;
   end process watch;

   ------------------------------------------------------------------ guion
   script : process
      procedure tick(n : natural) is
      begin
         for i in 1 to n loop wait until rising_edge(clk); end loop;
      end procedure;
      procedure wait_s(s : real) is
      begin
         tick(natural(s * real(CLK_HZ)));
      end procedure;
      procedure req(lba : natural; variable took : out time) is
         variable t0 : time;
      begin
         t0 := now;
         u_lba <= std_logic_vector(to_unsigned(lba, 32));
         u_rd(0) <= '1';
         wait until sh_ack = '1' for 8 sec;
         if sh_ack /= '1' then
            report "ERROR: la peticion LBA " & integer'image(lba) & " no termino en 8 s" severity error;
            errors <= errors + 1;
         end if;
         u_rd <= "00";
         wait until sh_ack = '0' for 1 sec;
         tick(50);
         took := now - t0;
      end procedure;
      procedure expect(cond : boolean; msg : string) is
      begin
         if not cond then
            report "FALLO: " & msg severity error;
            errors <= errors + 1;
         end if;
      end procedure;
      variable took : time;
      variable r0   : integer;
   begin
      tick(20);

      report "M1 peticion normal de una pista sin cargar";
      r0 := reads_seen;
      req(lba_data(3), took);
      report "    tardo " & time'image(took);
      expect(reads_seen = r0 + 1, "M1: no se leyo la pista");
      expect(ok_map(3) = '1', "M1: pista 3 no cargada");
      expect(took > 90 ms and took < 400 ms, "M1: tiempo fuera de rango");

      report "M2 PETICION PERDIDA: el secuenciador no la acusa y se ocupa 20 ms";
      fake_mode <= 1; fake_arm <= fake_arm + 1; tick(5);
      r0 := reads_seen;
      req(lba_data(5), took);
      report "    tardo " & time'image(took);
      expect(fake_lost = 1, "M2: el secuenciador falso no llego a perder la peticion");
      expect(reads_seen = r0 + 1, "M2: la pista no se leyo tras reintentar");
      expect(ok_map(5) = '1', "M2: pista 5 no cargada");
      expect(took < 1 sec, "M2: la recuperacion tardo mas de 1 s");

      report "M3 secuenciador MUERTO: la mascara suelta a los 3,5 s";
      fake_mode <= 2; wait_s(0.1);
      r0 := reads_seen;
      req(lba_data(6), took);
      report "    tardo " & time'image(took);
      expect(took > 3300 ms and took < 3800 ms, "M3: el tope no es de ~3,5 s");
      expect(ok_map(6) = '0', "M3: marco como cargada una pista que no se leyo");
      expect(t_lzfail > 0, "M3: no se contó el fallo");

      report "M4 mecanica parada (ready=0 durante 500 ms): una pista YA cargada espera";
      fake_mode <= 0; wait_s(0.2);
      r0 := reads_seen;
      ready_seq <= ready_seq + 1; tick(5);
      req(lba_info(3), took);
      report "    tardo " & time'image(took);
      expect(took > 480 ms and took < 800 ms, "M4: la peticion no esperó a que la mecanica estuviera lista");
      expect(reads_seen = r0, "M4: leyo una pista que ya estaba cargada");
      wait_s(0.2);

      report "M5 el fallo de la pista 6 se olvida al cambiar el disquete";
      -- sin swap: la pista 6 esta marcada como fallida y la mascara NO la reintenta
      r0 := reads_seen;
      req(lba_data(6), took);
      expect(reads_seen = r0, "M5: reintento una pista fallida sin que cambiara nada (bucle de lecturas)");
      swap_evt <= '1'; tick(2); swap_evt <= '0'; tick(5);
      okclr_seq <= okclr_seq + 1; tick(5);
      r0 := reads_seen;
      req(lba_data(6), took);
      expect(reads_seen = r0 + 1, "M5: tras cambiar el disquete no se reintento la pista 6");
      expect(ok_map(6) = '1', "M5: pista 6 no cargada tras el cambio");

      tick(5);      -- deja que los contadores de errores (senales) se actualicen antes de resumir
      report "errores: " & integer'image(errors + watch_err);
      if errors + watch_err = 0 then
         report "tb_mask: TODAS LAS PRUEBAS OK" severity note;
      else
         report "tb_mask: HAY FALLOS" severity failure;
      end if;
      finish <= true;
      wait;
   end process script;

end architecture sim;
