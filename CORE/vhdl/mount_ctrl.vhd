---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: CONTROL DE MONTAJES E INVALIDACION DE CACHE DEL u765 EN MODO LIVE, extraido
-- de main.vhd (tinfo_proc) para poder simularlo contra un modelo del u765 (sim/u765_model.vhd).
--
-- QUE DECIDE. Dos acciones sobre el u765, de naturaleza MUY distinta:
--
--   * MONTAJE (img_mounted + img_size): le hace releer la cabecera de la imagen y reconstruir su
--     tabla de pistas. Se pide al arrancar el modo y al terminar un formateo o copia (el disquete
--     ya es otro). NO SE PUEDE EMITIR EN CUALQUIER MOMENTO: u765.sv:429-441 reinicia
--     image_scan_state y seek_state, pero i_scan_lock y tinfo_lock solo los suelta `reset`. Un
--     montaje con un escaneo o una lectura de Track-Info en curso deja un cerrojo a 1 para
--     siempre y la imagen no vuelve a estar lista (medido: estado u765 0x0154 y 0x01C8). Por eso
--     solo se emite con el u765 TOTALMENTE EN REPOSO: sin comando, sin cerrojo de Track-Info y
--     sin escaneo de montaje.
--
--   * INVALIDACION DE CACHE (tinfo_flush): el u765 la latchea y la aplica EL SOLO cuando esta en
--     reposo y sin cerrojo, asi que es segura en cualquier momento. Se emite al cambiar el
--     disquete y al encender el motor del CPC.
--
-- Es la logica que tenia tinfo_proc en M5017; solo cambia donde vive.
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity mount_ctrl is
   generic (
      G_REMOUNT_CYC : natural := 63          -- anchura del pulso de montaje
   );
   port (
      clk_i            : in  std_logic;

      live_i           : in  std_logic;
      lz_first_i       : in  std_logic;      -- el modo live aun no ha arrancado
      first_rdy_i      : in  std_logic;      -- pulso: el arranque acaba de completarse
      fmt_op_i         : in  std_logic;      -- formateo / copia / reescritura en curso
      wb_act_i         : in  std_logic;      -- ...y es una reescritura (no cambia el disquete)
      swap_evt_i       : in  std_logic;      -- el disquete ha cambiado
      motor_i          : in  std_logic;      -- motor del CPC

      -- estado del u765 (dbg_state): cerrojo de escaneo, cerrojo de Track-Info, en reposo
      u765_slock_i     : in  std_logic;
      u765_tlock_i     : in  std_logic;
      u765_idle_i      : in  std_logic;

      flush_o          : out std_logic;      -- pulso: invalidar la cache de Track-Info
      remount_o        : out std_logic;      -- nivel durante G_REMOUNT_CYC ciclos: montaje
      mnt_req_o        : out std_logic;      -- hay un montaje pendiente de emitir
      eject_o          : out std_logic       -- M5022: el montaje en curso es un "expulsar" (tamano 0)
   );
end mount_ctrl;

architecture beh of mount_ctrl is
   signal mnt_req    : std_logic := '0';
   signal remount    : std_logic := '0';
   signal cnt        : natural range 0 to G_REMOUNT_CYC := 0;
   signal flush      : std_logic := '0';
   signal fmt_d      : std_logic := '0';
   signal wbact_d    : std_logic := '0';
   signal motor_d    : std_logic := '0';
   signal swap_d     : std_logic := '0';
   -- M5022: al ELEGIR la disquetera interna la unidad conserva la imagen de la SD que tenia (y su
   -- tabla de pistas). Un CAT inmediato corria contra esa tabla, con el buffer aun sin cargar, y
   -- se colgaba. Ahora se expulsa (img_size = 0) en cuanto se elige: la unidad queda "sin disco"
   -- hasta el montaje del arranque, igual que cuando se elige con la unidad vacia.
   signal live_d     : std_logic := '1';   -- encendido con la interna ya elegida: nada que expulsar
   signal ej_req     : std_logic := '0';
   signal eject      : std_logic := '0';
begin

   eject_o   <= eject;
   flush_o   <= flush;
   remount_o <= remount;
   mnt_req_o <= mnt_req;

   proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         flush   <= '0';
         fmt_d   <= fmt_op_i;
         wbact_d <= wb_act_i;
         motor_d <= motor_i;
         swap_d  <= swap_evt_i;

         live_d  <= live_i;

         -- emision del montaje: solo con el u765 totalmente en reposo
         if (ej_req = '1' or mnt_req = '1') and cnt = 0 and remount = '0' and
            u765_slock_i = '0' and u765_tlock_i = '0' and u765_idle_i = '1' then
            if ej_req = '1' then
               ej_req <= '0';
               eject  <= '1';
            else
               mnt_req <= '0';
               eject   <= '0';
            end if;
            flush   <= '1';
            remount <= '1';
            cnt     <= G_REMOUNT_CYC;
         else
            if cnt /= 0 then
               cnt <= cnt - 1;
            else
               remount <= '0';
            end if;
         end if;

         -- se ha elegido la disquetera interna: expulsar la imagen vieja de esa unidad
         if live_i = '1' and live_d = '0' then
            ej_req <= '1';
         end if;
         -- quien pide un montaje (va DESPUES de la emision: si coinciden, no se pierde)
         if first_rdy_i = '1' then
            mnt_req <= '1';
            ej_req  <= '0';          -- el montaje real sustituye al "expulsar" pendiente
         end if;
         if live_i = '1' and fmt_d = '1' and fmt_op_i = '0' and wbact_d = '0' then
            mnt_req <= '1';          -- fin de un formateo o copia
         end if;

         -- cambio de disquete: SOLO invalida la cache, no remonta
         if live_i = '1' and swap_d = '1' and lz_first_i = '0' then
            flush <= '1';
         end if;
         -- encendido del motor del CPC: el u765 esta en reposo y el CPC aun no ha lanzado el
         -- primer comando; invalidar aqui evita que ese comando use la lista de sectores vieja
         if live_i = '1' and lz_first_i = '0' and motor_i = '1' and motor_d = '0' then
            flush <= '1';
         end if;
      end if;
   end process proc;

end architecture beh;
