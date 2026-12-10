---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: IDENTIDAD DEL DISQUETE. Detecta que el disquete de la unidad interna ya no
-- es el que el buffer de imagen representa.
--
-- POR QUE EXISTE. Hasta M5017 la deteccion vivia como un trozo de dirty_proc de main.vhd y se
-- apoyaba SOLO en /DSKCHG, con un detector de flanco que "recordaba" la linea cada vez que la
-- mecanica estaba ocupada. Eso fallaba de tres maneras, todas medidas en hardware:
--   1. /DSKCHG solo se borra con un paso de cabeza con disco dentro. Si tras un cambio no se
--      daba ninguno, la linea se quedaba a nivel bajo, ya no habia flancos y el cambio SIGUIENTE
--      no se detectaba (cambio "en caliente" con el motor aun girando).
--   2. Con la linea baja, cada subida de floppy_ready -una por cada busqueda- contaba como un
--      cambio nuevo: vaciaba el mapa en mitad de una reescritura.
--   3. Un cambio de disquete NO detectado es peligroso, no solo feo: la reescritura volcaria el
--      contenido del disco ANTERIOR sobre el NUEVO.
--
-- QUE HACE AHORA. Dos detectores independientes, cada uno con la senal que de verdad es fiable en
-- su situacion, y ninguno depende de que /DSKCHG se borre:
--
--   FRIO (la mecanica estaba parada y acaba de arrancar). Es el unico momento en que /DSKCHG es
--   fiable: la unidad ha estado sin seleccionar y el pestillo del cambio de disquete lo ha
--   registrado. Se MUESTREA UNA VEZ, en la primera subida de ready tras el arranque, antes de
--   cualquier paso de cabeza. Si esta a nivel bajo => cambio. Un falso positivo (la linea no se
--   habia borrado) solo cuesta releer pistas: es seguro porque en ese momento no puede haber
--   escrituras pendientes (main.vhd mantiene la mecanica encendida mientras las haya).
--
--   CALIENTE (la mecanica esta girando y lista). Aqui /DSKCHG no sirve (ver 1), pero el INDICE si:
--   sin disquete no hay pulsos de indice y floppy_phys baja disk_in a los 500 ms; al meter otro
--   vuelven. Cualquier CAMBIO de disk_in con la mecanica lista es un cambio de disquete.
--
-- Es una entidad aparte, sin nada de Xilinx, para poder SIMULARLA con GHDL (sim/tb_disk_ident.vhd).
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity disk_ident is
   port (
      clk_i       : in  std_logic;
      rst_i       : in  std_logic;

      phys_on_i   : in  std_logic;   -- la mecanica esta (o debe estar) encendida
      ready_i     : in  std_logic;   -- floppy_phys: recalibrada y quieta
      disk_in_i   : in  std_logic;   -- floppy_phys: se han visto indices hace menos de 500 ms
      dskchg_i    : in  std_logic;   -- /DSKCHG crudo, activo a nivel BAJO

      evt_cold_o  : out std_logic;   -- pulso de un ciclo: cambio visto al arrancar la mecanica
      evt_hot_o   : out std_logic    -- pulso de un ciclo: cambio visto con la mecanica girando
   );
end disk_ident;

architecture beh of disk_ident is
   signal ready_d    : std_logic := '0';
   signal din_d      : std_logic := '0';
   -- '1' = la mecanica estuvo parada desde la ultima muestra de /DSKCHG: la proxima subida de
   -- ready es un ARRANQUE EN FRIO y se muestrea la linea. Empieza a '1': el primer arranque tras
   -- configurar la FPGA tambien se muestrea.
   signal cold_armed : std_logic := '1';
   signal evt_cold   : std_logic := '0';
   -- Un cambio de disk_in visto con la mecanica OCUPADA (ready=0, p.ej. a mitad de una busqueda)
   -- no se pierde: queda pendiente y se emite en cuanto la mecanica vuelve a estar lista.
   signal chg_pend   : std_logic := '0';
   signal evt_hot    : std_logic := '0';
begin

   evt_cold_o <= evt_cold;
   evt_hot_o  <= evt_hot;

   proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         evt_cold <= '0';
         evt_hot  <= '0';
         ready_d  <= ready_i;
         din_d    <= disk_in_i;

         if rst_i = '1' then
            cold_armed <= '1';
            chg_pend   <= '0';
         else
            if phys_on_i = '0' then
               cold_armed <= '1';
               chg_pend   <= '0';
            end if;

            if ready_i = '1' and ready_d = '0' and cold_armed = '1' then
               -- Primera subida de ready tras el arranque: muestreo UNICO de /DSKCHG.
               cold_armed <= '0';
               chg_pend   <= '0';
               if dskchg_i = '0' then
                  evt_cold <= '1';
               end if;
            elsif cold_armed = '0' then
               if disk_in_i /= din_d then
                  chg_pend <= '1';           -- el indice aparece o desaparece
               end if;
               if ready_i = '1' and (chg_pend = '1' or disk_in_i /= din_d) then
                  evt_hot  <= '1';           -- ...y con la mecanica lista se emite
                  chg_pend <= '0';
               end if;
            end if;
         end if;
      end if;
   end process proc;

end architecture beh;
