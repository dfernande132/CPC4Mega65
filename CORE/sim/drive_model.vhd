----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: modelo de una disquetera de 3,5" con un disquete del CPC, para simular
-- fdc_phys/cpc_fdd. Adaptado del de z486 for MEGA65 (TiwazM/z486MEGA65, GPL v3,
-- CORE/sim/tb_fdd_phys.vhd, commit 648c81c).
--
--   * La cabeza da un paso con cada flanco de bajada de STEP con la unidad seleccionada
--     (TRACK0 en el cilindro 0). Un paso con disquete dentro borra DSKCHG; sacar el disquete
--     la activa.
--   * El disco gira a 300 rpm mientras el motor esta encendido (un indice por vuelta) y cada
--     vuelta sale por RDATA la pista que esta bajo la cabeza, en MFM IBM a 250 kbit/s: gap 4a,
--     IAM, gap 1, y 9 sectores (ID, gap 2, datos, gap 3 de 82) en el orden de un formato
--     DATA del CPC (C1 C6 C2 C7 C3 C8 C4 C9 C5), el resto 4E hasta 6250 bytes. Cada
--     transicion es un pulso bajo de 200 ns en mitad de su celda, movido por un jitter
--     pseudoaleatorio de hasta jit % de celda, con el disco spd % rapido o lento.
--   * Dato del cilindro c, cara h, sector r, byte i: (7c + 13h + 17r + i + 85 v) mod 256,
--     con v = variant (otro disquete).
--   * Sectores especiales: 5/0/C3 con CRC de datos mal; 6/0/C4 con marca de borrado (F8);
--     7/0/C2 sin campo de datos.
--   * ESCRITURAS: con WGATE bajo se anota cada pulso de WDATA (en celdas desde que se abrio).
--     Un campo de datos: se decodifica (3 A1, FB/F8, 512 bytes, CRC), se comprueba que empezo
--     en el gap 2 de su sector (44 bytes dentro, +-4) y desde la vuelta siguiente el sector
--     tiene los bytes escritos. Mas de 30000 celdas es una pista entera (FORMAT): se decodifica
--     (IAM, ID y datos con sus CRC, relleno), se comprueba que empezo y acabo cerca del indice, y
--     desde entonces la pista es la grabada.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package drive_model_pkg is
   type t_bytes is array (natural range <>) of natural range 0 to 255;
   function pat(c, h, r, i, v : natural) return natural;
   function crc_upd(c : unsigned(15 downto 0); b : natural) return unsigned;
end package drive_model_pkg;

package body drive_model_pkg is
   function pat(c, h, r, i, v : natural) return natural is
   begin
      return (7 * c + 13 * h + 17 * r + i + 85 * v) mod 256;
   end function pat;

   function crc_upd(c : unsigned(15 downto 0); b : natural) return unsigned is
      variable v : unsigned(15 downto 0) := c;
      variable d : unsigned(7 downto 0) := to_unsigned(b, 8);
      variable x : std_logic;
   begin
      for i in 7 downto 0 loop
         x := v(15) xor d(i);
         v := v(14 downto 0) & '0';
         if x = '1' then
            v := v xor x"1021";
         end if;
      end loop;
      return v;
   end function crc_upd;
end package body drive_model_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.drive_model_pkg.all;

entity drive_model is
port (
   -- pines (activos bajos)
   sel_n     : in  std_logic;
   motor_n   : in  std_logic;
   step_n    : in  std_logic;
   dir       : in  std_logic;               -- '1' = hacia la pista 0
   side1_n   : in  std_logic;
   wdata_n   : in  std_logic;
   wgate_n   : in  std_logic;
   trk0_n    : out std_logic;
   index_n   : out std_logic;
   chg_n     : out std_logic;
   rdata_n   : out std_logic;
   wprot_n   : out std_logic;
   -- control del banco
   disk_in   : in  boolean := true;
   variant   : in  natural := 0;
   wprot     : in  boolean := false;
   spd       : in  integer := 0;            -- %
   jit       : in  integer := 10;           -- % de celda, pico
   head_jump : in  integer := -1;           -- >= 0: la cabeza salta ahi (pasos perdidos)
   done_sim  : in  boolean := false;
   -- observacion
   head_o    : out integer;
   wr_ok     : out natural := 0;             -- campos de datos bien escritos
   wr_bad    : out natural := 0;
   fmt_ok    : out natural := 0;             -- pistas bien formateadas
   fmt_bad   : out natural := 0;
   fmt_gap3  : out natural := 0;             -- la ultima pista formateada
   fmt_nsec  : out natural := 0;
   fmt_fill  : out natural := 0;
   wr_last_del : out boolean := false;       -- el ultimo campo escrito llevaba F8
   steps     : out natural := 0
);
end entity drive_model;

