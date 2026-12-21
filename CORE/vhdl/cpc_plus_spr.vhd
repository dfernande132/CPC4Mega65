----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.5, Milestone 9, fase 2): sprites por hardware del ASIC del CPC+
--
-- 16 sprites de 16x16 pixeles de 4 bits (0 = transparente, 1..15 = plumas de sprite de la paleta
-- del ASIC, entradas 17..31). Datos en &4000-&4FFF de la pagina del ASIC: 256 bytes por sprite,
-- un pixel por byte en el nibble bajo, fila a fila de arriba abajo y de izquierda a derecha.
-- Registros en &6000-&607F, 8 bytes por sprite: +0/+1 X, +2/+3 Y (16 bits en complemento a dos),
-- +4 zoom (bits 3:2 en X, 1:0 en Y: 00 apagado, 01 x1, 10 x2, 11 x4).
--
-- Coordenadas: X en pixeles de modo 2 (16 MHz) desde el primer pixel de pantalla de la linea, Y en
-- lineas desde la primera linea de pantalla tras el VSYNC. Los sprites van delante de la pantalla y
-- detras del borde; el 0 delante del 1, y asi hasta el 15.
--
-- Como se pinta: un buffer de linea doble (2 x 1024 pixeles de 4 bits). Al empezar a mostrarse la
-- linea y (flanco de subida de disp_i) se prepara la y+1 en el otro buffer: primero se borra y
-- luego se recorren los sprites del 15 al 0 escribiendo sus pixeles no transparentes, asi el de
-- menor numero queda encima. Son como mucho 1024 + 16 x 16 x (2 + 4) ciclos de clk_i (unos 2600 a
-- 64 MHz), menos de lo que dura una linea (4096). La linea 0 se prepara en el VSYNC.
--
-- Escrito desde la especificacion publica del ASIC (Arnold V, CPCWiki), sin copiar codigo de otros
-- cores.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_plus_spr is
   port (
      clk_i       : in  std_logic;
      reset_i     : in  std_logic;

      -- Z80: RAM de sprites (&4000-&4FFF) y registros (&6000-&607F)
      ram_we_i    : in  std_logic;
      ram_addr_i  : in  std_logic_vector(11 downto 0);
      ram_d_i     : in  std_logic_vector(3 downto 0);
      ram_q_o     : out std_logic_vector(3 downto 0);   -- un ciclo de latencia
      reg_we_i    : in  std_logic;
      reg_addr_i  : in  std_logic_vector(6 downto 0);   -- sprite(6:3), campo(2:0)
      reg_d_i     : in  std_logic_vector(7 downto 0);
      reg_q_o     : out std_logic_vector(7 downto 0);

      -- Haz
      ce_pix_i    : in  std_logic;
      disp_i      : in  std_logic;                      -- el pixel de este ce_pix es de pantalla
      vsync_i     : in  std_logic;
      col_o       : out std_logic_vector(3 downto 0);   -- pluma de sprite del pixel actual (0 = nada)
      x_o         : out unsigned(9 downto 0)            -- pixel de pantalla actual
   );
end entity cpc_plus_spr;

