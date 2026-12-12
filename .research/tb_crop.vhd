-- Comprueba crop.vhd con la temporizacion del CPC: 1024 ce por linea, zona visible
-- de 768 (hblank fuera de 196..963), 312 lineas, vblank fuera de 30..302.
library ieee;
use ieee.std_logic_1164.all;

entity tb_crop is end entity;

architecture sim of tb_crop is
   signal clk : std_logic := '0';
   signal ce : std_logic := '1';
   signal hb, vb, hbo, vbo, ceo, hso, vso : std_logic := '1';
   signal r, g, b, ro, go, bo : std_logic_vector(7 downto 0) := (others => '0');
   signal mode : std_logic := '1';
   signal done : boolean := false;
begin
   clk <= not clk after 5 ns when not done;

   dut : entity work.crop port map (
      video_crop_mode_i => mode, video_clk_i => clk, video_rst_i => '0', video_ce_i => ce,
      video_red_i => r, video_green_i => g, video_blue_i => b, video_hs_i => '0', video_vs_i => '0',
      video_hblank_i => hb, video_vblank_i => vb,
      video_ce_o => ceo, video_red_o => ro, video_green_o => go, video_blue_o => bo,
      video_hs_o => hso, video_vs_o => vso, video_hblank_o => hbo, video_vblank_o => vbo);

   p : process
      variable act, lines, first_line, last_line, w, maxw, minw : integer;
      variable line_has : boolean;
   begin
      for m in 0 to 1 loop
         if m = 0 then mode <= '0'; else mode <= '1'; end if;
         for frame in 0 to 2 loop
            lines := 0; first_line := -1; last_line := -1; maxw := 0; minw := 9999;
            for v in 0 to 311 loop
               w := 0;
               for h in 0 to 1023 loop
                  if h >= 196 and h < 964 then hb <= '0'; else hb <= '1'; end if;
                  if v >= 30 and v <= 302 and not (v = 302 and h >= 964) then
                     if v = 30 and h < 196 then vb <= '1'; else vb <= '0'; end if;
                  else vb <= '1'; end if;
                  -- marca el pixel x de la zona visible en rojo
                  wait until rising_edge(clk);
                  if hbo = '0' and vbo = '0' then w := w + 1; end if;
               end loop;
               if w > 0 then
                  lines := lines + 1;
                  if first_line < 0 then first_line := v; end if;
                  last_line := v;
                  if w > maxw then maxw := w; end if;
                  if w < minw then minw := w; end if;
               end if;
            end loop;
            if frame = 2 then
               report "mode=" & integer'image(m) & " lineas=" & integer'image(lines) &
                      " primera=" & integer'image(first_line) & " ultima=" & integer'image(last_line) &
                      " ancho=" & integer'image(minw) & ".." & integer'image(maxw);
            end if;
         end loop;
      end loop;
      done <= true;
      wait;
   end process;
end architecture;