architecture sim of drive_model is

   signal head      : integer := 20;
   signal chg_latch : boolean := true;
   signal idx_now   : std_logic := '1';
   signal rd_now    : std_logic := '1';

   -- sectores escritos
   type t_ovr is record
      valid : boolean;
      ok    : boolean;
      del   : boolean;
      c, h, r, v : natural;
      d     : t_bytes(0 to 511);
   end record;
   type t_ovrs is array (0 to 63) of t_ovr;
   signal ovr      : t_ovrs := (others => (false, false, false, 0, 0, 0, 0, (others => 0)));
   signal pos_k    : natural := 0;
   signal pos_c, pos_h : natural := 0;

   -- pistas formateadas
   type t_ftr is record
      valid : boolean;
      c, h, v : natural;
      ids   : t_bytes(0 to 159);              -- C,H,R,N de cada sector
      n     : natural;
      fill  : natural;
      gap3  : natural;
   end record;
   type t_ftrs is array (0 to 7) of t_ftr;
   signal ftr      : t_ftrs := (others => (false, 0, 0, 0, (others => 0), 0, 0, 0));
   signal ftr_gen  : natural := 0;
   signal ovr_gen  : natural := 0;
   signal n_steps  : natural := 0;

   constant C_ORDER : t_bytes(0 to 8) := (16#C1#, 16#C6#, 16#C2#, 16#C7#, 16#C3#, 16#C8#,
                                          16#C4#, 16#C9#, 16#C5#);
begin

   head_o  <= head;
   steps   <= n_steps;
   trk0_n  <= '0' when sel_n = '0' and head = 0 else '1';
   chg_n   <= '0' when sel_n = '0' and chg_latch else '1';
   index_n <= idx_now when sel_n = '0' else '1';
   rdata_n <= rd_now when sel_n = '0' else '1';
   wprot_n <= '0' when sel_n = '0' and wprot else '1';

   p_head : process (step_n, head_jump, disk_in)
   begin
      if head_jump'event and head_jump >= 0 then
         head <= head_jump;
      end if;
      if disk_in'event and not disk_in then
         chg_latch <= true;
      end if;
      if falling_edge(step_n) and sel_n = '0' then
         n_steps <= n_steps + 1;
         if dir = '1' then
            if head > 0 then
               head <= head - 1;
            end if;
         elsif head < 83 then
            head <= head + 1;
         end if;
         if disk_in then
            chg_latch <= false;
         end if;
      end if;
   end process p_head;

   p_disk : process
      variable v_trk  : t_bytes(0 to 6249);
      variable v_sync : t_bytes(0 to 6249);      -- 1 = A1, 2 = C2
      variable v_n    : natural;
      variable v_c, v_h, v_v, v_spt, v_gap3, v_fill : natural;
      variable v_crc  : unsigned(15 downto 0);
      variable v_cell : time;
      variable v_prev : std_logic;
      variable v_bits : std_logic_vector(15 downto 0);
      variable v_d    : unsigned(7 downto 0);
      variable v_rng  : unsigned(31 downto 0) := x"12345678";
      variable v_j    : integer;
      variable v_o    : integer;
      variable v_gen, v_ogen : natural := 0;
      variable v_ic, v_ih, v_ir, v_in : natural;
      variable v_mark : natural;
      variable v_f    : integer;

      procedure put(b : natural; k : natural := 0) is
      begin
         if v_n < 6250 then
            v_trk(v_n)  := b;
            v_sync(v_n) := k;
            v_n := v_n + 1;
         end if;
      end procedure put;

      procedure build is
      begin
         v_c := head;
         v_h := 0;
         if side1_n = '0' then
            v_h := 1;
         end if;
         v_v := variant;
         v_cell := 2 us * 100 / (100 + spd);
         v_gen  := ftr_gen;
         v_ogen := ovr_gen;
         v_f := -1;
         for j in ftr'range loop
            if ftr(j).valid and ftr(j).c = v_c and ftr(j).h = v_h and ftr(j).v = v_v then
               v_f := j;
            end if;
         end loop;
         v_spt := 9; v_gap3 := 82; v_fill := 0;
         if v_f >= 0 then
            v_spt  := ftr(v_f).n;
            v_gap3 := ftr(v_f).gap3;
            v_fill := ftr(v_f).fill;
         end if;
         v_n := 0;
         for i in 1 to 80 loop put(16#4E#); end loop;
         for i in 1 to 12 loop put(0); end loop;
         for i in 1 to 3 loop put(16#C2#, 2); end loop;
         put(16#FC#);
         for i in 1 to 50 loop put(16#4E#); end loop;
         for k in 0 to v_spt - 1 loop
            if v_f >= 0 then
               v_ic := ftr(v_f).ids(4 * k);     v_ih := ftr(v_f).ids(4 * k + 1);
               v_ir := ftr(v_f).ids(4 * k + 2); v_in := ftr(v_f).ids(4 * k + 3);
            else
               v_ic := v_c; v_ih := v_h; v_ir := C_ORDER(k); v_in := 2;
            end if;
            for i in 1 to 12 loop put(0); end loop;
            for i in 1 to 3 loop put(16#A1#, 1); end loop;
            v_crc := x"CDB4";
            put(16#FE#); v_crc := crc_upd(v_crc, 16#FE#);
            put(v_ic);   v_crc := crc_upd(v_crc, v_ic);
            put(v_ih);   v_crc := crc_upd(v_crc, v_ih);
            put(v_ir);   v_crc := crc_upd(v_crc, v_ir);
            put(v_in);   v_crc := crc_upd(v_crc, v_in);
            put(to_integer(v_crc(15 downto 8)));
            put(to_integer(v_crc(7 downto 0)));
            for i in 1 to 22 loop put(16#4E#); end loop;
            if not (v_f < 0 and v_v = 0 and v_c = 7 and v_h = 0 and v_ir = 16#C2#) then
               v_o := -1;
               for j in ovr'range loop
                  if ovr(j).valid and ovr(j).c = v_c and ovr(j).h = v_h and ovr(j).r = v_ir and
                     ovr(j).v = v_v then
                     v_o := j;
                  end if;
               end loop;
               v_mark := 16#FB#;
               if (v_o >= 0 and ovr(v_o).del) or
                  (v_o < 0 and v_f < 0 and v_v = 0 and v_c = 6 and v_h = 0 and v_ir = 16#C4#) then
                  v_mark := 16#F8#;
               end if;
               for i in 1 to 12 loop put(0); end loop;
               for i in 1 to 3 loop put(16#A1#, 1); end loop;
               v_crc := x"CDB4";
               put(v_mark); v_crc := crc_upd(v_crc, v_mark);
               for i in 0 to 511 loop
                  if v_o >= 0 then
                     put(ovr(v_o).d(i));
                     v_crc := crc_upd(v_crc, ovr(v_o).d(i));
                  elsif v_f >= 0 then
                     put(v_fill);
                     v_crc := crc_upd(v_crc, v_fill);
                  else
                     put(pat(v_c, v_h, v_ir, i, v_v));
                     v_crc := crc_upd(v_crc, pat(v_c, v_h, v_ir, i, v_v));
                  end if;
               end loop;
               if (v_o < 0 and v_f < 0 and v_v = 0 and v_c = 5 and v_h = 0 and v_ir = 16#C3#) or
                  (v_o >= 0 and not ovr(v_o).ok) then
                  v_crc := v_crc xor x"0001";
               end if;
               put(to_integer(v_crc(15 downto 8)));
               put(to_integer(v_crc(7 downto 0)));
            end if;
            for i in 1 to v_gap3 loop put(16#4E#); end loop;
         end loop;
         while v_n < 6250 loop put(16#4E#); end loop;
      end procedure build;
   begin
      rd_now  <= '1';
      idx_now <= '1';
      wait for 1 us;
      loop
         exit when done_sim;
         if motor_n /= '0' or not disk_in then
            rd_now  <= '1';
            idx_now <= '1';
            wait for 1 ms;
         else
            build;
            idx_now <= '0', '1' after 2 ms;
            v_prev := '0';
            for k in 0 to 6249 loop
               pos_k <= k;
               pos_c <= v_c;
               pos_h <= v_h;
               if v_sync(k) = 1 then
                  v_bits := x"4489"; v_prev := '1';
               elsif v_sync(k) = 2 then
                  v_bits := x"5224"; v_prev := '0';
               else
                  v_d := to_unsigned(v_trk(k), 8);
                  for i in 7 downto 0 loop
                     v_bits(2 * i)     := v_d(i);
                     v_bits(2 * i + 1) := not (v_prev or v_d(i));
                     v_prev := v_d(i);
                  end loop;
               end if;
               for i in 15 downto 0 loop
                  if v_bits(i) = '1' then
                     v_rng := resize(v_rng * to_unsigned(1103515245, 32) + 12345, 32);
                     v_j   := (to_integer(v_rng(23 downto 16)) - 128) * jit / 128;
                     wait for v_cell / 2 + v_cell * v_j / 200;
                     rd_now <= '0', '1' after 200 ns;
                     wait for v_cell / 2 - v_cell * v_j / 200;
                  else
                     wait for v_cell;
                  end if;
               end loop;
               exit when motor_n /= '0' or not disk_in;
               if head /= v_c or (side1_n = '0') /= (v_h = 1) or ftr_gen /= v_gen or
                  variant /= v_v then
                  build;                          -- la cabeza se movio: la pista nueva desde aqui
               end if;
            end loop;
         end if;
      end loop;
      wait;
   end process p_disk;

   -- escrituras
   p_wcap : process
      variable v_t0   : time;
      variable v_k0, v_k1, v_c, v_h : natural;
      variable v_bits : std_logic_vector(0 to 110000);
      variable v_n    : natural;
      variable v_sr   : std_logic_vector(15 downto 0);
      variable v_pos  : integer;
      variable v_syncs : natural;
      variable v_b    : unsigned(7 downto 0);
      variable v_crc  : unsigned(15 downto 0);
      variable v_d    : t_bytes(0 to 511);
      variable v_mark : natural;
      variable v_s, v_off, v_slot : natural;
      variable v_i, v_last, v_c2, v_nid, v_ndat, v_bad, v_fill : integer;
      variable v_iam  : boolean;
      variable v_ip0, v_ip1 : integer;
      variable v_ids  : t_bytes(0 to 159);
      variable v_r    : natural;
      variable n_ok, n_bad, f_ok, f_bad : natural := 0;
      impure function byte_at(p0 : integer) return natural is
         variable b : unsigned(7 downto 0);
      begin
         for j in 0 to 7 loop
            b(7 - j) := v_bits(p0 + 2 * j + 1);
         end loop;
         return to_integer(b);
      end function byte_at;
   begin
      wait until wgate_n = '0' or done_sim;
      if done_sim then
         wait;
      end if;
      v_t0 := now;
      v_k0 := pos_k; v_c := pos_c; v_h := pos_h;
      v_bits := (others => '0');
      v_n := 0;
      loop
         wait until falling_edge(wdata_n) or rising_edge(wgate_n);
         exit when wgate_n = '1';
         if (now - v_t0) / 2 us < 110000 then
            v_bits((now - v_t0) / 2 us) := '1';
            v_n := (now - v_t0) / 2 us + 1;
         end if;
      end loop;
      v_k1 := pos_k;
      if v_n > 30000 then
         -- una pista entera (FORMAT)
         v_iam := false; v_nid := 0; v_ndat := 0; v_bad := 0; v_fill := -1;
         v_ip0 := 0; v_ip1 := 0;
         v_i := 0; v_last := -100; v_c2 := 0; v_syncs := 0;
         v_sr := (others => '0');
         while v_i < v_n - 16 * 8 loop
            v_sr := v_sr(14 downto 0) & v_bits(v_i);
            if v_sr = x"5224" then
               if v_i - v_last = 16 then v_c2 := v_c2 + 1; else v_c2 := 1; end if;
               v_last := v_i;
               if v_c2 = 3 and byte_at(v_i + 1) = 16#FC# then
                  v_iam := true;
               end if;
               v_i := v_i + 1;
            elsif v_sr = x"4489" then
               if v_i - v_last = 16 then v_syncs := v_syncs + 1; else v_syncs := 1; end if;
               v_last := v_i;
               if v_syncs = 3 then
                  v_syncs := 0;
                  v_mark  := byte_at(v_i + 1);
                  v_crc   := crc_upd(x"CDB4", v_mark);
                  if v_mark = 16#FE# then
                     for j in 1 to 6 loop
                        v_crc := crc_upd(v_crc, byte_at(v_i + 1 + 16 * j));
                     end loop;
                     if v_crc /= 0 then
                        v_bad := v_bad + 1;
                     end if;
                     if v_nid = 0 then
                        v_ip0 := v_i;
                     elsif v_nid = 1 then
                        v_ip1 := v_i;
                     end if;
                     if v_nid < 40 then
                        for j in 0 to 3 loop
                           v_ids(4 * v_nid + j) := byte_at(v_i + 17 + 16 * j);
                        end loop;
                     end if;
                     v_nid := v_nid + 1;
                     v_i   := v_i + 1 + 16 * 7;
                  elsif v_mark = 16#FB# and v_i + 16 * 520 < v_n then
                     for j in 1 to 514 loop
                        v_crc := crc_upd(v_crc, byte_at(v_i + 1 + 16 * j));
                        if j <= 512 then
                           if v_fill < 0 then
                              v_fill := byte_at(v_i + 1 + 16 * j);
                           elsif byte_at(v_i + 1 + 16 * j) /= v_fill then
                              v_bad := v_bad + 1;
                           end if;
                        end if;
                     end loop;
                     if v_crc /= 0 then
                        v_bad := v_bad + 1;
                     end if;
                     v_ndat := v_ndat + 1;
                     v_i    := v_i + 1 + 16 * 515;
                  else
                     v_i := v_i + 1;
                  end if;
                  v_sr := (others => '0');
               else
                  v_i := v_i + 1;
               end if;
            else
               v_i := v_i + 1;
            end if;
         end loop;
         if not v_iam or v_nid = 0 or v_nid /= v_ndat or v_bad /= 0 or v_k0 > 40 or v_k1 > 40 then
            report "FAIL pista grabada en C " & integer'image(v_c) & " H " & integer'image(v_h) &
                   ": IAM " & boolean'image(v_iam) & ", " & integer'image(v_nid) & " ID, " &
                   integer'image(v_ndat) & " campos de datos, " & integer'image(v_bad) &
                   " mal, empezo en el byte " & integer'image(v_k0) & ", acabo en el " &
                   integer'image(v_k1) & " de la vuelta siguiente" severity error;
            f_bad := f_bad + 1;
            fmt_bad <= f_bad;
         else
            report "ok   pista grabada: C " & integer'image(v_c) & " H " & integer'image(v_h) &
                   ": " & integer'image(v_nid) & " sectores, relleno " & integer'image(v_fill) &
                   ", gap 3 " & integer'image((v_ip1 - v_ip0) / 16 - 574) & ", del byte " &
                   integer'image(v_k0) & " tras el indice al " & integer'image(v_k1) & " tras el siguiente";
            v_slot := 0;
            for j in ftr'range loop
               if not ftr(j).valid or (ftr(j).c = v_c and ftr(j).h = v_h and ftr(j).v = variant) then
                  v_slot := j;
                  exit;
               end if;
            end loop;
            ftr(v_slot) <= (true, v_c, v_h, variant, v_ids, v_nid, v_fill, (v_ip1 - v_ip0) / 16 - 574);
            -- lo escrito antes en esa pista ya no existe
            for j in ovr'range loop
               if ovr(j).valid and ovr(j).c = v_c and ovr(j).h = v_h and ovr(j).v = variant then
                  ovr(j).valid <= false;
               end if;
            end loop;
            ftr_gen  <= ftr_gen + 1;
            f_ok     := f_ok + 1;
            fmt_ok   <= f_ok;
            fmt_gap3 <= (v_ip1 - v_ip0) / 16 - 574;
            fmt_nsec <= v_nid;
            fmt_fill <= v_fill;
         end if;
      else
         -- un campo de datos
         v_sr := (others => '0');
         v_pos := -1;
         v_syncs := 0;
         for i in 0 to v_n - 1 loop
            v_sr := v_sr(14 downto 0) & v_bits(i);
            if v_sr = x"4489" then
               v_syncs := v_syncs + 1;
               if v_syncs = 3 then
                  v_pos := i + 1;
                  exit;
               end if;
            end if;
         end loop;
         v_crc := x"CDB4";
         v_mark := 0;
         if v_pos >= 0 then
            for j in 0 to 514 loop
               for b in 0 to 7 loop
                  v_b(7 - b) := v_bits(v_pos + 16 * j + 2 * b + 1);
               end loop;
               v_crc := crc_upd(v_crc, to_integer(v_b));
               if j = 0 then
                  v_mark := to_integer(v_b);
               elsif j <= 512 then
                  v_d(j - 1) := to_integer(v_b);
               end if;
            end loop;
         end if;
         -- en que sector cae: se busca el ID cuyo fin esta 22 bytes (+-4) antes
         v_off := 0; v_s := 999; v_r := 0;
         -- la pista sin formatear: sectores de 574 + 82 = 656 bytes desde el byte 146
         v_s   := (v_k0 - 146) / 656;
         v_off := (v_k0 - 146) mod 656;
         if v_s < 9 then
            v_r := C_ORDER(v_s);
         end if;
         for j in ftr'range loop
            if ftr(j).valid and ftr(j).c = v_c and ftr(j).h = v_h and ftr(j).v = variant then
               v_s   := (v_k0 - 146) / (574 + ftr(j).gap3);
               v_off := (v_k0 - 146) mod (574 + ftr(j).gap3);
               if v_s < ftr(j).n then
                  v_r := ftr(j).ids(4 * v_s + 2);
               end if;
            end if;
         end loop;
         if v_pos < 0 or (v_mark /= 16#FB# and v_mark /= 16#F8#) or v_crc /= 0 or v_off < 40 or v_off > 48 then
            report "MAL  escritura en C " & integer'image(v_c) & " H " & integer'image(v_h) &
                   " sector " & integer'image(v_s) & " byte " & integer'image(v_off) &
                   ": marcas " & integer'image(v_syncs) & ", marca " & integer'image(v_mark) &
                   ", CRC " & to_hstring(v_crc) severity error;
            n_bad := n_bad + 1;
            wr_bad <= n_bad;
         else
            report "ok   escritura decodificada: C " & integer'image(v_c) & " H " & integer'image(v_h) &
                   " R " & to_hstring(to_unsigned(v_r, 8)) & ", empezo en el byte " &
                   integer'image(v_off) & " del sector (gap 2: 44)";
            n_ok := n_ok + 1;
            wr_ok <= n_ok;
         end if;
         wr_last_del <= v_mark = 16#F8#;
         v_slot := 0;
         for j in ovr'range loop
            if not ovr(j).valid or (ovr(j).c = v_c and ovr(j).h = v_h and ovr(j).r = v_r and
                                    ovr(j).v = variant) then
               v_slot := j;
               exit;
            end if;
         end loop;
         ovr(v_slot) <= (true, v_pos >= 0 and (v_mark = 16#FB# or v_mark = 16#F8#) and v_crc = 0,
                         v_mark = 16#F8#, v_c, v_h, v_r, variant, v_d);
         ovr_gen <= ovr_gen + 1;
      end if;
   end process p_wcap;

end architecture sim;