architecture synthesis of cpc_plus_spr is

   type t_word16 is array (0 to 15) of signed(15 downto 0);
   type t_mag    is array (0 to 15) of std_logic_vector(3 downto 0);
   signal spr_x    : t_word16 := (others => (others => '0'));
   signal spr_y    : t_word16 := (others => (others => '0'));
   signal spr_mag  : t_mag    := (others => (others => '0'));

   type t_sram is array (0 to 4095) of std_logic_vector(3 downto 0);
   signal sram     : t_sram := (others => (others => '0'));
   signal sram_q   : std_logic_vector(3 downto 0) := (others => '0');
   signal r_addr   : std_logic_vector(11 downto 0) := (others => '0');

   type t_lb is array (0 to 2047) of std_logic_vector(3 downto 0);
   signal lb       : t_lb := (others => (others => '0'));
   signal lb_we    : std_logic := '0';
   signal lb_waddr : unsigned(10 downto 0) := (others => '0');
   signal lb_wd    : std_logic_vector(3 downto 0) := (others => '0');
   signal lb_q     : std_logic_vector(3 downto 0) := (others => '0');

   -- Haz
   signal xc       : unsigned(9 downto 0) := (others => '0');
   signal disp_d   : std_logic := '0';
   signal vs_d     : std_logic := '0';
   signal y_cur    : signed(9 downto 0) := (others => '0');
   signal bank     : std_logic := '0';                  -- buffer que se muestra

   -- Pintor
   type t_rstate is (RS_IDLE, RS_CLR, RS_SPR, RS_FETCH, RS_WAIT, RS_PIX, RS_WR);
   signal rs       : t_rstate := RS_IDLE;
   signal r_start  : std_logic := '0';
   signal r_y      : signed(9 downto 0) := (others => '0');
   signal r_bank   : std_logic := '0';
   signal r_ca    : unsigned(9 downto 0) := (others => '0');
   signal r_s      : unsigned(3 downto 0) := (others => '0');
   signal r_row    : unsigned(3 downto 0) := (others => '0');
   signal r_px     : unsigned(3 downto 0) := (others => '0');
   signal r_k      : unsigned(1 downto 0) := (others => '0');
   signal r_mx     : unsigned(1 downto 0) := (others => '0');   -- log2 del zoom en X
   signal r_col    : std_logic_vector(3 downto 0) := (others => '0');
   signal r_x      : signed(17 downto 0) := (others => '0');

   -- v1.7 (auditoria A2-03): en el ASIC solo cuentan X[9:0] e Y[8:0]. X de 768 a 1023 es -256..-1
   -- (los dos bits altos a 1) e Y es de 9 bits con signo, como en el fork de renaudguerin
   -- (asic_sprites.v, c_xneg). Antes se usaban los 16 bits: Y = &01F0 salia en 496 y no en -16.
   -- Los registros guardan los 16 bits tal cual (la lectura no cambia).
   function eff_x(v : signed(15 downto 0)) return signed is
   begin
      if v(9 downto 8) = "11" then
         return resize(signed(v(9 downto 0)), 18);            -- 768..1023 -> -256..-1
      else
         return signed(resize(unsigned(v(9 downto 0)), 18));  -- 0..767
      end if;
   end function eff_x;

   function eff_y(v : signed(15 downto 0)) return signed is
   begin
      return resize(signed(v(8 downto 0)), 18);               -- -256..255
   end function eff_y;

   function mag_shift(m : std_logic_vector(1 downto 0)) return unsigned is
   begin
      case m is
         when "10"   => return "01";
         when "11"   => return "10";
         when others => return "00";
      end case;
   end function mag_shift;

