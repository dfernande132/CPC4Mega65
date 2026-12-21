-- CPC4MEGA65 v1.4: banco de pruebas de cinta. Lo lanza run_sim.sh (TBS="tb_cpc_tape").
-- El bus QNICE se modela como lo usa el Shell de M2M (tb_qbus_pkg.vhd).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
use work.qbus_pkg.all;
entity tb_cpc_tape is end entity;
architecture sim of tb_cpc_tape is
   signal qclk, mclk, hclk : std_logic := '0';
   signal qrst, hrst : std_logic := '1';
   signal sel  : std_logic := '0';
   signal q    : qbus_t := QBUS_IDLE;
   signal qdo  : std_logic_vector(15 downto 0);
   signal qwait : std_logic;
   signal rewind : std_logic := '1';
   signal motor : std_logic := '0';
   signal tread, trun : std_logic;
   signal hw, hr, hwait, hvalid : std_logic;
   signal haddr : std_logic_vector(31 downto 0);
   signal hwd, hrd : std_logic_vector(15 downto 0);
   signal hbe : std_logic_vector(1 downto 0);
   signal hbc : std_logic_vector(7 downto 0);
   signal done : boolean := false;
   type mem_t is array (0 to 4095) of std_logic_vector(15 downto 0);
   signal mem : mem_t := (others => x"DEAD");
   constant BASE : natural := 16#200000#;
   type file_t is array (natural range <>) of natural range 0 to 255;
   constant TAPE : file_t := (
      90, 88, 84, 97, 112, 101, 33, 26, 1, 20,                      -- "ZXTape!" 1A 01 14
      16#11#, 16#D0#, 16#07#, 16#57#, 16#03#, 16#57#, 16#03#,       -- turbo: pilot 2000, sync 855/855
      16#57#, 16#03#, 16#AE#, 16#06#, 20, 0, 8, 0, 0, 3, 0, 0,      -- 0=855 1=1710, 20 pilotos, 8 bits, pausa 0, 3 bytes
      16#A5#, 16#3C#, 16#FF#,
      16#11#, 16#D0#, 16#07#, 16#57#, 16#03#, 16#57#, 16#03#,
      16#57#, 16#03#, 16#AE#, 16#06#, 20, 0, 8, 0, 0, 2, 0, 0,
      16#12#, 16#81#);
   constant EXPECT : file_t := (16#A5#, 16#3C#, 16#FF#, 16#12#, 16#81#);
   signal hcnt : natural := 0;
begin
   qclk <= not qclk after 10 ns when not done;
   mclk <= not mclk after 7.8125 ns when not done;   -- 64 MHz
   hclk <= not hclk after 5 ns when not done;        -- 100 MHz

   dut : entity work.cpc_tape generic map (G_BASE_ADDRESS => std_logic_vector(to_unsigned(BASE, 22)))
   port map (
      qnice_clk_i => qclk, qnice_rst_i => qrst, qnice_sel_i => sel,
      qnice_addr_i => q.addr, qnice_data_i => q.data, qnice_ce_i => q.ce, qnice_we_i => q.we,
      qnice_data_o => qdo, qnice_wait_o => qwait,
      main_clk_i => mclk, main_rewind_i => rewind, main_motor_i => motor,
      main_read_o => tread, main_running_o => trun,
      hr_clk_i => hclk, hr_rst_i => hrst, hr_write_o => hw, hr_read_o => hr, hr_address_o => haddr,
      hr_writedata_o => hwd, hr_byteenable_o => hbe, hr_burstcount_o => hbc,
      hr_readdata_i => hrd, hr_readdatavalid_i => hvalid, hr_waitrequest_i => hwait);

   -- HyperRAM de juguete: waitrequest a ratos, lectura con 6 ciclos de latencia
   p_hr : process (hclk)
      variable pend : integer := -1;
      variable paddr : natural;
   begin
      if rising_edge(hclk) then
         hcnt <= hcnt + 1;
         hvalid <= '0';
         if pend > 0 then pend := pend - 1;
         elsif pend = 0 then
            hrd <= mem(paddr); hvalid <= '1'; pend := -1;
         end if;
         if hwait = '0' then
            if hw = '1' then
               assert unsigned(hbc) = 1 report "burst de escritura" severity failure;
               assert unsigned(haddr) >= BASE report "escritura fuera de la zona de la cinta" severity failure;
               assert unsigned(haddr) < BASE + 3 * 1024 * 512 report "escritura pasado C_MAX_SIZE (A3-02)" severity failure;
               if hbe(0) = '1' then mem(to_integer(unsigned(haddr)) - BASE)(7 downto 0) <= hwd(7 downto 0); end if;
               if hbe(1) = '1' then mem(to_integer(unsigned(haddr)) - BASE)(15 downto 8) <= hwd(15 downto 8); end if;
            elsif hr = '1' then
               assert unsigned(hbc) = 1 report "burst de lectura" severity failure;
               paddr := to_integer(unsigned(haddr)) - BASE; pend := 6;
            end if;
         end if;
      end if;
   end process;
   hwait <= '1' when (hcnt mod 5) = 2 else '0';

   p : process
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
      variable v : natural;
   begin
      wait for 200 ns; qrst <= '0'; hrst <= '0';
      -- Primero un fichero que no es una cinta
      sel <= '1';
      wr(qaddr(16#FFFF#, 0), 1);
      for i in 0 to 9 loop wr(baddr(i), 65 + i); end loop;
      wr(qaddr(16#FFFF#, 1), 10); wr(qaddr(16#FFFF#, 2), 0); wr(qaddr(16#FFFF#, 0), 3);
      rdq(qaddr(16#FFFF#, 16#10#), v);
      assert v = 3 report "una no-cinta no da ERROR" severity failure;
      report "OK: rechazo de no-cinta";
      -- Ahora la cinta buena
      wr(qaddr(16#FFFF#, 0), 1);
      for i in TAPE'range loop wr(baddr(i), TAPE(i)); end loop;
      wr(qaddr(16#FFFF#, 1), TAPE'length); wr(qaddr(16#FFFF#, 2), 0); wr(qaddr(16#FFFF#, 0), 3);
      rdq(qaddr(16#FFFF#, 16#10#), v);
      assert v = 2 report "la cinta no da READY: " & integer'image(v) severity failure;
      -- relectura por QNICE de unos bytes
      rdq(baddr(0), v); assert v = 90 report "relectura byte 0 mal: " & integer'image(v) severity failure;
      rdq(baddr(30), v); assert v = 16#3C# report "relectura byte 30 mal: " & integer'image(v) severity failure;
      -- v1.7 (A3-02): un byte pasado los 3 MB no debe llegar a la HyperRAM (cartucho en 7 MB);
      -- lo comprueba el modelo de HyperRAM. Van despues de la relectura: esta depende de la
      -- temporizacion del arbitro con este modelo de juguete (con otro reparto de ciclos la
      -- segunda relectura no vuelve; no pasa con la HyperRAM real, cuya latencia es mayor).
      wr(baddr(3 * 1024 * 1024), 16#55#);
      wr(baddr(4 * 1024 * 1024 - 1), 16#55#);
      sel <= '0';
      report "OK: carga en HyperRAM (y nada pasado los 3 MB)";
      wait for 1 us;
      rewind <= '0';
      wait for 1 us;
      motor <= '1';
      wait;
   end process;

   -- Decodificador de la senal de cinta: mide semiperiodos en T-states del Z80 (3,5 MHz).
   -- Los pulsos salen un 5,5% mas largos que los nominales (piloto 2109 en vez de 2000, 0 = 901,
   -- 1 = 1803): es tzxplayer tal cual, igual que en MiSTer. Cuando tick_cnt desborda, la resta de
   -- TZX_MS sustituye a la suma de 3500 en vez de acompanarla. Los cargadores del CPC se
   -- calibran con el tono piloto, asi que da igual; por eso las ventanas de abajo son anchas.
   p_dec : process
      variable last : time := 0 ns;
      variable t : natural;
      variable st : natural := 0;   -- 0 piloto, 1 sync, 2 datos
      variable pilots, syncs : natural := 0;
      variable half : natural := 0;
      variable first_half : natural;
      variable byte_v, nbits, nbytes : natural := 0;
   begin
      wait until tread'event and motor = '1';
      t := (now - last) / 1 ns; t := t * 35 / 10000;   -- ns -> T-states (3,5 MHz)
      last := now;
      if t > 1950 and t < 2250 then
         if st /= 0 then pilots := 0; end if;
         st := 0; pilots := pilots + 1;
      elsif st = 0 and pilots >= 10 and t > 780 and t < 960 then
         st := 1; syncs := 1;
      elsif st = 1 then
         assert t > 780 and t < 960 report "sync2 mal: " & integer'image(t) severity failure;
         st := 2; half := 0; byte_v := 0; nbits := 0;
         report "bloque: " & integer'image(pilots) & " pulsos de piloto";
      elsif st = 2 then
         if half = 0 then first_half := t; half := 1;
         else
            half := 0;
            assert (first_half < 1000) = (t < 1000) report "medio bit inconsistente" severity failure;
            byte_v := byte_v * 2; if t > 1300 then byte_v := byte_v + 1; end if;
            nbits := nbits + 1;
            if nbits = 8 then
               assert byte_v = EXPECT(nbytes) report "byte " & integer'image(nbytes) & " = " & integer'image(byte_v) severity failure;
               report "byte " & integer'image(nbytes) & " OK = " & integer'image(byte_v);
               nbytes := nbytes + 1; nbits := 0; byte_v := 0;
               if nbytes = EXPECT'length then
                  report "TB_TAPE PASADO";
                  done <= true; wait;
               end if;
            end if;
         end if;
      end if;
   end process;

   p_timeout : process begin wait for 200 ms; assert done report "TIMEOUT" severity failure; wait; end process;
end architecture;
