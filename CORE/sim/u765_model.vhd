---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: MODELO DE COMPORTAMIENTO DEL u765 (solo lo que importa para esta logica).
--
-- No es el u765: es una reproduccion fiel, linea a linea contra u765.sv, de los MECANISMOS que han
-- causado bloqueos en hardware:
--
--   * Handshake de bloques (u765.sv:280-316): sd_rd/sd_wr son niveles; con el flanco de subida del
--     acuse (sincronizado) la peticion baja, y con el de bajada se libera el busy. Arbitraje:
--     montaje > Track-Info > sector.
--   * Escaneo de montaje (477-535): estado 1 exige !busy_mount & !i_scan_lock & comando en reposo;
--     toma i_scan_lock, pide el LBA 0, procesa la cabecera y suelta el cerrojo.
--   * Recarga AUTOMATICA de Track-Info (570-674): con trackinfo_dirty & image_ready & !tinfo_lock
--     el u765 pide solo la Track-Info de la pista actual, sin esperar a ningun comando del CPC.
--   * Un MONTAJE (429-441) pone image_scan_state=1, image_ready=0 y seek_state=0, pero NO suelta
--     i_scan_lock ni tinfo_lock (solo `reset` lo hace): es el origen de 0x0154 y 0x01C8.
--   * tinfo_flush (453-462): se latchea y se aplica solo con !tinfo_lock y en reposo.
--
-- Un comando del CPC (lectura/escritura de una pista): cambia de pista si hace falta (lo que marca
-- trackinfo_dirty), espera a que la imagen este lista y la Track-Info cargada, y pide 4 bloques.
-- dbg_o usa EXACTAMENTE la disposicion de dbg_state del u765 real.
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity u765_model is
   generic (
      G_CMD_TMO : natural := 8_000_000      -- ciclos que espera un comando a que la imagen este lista
   );
   port (
      clk_i       : in  std_logic;

      mounted_i   : in  std_logic;          -- img_mounted (nivel; cuenta el flanco de subida)
      flush_i     : in  std_logic;          -- tinfo_flush
      ack_i       : in  std_logic;          -- acuse del Shell

      sd_rd_o     : out std_logic_vector(1 downto 0);
      sd_wr_o     : out std_logic_vector(1 downto 0);
      sd_lba_o    : out std_logic_vector(31 downto 0);

      cmd_seq_i   : in  integer;            -- cambia = lanzar un comando
      cmd_trk_i   : in  integer;
      cmd_wr_i    : in  std_logic;
      cmd_done_o  : out integer;            -- comandos terminados
      cmd_fail_o  : out integer;            -- comandos abandonados por tiempo

      dbg_o       : out std_logic_vector(15 downto 0)
   );
end u765_model;

architecture beh of u765_model is

   signal sd_rd, sd_wr : std_logic := '0';
   signal sd_lba       : unsigned(31 downto 0) := (others => '0');

   signal busy_mount, busy_tinfo, busy_sector : std_logic := '0';
   signal rd_mount, rd_tinfo, rd_sector, wr_sector : std_logic := '0';
   signal sec_lba      : unsigned(31 downto 0) := (others => '0');

   signal image_ready  : std_logic := '1';       -- empieza montada (la imagen de la SD)
   signal scan_state   : integer range 0 to 2 := 0;
   signal scan_lock    : std_logic := '0';
   signal tinfo_lock   : std_logic := '0';
   signal dirty        : std_logic := '0';       -- trackinfo_dirty (la imagen de la SD ya se cargo)
   signal flush_pend   : std_logic := '0';
   signal secinfo_valid : std_logic := '1';
   signal seek_state   : integer range 0 to 6 := 0;
   signal pcn          : integer range 0 to 39 := 0;
   signal cmd_busy     : std_logic := '0';

   signal done_cnt, fail_cnt : integer := 0;

   signal ack_sr       : std_logic_vector(5 downto 0) := (others => '0');
   signal mounted_d    : std_logic := '0';

   type t_cmd is (C_IDLE, C_WAIT, C_BLOCKS);
   signal cmd_state    : t_cmd := C_IDLE;
   signal cmd_trk      : integer := 0;
   signal cmd_wr       : std_logic := '0';
   signal cmd_seen     : integer := 0;
   signal cmd_blk      : integer := 0;
   signal cmd_cnt      : natural := 0;
   signal scan_cnt     : natural := 0;

   function trk_info_lba(t : integer) return unsigned is
   begin
      return to_unsigned((256 + t * 4864) / 512, 32);
   end function;