begin

   ----------------------------------------------------------------------------------------------
   -- Z80
   ----------------------------------------------------------------------------------------------

   p_cpu : process (clk_i)
      variable s : natural range 0 to 15;
   begin
      if rising_edge(clk_i) then
         if ram_we_i = '1' then
            sram(to_integer(unsigned(ram_addr_i))) <= ram_d_i;
         end if;
         sram_q <= sram(to_integer(unsigned(ram_addr_i)));

         s := to_integer(unsigned(reg_addr_i(6 downto 3)));
         if reg_we_i = '1' then
            case reg_addr_i(2 downto 0) is
               when "000"  => spr_x(s)(7 downto 0)  <= signed(reg_d_i);
               when "001"  => spr_x(s)(15 downto 8) <= signed(reg_d_i);
               when "010"  => spr_y(s)(7 downto 0)  <= signed(reg_d_i);
               when "011"  => spr_y(s)(15 downto 8) <= signed(reg_d_i);
               when "100"  => spr_mag(s)            <= reg_d_i(3 downto 0);
               when others => null;
            end case;
         end if;
         if reset_i = '1' then
            spr_mag <= (others => (others => '0'));
         end if;
      end if;
   end process p_cpu;

   ram_q_o <= sram_q;

   p_reg_q : process (all)
      variable s : natural range 0 to 15;
   begin
      s := to_integer(unsigned(reg_addr_i(6 downto 3)));
      case reg_addr_i(2 downto 0) is
         when "000"  => reg_q_o <= std_logic_vector(spr_x(s)(7 downto 0));
         when "001"  => reg_q_o <= std_logic_vector(spr_x(s)(15 downto 8));
         when "010"  => reg_q_o <= std_logic_vector(spr_y(s)(7 downto 0));
         when "011"  => reg_q_o <= std_logic_vector(spr_y(s)(15 downto 8));
         when others => reg_q_o <= x"FF";                  -- el zoom no se lee
      end case;
   end process p_reg_q;

   -- Lectura del pintor (segundo puerto de la RAM de sprites)
   p_sram_b : process (clk_i)
   begin
      if rising_edge(clk_i) then
         r_col <= sram(to_integer(unsigned(r_addr)));
      end if;
   end process p_sram_b;

   ----------------------------------------------------------------------------------------------
   -- Buffer de linea: escribe el pintor, lee el video
   ----------------------------------------------------------------------------------------------

   p_lb_w : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if lb_we = '1' then
            lb(to_integer(lb_waddr)) <= lb_wd;
         end if;
      end if;
   end process p_lb_w;

   p_lb_r : process (clk_i)
   begin
      if rising_edge(clk_i) then
         lb_q <= lb(to_integer(unsigned'(bank & xc)));
      end if;
   end process p_lb_r;

   col_o <= lb_q when disp_i = '1' else "0000";
   x_o   <= xc;

   ----------------------------------------------------------------------------------------------
   -- Haz: pixel y linea actuales
   ----------------------------------------------------------------------------------------------

   p_beam : process (clk_i)
   begin
      if rising_edge(clk_i) then
         r_start <= '0';
         vs_d    <= vsync_i;
         if vsync_i = '1' and vs_d = '0' then
            y_cur   <= (others => '0');
            bank    <= '0';
            r_y     <= (others => '0');
            r_bank  <= '0';
            r_start <= '1';                                -- la linea 0, en el buffer 0
         end if;
         if ce_pix_i = '1' then
            disp_d <= disp_i;
            if disp_i = '1' then
               xc <= xc + 1;
               if disp_d = '0' then                        -- empieza la linea y: preparar y+1
                  r_y     <= y_cur + 1;
                  r_bank  <= not bank;
                  r_start <= '1';
               end if;
            else
               xc <= (others => '0');
               if disp_d = '1' then                        -- acaba la linea y
                  bank  <= not bank;
                  y_cur <= y_cur + 1;
               end if;
            end if;
         end if;
      end if;
   end process p_beam;

   ----------------------------------------------------------------------------------------------
   -- Pintor
   ----------------------------------------------------------------------------------------------

   p_render : process (clk_i)
      variable v_row : signed(17 downto 0);
      variable v_my  : unsigned(1 downto 0);
      variable v_x   : signed(17 downto 0);
   begin
      if rising_edge(clk_i) then
         lb_we <= '0';

         case rs is
            when RS_IDLE =>
               null;

            when RS_CLR =>
               lb_we    <= '1';
               lb_waddr <= r_bank & r_ca;
               lb_wd    <= "0000";
               r_ca    <= r_ca + 1;
               if r_ca = 1023 then
                  r_s <= to_unsigned(15, 4);
                  rs  <= RS_SPR;
               end if;

            when RS_SPR =>
               -- Esta linea de este sprite: fila = (y - Y) / zoomY, si cae dentro
               v_my  := mag_shift(spr_mag(to_integer(r_s))(1 downto 0));
               v_row := resize(r_y, 18) - eff_y(spr_y(to_integer(r_s)));
               if spr_mag(to_integer(r_s))(1 downto 0) /= "00" and spr_mag(to_integer(r_s))(3 downto 2) /= "00" and
                  v_row >= 0 and v_row < shift_left(to_signed(16, 18), to_integer(v_my)) then
                  r_row <= resize(unsigned(shift_right(v_row, to_integer(v_my))), 4);
                  r_mx  <= mag_shift(spr_mag(to_integer(r_s))(3 downto 2));
                  r_px  <= (others => '0');
                  rs    <= RS_FETCH;
               elsif r_s = 0 then
                  rs <= RS_IDLE;
               else
                  r_s <= r_s - 1;
               end if;

            when RS_FETCH =>
               r_addr <= std_logic_vector(r_s & r_row & r_px);
               rs     <= RS_WAIT;

            when RS_WAIT =>
               rs <= RS_PIX;

            when RS_PIX =>                                  -- r_col ya es el pixel
               r_k <= (others => '0');
               r_x <= eff_x(spr_x(to_integer(r_s))) +
                      signed(resize(shift_left(resize(r_px, 18), to_integer(r_mx)), 18));
               if r_col /= "0000" then
                  rs <= RS_WR;
               elsif r_px = 15 then
                  if r_s = 0 then rs <= RS_IDLE; else r_s <= r_s - 1; rs <= RS_SPR; end if;
               else
                  r_px <= r_px + 1;
                  rs   <= RS_FETCH;
               end if;

            when RS_WR =>
               v_x := r_x + signed(resize(r_k, 18));
               if v_x >= 0 and v_x < 1024 then
                  lb_we    <= '1';
                  lb_waddr <= r_bank & unsigned(v_x(9 downto 0));
                  lb_wd    <= r_col;
               end if;
               if (r_mx = "00") or (r_mx = "01" and r_k = 1) or (r_mx = "10" and r_k = 3) then
                  if r_px = 15 then
                     if r_s = 0 then rs <= RS_IDLE; else r_s <= r_s - 1; rs <= RS_SPR; end if;
                  else
                     r_px <= r_px + 1;
                     rs   <= RS_FETCH;
                  end if;
               else
                  r_k <= r_k + 1;
               end if;
         end case;

         if r_start = '1' then
            r_ca <= (others => '0');
            rs    <= RS_CLR;
         end if;
         if reset_i = '1' then
            rs <= RS_IDLE;
         end if;
      end if;
   end process p_render;

end architecture synthesis;
