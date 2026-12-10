---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: DISPARO AUTOMATICO DE LA REESCRITURA, extraido de wb_auto_proc de main.vhd.
--
-- Decide CUANDO arranca la reescritura de las pistas que el CPC ha escrito (el permiso wb_auto_req
-- que activa floppy_copy / floppy_scan / floppy_write). La logica es la de M4035-M4037 -una cuenta
-- atras en ms que se recarga con CADA escritura del u765, de modo que mide silencio y no
-- antiguedad- mas una correccion:
--
-- REINTENTO LIMITADO TRAS UN RECHAZO. Antes, si la reescritura era rechazada (disquete protegido
-- contra escritura) el permiso bajaba, la pista seguia pendiente, la cuenta ya estaba a cero y el
-- disparo volvia a subir AL INSTANTE: un bucle sin fin de arranques que mantenia la cabeza
-- buscando y el motor encendido. Ahora un rechazo marca `refused_o` y no se vuelve a intentar
-- hasta que ocurra algo que pueda haberlo arreglado: una escritura nueva del CPC (puede que el
-- usuario haya quitado la pestana), un cambio de disquete, o que ya no quede nada pendiente.
--
-- Es una entidad aparte, sin nada de Xilinx, para poder simularla (sim/tb_wb.vhd).
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity wb_trigger is
   generic (
      G_CLK_HZ  : natural := 64000000;
      G_IDLE_MS : natural := 500           -- silencio del u765 antes de reescribir
   );
   port (
      clk_i      : in  std_logic;

      en_i       : in  std_logic;          -- el automatico esta permitido (y no hay una operacion manual)
      write_i    : in  std_logic;          -- pulso: el u765 ha empezado una escritura
      pend_i     : in  std_logic;          -- hay pistas sucias Y regrabables
      go_i       : in  std_logic;          -- el sistema esta libre para empezar (arbitraje de la cabeza)
      done_i     : in  std_logic;          -- la operacion ha terminado (hecha o rechazada)
      refused_i  : in  std_logic;          -- ...y fue RECHAZADA
      clr_i      : in  std_logic;          -- pulso: cambio de disquete

      req_o      : out std_logic;          -- permiso de reescritura (wb_auto_req)
      fire_o     : out std_logic;          -- pulso: arranca una reescritura (estadistica)
      refused_o  : out std_logic           -- el ultimo intento fue rechazado: no insistir
   );
end wb_trigger;

architecture beh of wb_trigger is
   constant C_MS : natural := G_CLK_HZ / 1000;
   signal ms_pre  : natural range 0 to C_MS - 1 := 0;
   signal cnt     : natural range 0 to G_IDLE_MS := 0;
   signal req     : std_logic := '0';
   signal fire    : std_logic := '0';
   signal refused : std_logic := '0';
   signal wrote_dur : std_logic := '0';   -- el CPC escribio MIENTRAS la reescritura estaba en curso
begin

   req_o     <= req;
   fire_o    <= fire;
   refused_o <= refused;

   proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         fire <= '0';

         -- reloj de milisegundos
         if ms_pre = C_MS - 1 then
            ms_pre <= 0;
            if cnt /= 0 then
               cnt <= cnt - 1;
            end if;
         else
            ms_pre <= ms_pre + 1;
         end if;

         -- cada escritura del u765 reinicia la espera (y levanta un rechazo anterior: puede que
         -- el usuario haya quitado la pestana de proteccion)
         if write_i = '1' then
            cnt     <= G_IDLE_MS;
            refused <= '0';
            if req = '1' then
               wrote_dur <= '1';
            end if;
         end if;
         if clr_i = '1' or pend_i = '0' then
            refused <= '0';
         end if;

         if en_i = '0' then
            -- con el automatico apagado, o con una operacion manual en marcha, este disparo no existe
            req <= '0';
         elsif req = '1' then
            -- M4037: se suelta cuando la OPERACION termina, no cuando el mapa se vacia. El mapa es la
            -- condicion de DISPARO; la de MANTENIMIENTO es que la operacion siga viva.
            if done_i = '1' then
               req       <= '0';
               wrote_dur <= '0';
               -- RECHAZADA = el copiador lo dice, O la operacion termino y SIGUE habiendo pistas
               -- pendientes (con el disquete protegido el escritor aborta el recorrido y todo
               -- acaba en "hecho" sin haber escrito nada: no hay rechazo que mirar). Salvo que el CPC
               -- haya escrito mientras tanto: esas pistas nuevas son legitimamente pendientes.
               if refused_i = '1' or (pend_i = '1' and wrote_dur = '0') then
                  refused <= '1';
               end if;
            end if;
         elsif pend_i = '1' and cnt = 0 and refused = '0' and go_i = '1' then
            req  <= '1';
            fire <= '1';
         end if;
      end if;
   end process proc;

end architecture beh;
