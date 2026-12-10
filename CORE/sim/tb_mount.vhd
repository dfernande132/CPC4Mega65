---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: pruebas dirigidas de mount_ctrl contra el modelo del u765 (u765_model.vhd).
--
-- Reproduce el bloqueo que costo tres builds (M5013..M5016): un MONTAJE que llega con algo en
-- vuelo en el u765 -un escaneo de montaje, una lectura de Track-Info o un comando del CPC- deja
-- i_scan_lock o tinfo_lock a 1 para siempre (u765.sv:429-441: el montaje reinicia las maquinas de
-- estado pero solo `reset` suelta los cerrojos) y la imagen no vuelve a estar lista.
--
-- El Shell es LENTO a proposito (3 ms por bloque) para que siempre haya algo en vuelo cuando se
-- pide el montaje. Si mount_ctrl dejara de esperar al reposo del u765, estas pruebas fallan.
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_mount is
end tb_mount;

architecture sim of tb_mount is
   constant CLK_HZ : natural := 1_000_000;
   constant CYC_MS : natural := CLK_HZ / 1000;

   signal clk    : std_logic := '0';
   signal finish : boolean := false;

   signal first_rdy, fmt_op, swap_evt, motor : std_logic := '0';
   signal mc_flush, mc_remount, mnt_req : std_logic;
   signal u_rd, u_wr : std_logic_vector(1 downto 0);
   signal u_lba : std_logic_vector(31 downto 0);
   signal u_dbg : std_logic_vector(15 downto 0);
   signal sh_ack : std_logic := '0';
   signal cmd_seq, cmd_trk : integer := 0;
   signal cmd_done, cmd_fail : integer;
   signal remounts, flushes : integer := 0;
   signal errors : integer := 0;
