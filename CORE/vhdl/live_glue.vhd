---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: PEGAMENTO DEL MODO LIVE, extraido de main.vhd para poder simularlo.
--
-- Une las piezas del modo live: cuando la mecanica gira, cuando el secuenciador de floppy_scan
-- se reinicia y en que modo, y cuando el modo se considera arrancado. Es la parte de la logica
-- que decide QUIEN MANDA EN LA CABEZA (ver el comentario de arbitraje de main.vhd):
--
--   * El secuenciador de floppy_scan tiene tres papeles: arranque (borra imagen y lee la pista 0),
--     lectura de pistas bajo demanda, y recorrido de escritura/formateo. Cambiar de uno a otro se
--     hace REINICIANDOLO (enable bajo unos ciclos); la cabeza no se mueve, y por eso floppy_scan
--     conserva hd_pos entre reinicios.
--   * La mecanica se mantiene encendida mientras la use alguien: el CPC (motor), el secuenciador,
--     una peticion retenida, una reescritura pendiente o en curso, y 5 s despues de la ultima
--     actividad (arrancar cuesta ~1,7 s).
--
-- Es exactamente la logica que tenia main.vhd en M5017; solo cambia donde vive.
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity live_glue is
   generic (
      G_CLK_HZ   : natural := 64000000;
      G_LINGER_S : natural := 5            -- segundos que sigue girando tras la ultima actividad
   );
   port (
      clk_i          : in  std_logic;

      enable_i       : in  std_logic;      -- unidad interna elegida (no "Off")
      live_i         : in  std_logic;      -- modo live
      fmt_op_i       : in  std_logic;      -- formateo / copia / reescritura en curso
      lz_rdy_i       : in  std_logic;      -- secuenciador libre
      motor_i        : in  std_logic;      -- motor del CPC (&FA7E)
      mk_busy_i      : in  std_logic;      -- hay una peticion retenida esperando a la mecanica
      wb_pend_i      : in  std_logic;      -- hay pistas sucias regrabables
      scan_done_i    : in  std_logic := '0';   -- floppy_scan ha terminado (sin disquete, o error)

      phys_en_o      : out std_logic;      -- enable de floppy_phys (motor)
      scan_enable_o  : out std_logic;      -- enable de floppy_scan (bajo = reinicio)
      scan_live_o    : out std_logic;
      scan_resume_o  : out std_logic;
      live_run_o     : out std_logic;      -- modo live activo y ya arrancado
      lz_first_o     : out std_logic;      -- el proximo lz_rdy es el de arranque
      -- M5021: el modo live esta ARRANCANDO (elegido, aun no listo, y el secuenciador sigue vivo).
      -- Mientras dura, el buffer de la unidad no es fiable (se esta borrando y rellenando) y las
      -- peticiones del CPC a esa unidad se RETIENEN. Si el secuenciador termina por falta de
      -- disquete (scan_done) deja de contar: no se retiene a nadie esperando algo que no llega.
      startup_o      : out std_logic;
      first_rdy_o    : out std_logic       -- pulso: el arranque acaba de completarse (pedir montaje)
   );
end live_glue;

architecture beh of live_glue is
   constant C_LINGER : natural := G_CLK_HZ * G_LINGER_S;
   signal lz_first    : std_logic := '1';
   signal lz_rdy_d    : std_logic := '0';
   signal first_rdy   : std_logic := '0';
   signal fmt_d       : std_logic := '0';
   signal rst_cnt     : natural range 0 to 3 := 0;
   signal lng         : natural range 0 to C_LINGER := 0;
   signal keep        : std_logic;
begin

   lz_first_o    <= lz_first;
   first_rdy_o   <= first_rdy;
   live_run_o    <= live_i and enable_i and not lz_first;
   startup_o     <= live_i and enable_i and lz_first and not scan_done_i;
   scan_live_o   <= live_i and not fmt_op_i;
   scan_resume_o <= not lz_first;
   scan_enable_o <= enable_i when rst_cnt = 0 else '0';


   keep <= '1' when (motor_i = '1' or lz_rdy_i = '0' or lng /= 0 or fmt_op_i = '1' or
                     mk_busy_i = '1' or wb_pend_i = '1') else '0';
   phys_en_o <= enable_i when live_i = '0' else (enable_i and keep);

   proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         -- reinicio del secuenciador al empezar y al terminar una operacion de formato/escritura
         fmt_d <= fmt_op_i;
         if live_i = '1' and fmt_op_i /= fmt_d then
            rst_cnt <= 3;
         elsif rst_cnt /= 0 then
            rst_cnt <= rst_cnt - 1;
         end if;

         -- tiempo que sigue girando
         if motor_i = '1' or lz_rdy_i = '0' then
            lng <= C_LINGER;
         elsif lng /= 0 then
            lng <= lng - 1;
         end if;

         -- arranque del modo live
         lz_rdy_d  <= lz_rdy_i;
         first_rdy <= '0';
         if enable_i = '0' or live_i = '0' then
            lz_first <= '1';
         end if;
         if lz_rdy_i = '1' and lz_rdy_d = '0' and lz_first = '1' then
            lz_first <= '0';
            if live_i = '1' then
               first_rdy <= '1';
            end if;
         end if;
      end if;
   end process proc;

end architecture beh;