begin

   sd_rd_o  <= "0" & sd_rd;
   sd_wr_o  <= "0" & sd_wr;
   sd_lba_o <= std_logic_vector(sd_lba);
   cmd_done_o <= done_cnt;
   cmd_fail_o <= fail_cnt;

   -- misma disposicion que dbg_state de u765.sv:446-451 (bits 15:10 = 0, 9:8 = image_scan_state[0])
   dbg_o <= "000000" & std_logic_vector(to_unsigned(scan_state, 2)) &
            flush_pend & dirty & '0' & (not cmd_busy) & tinfo_lock & scan_lock & '0' & image_ready;
   proc : process (clk_i)
      variable idle_arb : boolean;
   begin
      if rising_edge(clk_i) then
         ack_sr    <= ack_sr(4 downto 0) & ack_i;
         mounted_d <= mounted_i;

         -- ---- handshake de bloques (sdcontrol) ----
         if ack_sr(5 downto 4) = "01" then
            sd_rd <= '0'; sd_wr <= '0';
         end if;
         if ack_sr(5 downto 4) = "10" then
            busy_mount <= '0'; busy_tinfo <= '0'; busy_sector <= '0';
         end if;
         if busy_mount = '0' and busy_tinfo = '0' and busy_sector = '0' then
            if rd_mount = '1' then
               sd_lba <= (others => '0'); sd_rd <= '1'; busy_mount <= '1'; rd_mount <= '0';
            elsif rd_tinfo = '1' then
               sd_lba <= trk_info_lba(pcn); sd_rd <= '1'; busy_tinfo <= '1'; rd_tinfo <= '0';
            elsif rd_sector = '1' then
               sd_lba <= sec_lba; sd_rd <= '1'; busy_sector <= '1'; rd_sector <= '0';
            elsif wr_sector = '1' then
               sd_lba <= sec_lba; sd_wr <= '1'; busy_sector <= '1'; wr_sector <= '0';
            end if;
         end if;

         -- ---- montaje nuevo (u765.sv:427-441): NO suelta los cerrojos ----
         if mounted_d = '0' and mounted_i = '1' then
            scan_state    <= 1;
            image_ready   <= '0';
            secinfo_valid <= '0';
            seek_state    <= 0;          -- reinicia la secuencia de Track-Info... pero tinfo_lock se queda
         end if;

         -- ---- invalidacion de cache (453-462) ----
         if flush_i = '1' then
            flush_pend <= '1';
         end if;
         if flush_pend = '1' and tinfo_lock = '0' and cmd_busy = '0' then
            dirty         <= '1';
            secinfo_valid <= '0';
            flush_pend    <= '0';
         end if;

         -- ---- escaneo de montaje (477-535) ----
         case scan_state is
            when 0 => null;
            when 1 =>
               if busy_mount = '0' and scan_lock = '0' and cmd_busy = '0' then
                  scan_lock  <= '1';
                  rd_mount   <= '1';
                  scan_state <= 2;
                  scan_cnt   <= 0;
               end if;
            when 2 =>
               if busy_mount = '0' and rd_mount = '0' and sd_rd = '0' then
                  -- procesa la cabecera (unos cientos de ciclos)
                  if scan_cnt = 300 then
                     image_ready <= '1';
                     scan_state  <= 0;
                     dirty       <= '1';
                     scan_lock   <= '0';
                  else
                     scan_cnt <= scan_cnt + 1;
                  end if;
               end if;
         end case;
         -- ---- recarga automatica de Track-Info (570-674) ----
         case seek_state is
            when 0 =>
               if dirty = '1' and image_ready = '1' and tinfo_lock = '0' then
                  seek_state <= 3;
               end if;
            when 3 =>
               if tinfo_lock = '0' then
                  tinfo_lock <= '1';
                  seek_state <= 4;
               end if;
            when 4 =>
               if busy_tinfo = '0' then
                  rd_tinfo   <= '1';
                  seek_state <= 5;
                  cmd_cnt    <= 0;
               end if;
            when 5 =>
               -- espera a que el bloque se sirva (se concede -> busy_tinfo -> acuse -> libre)
               if busy_tinfo = '0' and rd_tinfo = '0' and sd_rd = '0' then
                  secinfo_valid <= '1';
                  tinfo_lock    <= '0';
                  dirty         <= '0';
                  seek_state    <= 0;
               end if;
            when others => null;
         end case;

         -- ---- comando del CPC ----
         case cmd_state is
            when C_IDLE =>
               if cmd_seq_i /= cmd_seen then
                  cmd_seen  <= cmd_seq_i;
                  cmd_trk   <= cmd_trk_i;
                  cmd_wr    <= cmd_wr_i;
                  cmd_busy  <= '1';
                  cmd_cnt   <= 0;
                  if cmd_trk_i /= pcn then
                     pcn   <= cmd_trk_i;
                     dirty <= '1';              -- el seek marca la Track-Info como sucia
                  end if;
                  cmd_state <= C_WAIT;
               end if;
            when C_WAIT =>
               cmd_cnt <= cmd_cnt + 1;
               if image_ready = '1' and dirty = '0' and tinfo_lock = '0' and secinfo_valid = '1' then
                  cmd_blk   <= 0;
                  cmd_state <= C_BLOCKS;
               elsif cmd_cnt = G_CMD_TMO then
                  fail_cnt  <= fail_cnt + 1;
                  cmd_busy  <= '0';
                  cmd_state <= C_IDLE;
               end if;
            when C_BLOCKS =>
               if busy_sector = '0' and rd_sector = '0' and wr_sector = '0' and sd_rd = '0' and sd_wr = '0' then
                  if cmd_blk = 4 then
                     done_cnt  <= done_cnt + 1;
                     cmd_busy  <= '0';
                     cmd_state <= C_IDLE;
                  else
                     sec_lba <= to_unsigned((256 + cmd_trk * 4864 + 256 + cmd_blk * 512) / 512, 32);
                     if cmd_wr = '1' and cmd_blk = 0 then
                        wr_sector <= '1';
                     else
                        rd_sector <= '1';
                     end if;
                     cmd_blk <= cmd_blk + 1;
                  end if;
               end if;
         end case;
      end if;
   end process proc;

end architecture beh;