begin

   clk <= not clk after 500 ns when not finish else clk;

   mc : entity work.mount_ctrl
      generic map (G_REMOUNT_CYC => 63)
      port map (
         clk_i => clk, live_i => '1', lz_first_i => '0', first_rdy_i => first_rdy,
         fmt_op_i => fmt_op, wb_act_i => '0', swap_evt_i => swap_evt, motor_i => motor,
         u765_slock_i => u_dbg(2), u765_tlock_i => u_dbg(3), u765_idle_i => u_dbg(4),
         flush_o => mc_flush, remount_o => mc_remount, mnt_req_o => mnt_req);

   u : entity work.u765_model
      port map (
         clk_i => clk, mounted_i => mc_remount, flush_i => mc_flush, ack_i => sh_ack,
         sd_rd_o => u_rd, sd_wr_o => u_wr, sd_lba_o => u_lba,
         cmd_seq_i => cmd_seq, cmd_trk_i => cmd_trk, cmd_wr_i => '0',
         cmd_done_o => cmd_done, cmd_fail_o => cmd_fail, dbg_o => u_dbg);

   -- Shell lento: 3 ms por bloque
   shell : process (clk)
      variable cnt : natural := 0;
   begin
      if rising_edge(clk) then
         if (u_rd(0) or u_wr(0)) = '1' and sh_ack = '0' then
            cnt := cnt + 1;
            if cnt = 3 * CYC_MS then sh_ack <= '1'; cnt := 0; end if;
         elsif sh_ack = '1' then
            cnt := cnt + 1;
            if cnt = 50 then sh_ack <= '0'; cnt := 0; end if;
         else
            cnt := 0;
         end if;
      end if;
   end process shell;

   count : process (clk)
      variable rm_d : std_logic := '0';
   begin
      if rising_edge(clk) then
         if mc_remount = '1' and rm_d = '0' then remounts <= remounts + 1; end if;
         rm_d := mc_remount;
         if mc_flush = '1' then flushes <= flushes + 1; end if;
      end if;
   end process count;

   script : process
      procedure tick(n : natural) is
      begin
         for i in 1 to n loop wait until rising_edge(clk); end loop;
      end procedure;
      procedure wait_ms(n : natural) is
      begin
         tick(n * CYC_MS);
      end procedure;
      procedure expect(cond : boolean; msg : string) is
      begin
         if not cond then
            report "FALLO: " & msg severity error;
            errors <= errors + 1;
         end if;
      end procedure;
      procedure pulse(signal s : out std_logic) is
      begin
         s <= '1'; tick(2); s <= '0';
      end procedure;
      procedure cpc_cmd(t : integer) is
         variable d0, f0 : integer;
      begin
         d0 := cmd_done; f0 := cmd_fail;
         cmd_trk <= t; tick(2);
         cmd_seq <= cmd_seq + 1;
         wait until cmd_done /= d0 or cmd_fail /= f0 for 12 sec;
      end procedure;
      variable r0, d0, f0 : integer;
   begin
      tick(10);

      report "T1 MONTAJE con una lectura de Track-Info en vuelo (la recarga automatica del arranque)";
      -- un cambio de disquete invalida la cache: el u765 pide su Track-Info solo (tinfo_lock=1, 3 ms en vuelo)
      pulse(swap_evt);
      wait_ms(1);
      expect(u_dbg(3) = '1', "T1: se esperaba una lectura de Track-Info en vuelo");
      pulse(first_rdy);                              -- el modo live pide el montaje AHORA
      wait_ms(1500);
      expect(remounts = 1, "T1: debia haber UN montaje (hubo " & integer'image(remounts) & ")");
      expect(u_dbg(0) = '1', "T1: tras el montaje la imagen no esta lista (cerrojo atascado)");
      expect(u_dbg(2) = '0' and u_dbg(3) = '0', "T1: cerrojo del u765 a 1 (el bloqueo de M5015/M5016)");

      report "T2 MONTAJE (fin de formateo) con un comando del CPC en vuelo";
      r0 := remounts;
      cmd_trk <= 3; tick(2); cmd_seq <= cmd_seq + 1;   -- lanza un comando sin esperarlo
      wait_ms(4);
      fmt_op <= '1'; tick(3); fmt_op <= '0';             -- fin de un formateo => montaje pendiente
      wait_ms(2500);
      expect(remounts = r0 + 1, "T2: debia haber UN montaje (hubo " & integer'image(remounts - r0) & ")");
      expect(u_dbg(0) = '1', "T2: tras el montaje la imagen no esta lista");
      expect(u_dbg(2) = '0' and u_dbg(3) = '0', "T2: cerrojo a 1 tras un montaje con un comando en vuelo");
      f0 := cmd_fail;
      cpc_cmd(5);
      expect(cmd_fail = f0, "T2: el comando posterior no termino (u765 sin imagen lista)");

      report "T3 FLUSH con un comando en vuelo: se aplica solo, sin bloquear";
      r0 := remounts;
      cmd_trk <= 7; tick(2); cmd_seq <= cmd_seq + 1;
      wait_ms(5);
      pulse(swap_evt);                                   -- cambio de disquete => tinfo_flush
      wait_ms(2500);
      expect(remounts = r0, "T3: un cambio de disquete NO debe montar");
      expect(u_dbg(0) = '1' and u_dbg(2) = '0' and u_dbg(3) = '0', "T3: u765 atascado tras un flush con comando en vuelo");
      f0 := cmd_fail;
      cpc_cmd(9);
      expect(cmd_fail = f0, "T3: el comando posterior no termino");

      report "T4 DOS PETICIONES DE MONTAJE SEGUIDAS: no se montan encima una de otra";
      r0 := remounts;
      pulse(first_rdy); tick(5); pulse(first_rdy);
      wait_ms(1500);
      expect(u_dbg(0) = '1' and u_dbg(2) = '0' and u_dbg(3) = '0', "T4: u765 atascado tras dos peticiones de montaje");

      tick(5);      -- deja que los contadores de errores (senales) se actualicen antes de resumir
      report "errores: " & integer'image(errors);
      if errors = 0 then
         report "tb_mount: TODAS LAS PRUEBAS OK" severity note;
      else
         report "tb_mount: HAY FALLOS" severity failure;
      end if;
      finish <= true;
      wait;
   end process script;

end architecture sim;
