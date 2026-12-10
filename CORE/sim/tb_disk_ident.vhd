---------------------------------------------------------------------------------------------------
-- Banco de pruebas de disk_ident (M5018). Reproduce, con senales escritas a mano, las situaciones
-- que fallaron en hardware con M5014..M5017 y comprueba que ahora salen bien.
--   uso: wsl -d Ubuntu -- bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/run_sim.sh
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity tb_disk_ident is
end tb_disk_ident;

architecture sim of tb_disk_ident is
   signal clk      : std_logic := '0';
   signal rst      : std_logic := '0';
   signal phys_on  : std_logic := '0';
   signal ready    : std_logic := '0';
   signal disk_in  : std_logic := '0';
   signal dskchg   : std_logic := '1';
   signal evt_cold : std_logic;
   signal evt_hot  : std_logic;

   signal n_cold   : integer := 0;
   signal n_hot    : integer := 0;
   signal done     : boolean := false;

   procedure tick(n : integer) is
   begin
      for i in 1 to n loop
         wait until rising_edge(clk);
      end loop;
   end procedure;
begin

   clk <= not clk after 5 ns when not done else clk;

   dut : entity work.disk_ident
      port map (clk_i => clk, rst_i => rst, phys_on_i => phys_on, ready_i => ready,
                disk_in_i => disk_in, dskchg_i => dskchg,
                evt_cold_o => evt_cold, evt_hot_o => evt_hot);

   count : process (clk)
   begin
      if rising_edge(clk) then
         if evt_cold = '1' then n_cold <= n_cold + 1; end if;
         if evt_hot  = '1' then n_hot  <= n_hot  + 1; end if;
      end if;
   end process;

   test : process
      variable c0, h0 : integer;

      -- arranque en frio completo: motor on, ready sube, disk_in sube
      procedure spin_up(chg : std_logic) is
      begin
         dskchg <= chg;
         phys_on <= '1';
         tick(20);
         disk_in <= '1';
         tick(20);
         ready <= '1';
         tick(20);
      end procedure;

      procedure spin_down is
      begin
         ready <= '0'; phys_on <= '0'; disk_in <= '0';
         tick(20);
      end procedure;

      -- una busqueda: ready baja y vuelve a subir
      procedure seek is
      begin
         ready <= '0'; tick(30); ready <= '1'; tick(20);
      end procedure;
   begin
      tick(10);

      ------------------------------------------------------------------------------
      report "T1: arranque en frio con /DSKCHG=1 (sin cambio) -> ningun evento";
      c0 := n_cold; h0 := n_hot;
      spin_up('1');
      assert n_cold = c0 report "T1: evento frio espurio" severity failure;
      assert n_hot  = h0 report "T1: evento caliente espurio" severity failure;

      ------------------------------------------------------------------------------
      report "T2: busquedas con la mecanica girando y /DSKCHG=1 -> ningun evento";
      for i in 1 to 5 loop seek; end loop;
      assert n_cold = c0 and n_hot = h0 report "T2: eventos espurios en busquedas" severity failure;

      ------------------------------------------------------------------------------
      report "T3: /DSKCHG BAJA A NIVEL BAJO PARA SIEMPRE (el fallo de M5014..M5017) y hay busquedas";
      report "    -> NO debe haber ningun evento: ya no se mira la linea con la mecanica girando";
      dskchg <= '0';
      tick(20);
      for i in 1 to 10 loop seek; end loop;
      assert n_cold = c0 and n_hot = h0 report "T3: la linea baja genero eventos con la mecanica girando" severity failure;

      ------------------------------------------------------------------------------
      report "T4: cambio EN CALIENTE: se saca el disquete (disk_in 1->0) y se mete otro (0->1)";
      disk_in <= '0'; tick(20);
      assert n_hot = h0 + 1 report "T4: no se detecto la retirada" severity failure;
      disk_in <= '1'; tick(20);
      assert n_hot = h0 + 2 report "T4: no se detecto la insercion" severity failure;

      ------------------------------------------------------------------------------
      report "T5: cambio durante una busqueda (ready=0) -> pendiente, se emite al volver ready";
      h0 := n_hot;
      ready <= '0'; tick(5);
      disk_in <= '0'; tick(5);
      assert n_hot = h0 report "T5: emitido con la mecanica ocupada" severity failure;
      disk_in <= '1'; tick(5);
      ready <= '1'; tick(5);
      assert n_hot = h0 + 1 report "T5: el cambio se perdio durante la busqueda" severity failure;

      ------------------------------------------------------------------------------
      report "T6: la mecanica se para y arranca con /DSKCHG=0 (cambio en frio) -> evento frio";
      spin_down;
      c0 := n_cold; h0 := n_hot;
      spin_up('0');
      assert n_cold = c0 + 1 report "T6: no se detecto el cambio en frio" severity failure;
      assert n_hot  = h0     report "T6: el arranque genero ademas un evento caliente" severity failure;

      ------------------------------------------------------------------------------
      report "T7: tras el evento frio, mas busquedas con la linea todavia baja -> ningun evento mas";
      c0 := n_cold; h0 := n_hot;
      for i in 1 to 10 loop seek; end loop;
      assert n_cold = c0 and n_hot = h0 report "T7: la linea baja volvio a disparar" severity failure;

      ------------------------------------------------------------------------------
      report "T8: nuevo arranque en frio con la linea ya a 1 -> sin evento";
      spin_down;
      c0 := n_cold;
      spin_up('1');
      assert n_cold = c0 report "T8: evento frio espurio" severity failure;

      ------------------------------------------------------------------------------
      report "T9: reset -> el siguiente arranque vuelve a muestrear";
      rst <= '1'; tick(3); rst <= '0'; tick(3);
      ready <= '0'; tick(3);
      dskchg <= '0';
      c0 := n_cold;
      ready <= '1'; tick(5);
      assert n_cold = c0 + 1 report "T9: tras el reset no se muestreo /DSKCHG" severity failure;

      report "disk_ident: TODAS LAS PRUEBAS OK" severity note;
      done <= true;
      wait;
   end process;
end architecture sim;
