---------------------------------------------------------------------------------------------------
-- CPC4MEGA65 M5018: SIMULACION DEL SISTEMA DE DISQUETE EN MODO LIVE (v2).
--
-- Une las piezas REALES que se sintetizan -req_mask, floppy_scan, floppy_phys, disk_ident,
-- live_glue y mount_ctrl- con un modelo del u765 (sim/u765_model.vhd, que reproduce sus cerrojos y
-- su recarga automatica de Track-Info), y modela lo de fuera: la unidad (pasos, pista 0, indice,
-- /DSKCHG con su pestillo), el MFM y floppy_dsk (reducidos a "tarda una vuelta y marca la pista
-- como leida"), el escritor de formato, el Shell que atiende las peticiones, y un CPC que se
-- comporta como AMSDOS (enciende el motor, lanza comandos, y lo apaga 3 s despues).
--
-- COMPRUEBA, siempre con tiempos maximos:
--   * toda peticion del CPC termina (nada se queda retenido para siempre),
--   * las pistas se cargan cuando hace falta,
--   * NUNCA SE SIRVE UN BLOQUE DE UN DISQUETE QUE YA NO ESTA, ni de una pista sin cargar
--     (detector en el Shell: compara la generacion del disquete con la de la pista en el buffer),
--   * el u765 no se queda con un cerrojo a 1 (image_ready vuelve a subir),
--   * el secuenciador nunca muere ni se queda ocupado,
--   * la reescritura termina y deja el sistema utilizable,
--   * la peticion que ve el Shell no tiene glitches.
--
-- Reloj de 1 MHz en vez de 64: todos los tiempos de las piezas dependen de G_CLK_HZ.
--   uso: wsl -d Ubuntu -- bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/run_sim.sh
---------------------------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_live is
end tb_live;

architecture sim of tb_live is

   constant CLK_HZ : natural := 1_000_000;
   constant CYC_MS : natural := CLK_HZ / 1000;

   signal clk    : std_logic := '0';
   signal finish : boolean   := false;

   ------------------------------------------------------------------ configuracion
   signal enable : std_logic := '1';
   signal live   : std_logic := '1';
   signal motor     : std_logic := '0';
   signal motor_req : std_logic := '0';
   signal wb_act : std_logic;
   signal wb_req : std_logic;               -- permiso de reescritura automatica (wb_trigger)
   signal force_act : std_logic := '0';     -- formateo/copia forzado por el guion
   signal wb_fire, wb_refused : std_logic;
   signal wb_go, wb_write_edge, wb_done_any : std_logic;
   signal wp_on : std_logic := '0';         -- pestana de proteccion contra escritura puesta
   signal fmt_refused : std_logic := '0';
   signal wb_real : std_logic;
   signal rst    : std_logic := '0';
   signal force_seq  : integer := 0;
   signal copy_mode  : std_logic;

   ------------------------------------------------------------------ glue
   signal phys_en, scan_en, scan_live, scan_resume, live_run, lz_first, first_rdy : std_logic;
   signal live_startup : std_logic;
   signal startup_ref  : std_logic;          -- referencia INDEPENDIENTE del arranque (no usa la salida de live_glue)

   ------------------------------------------------------------------ mecanica y unidad
   signal ph_ready, ph_error, ph_idx, ph_disk_in, ph_wprot : std_logic;
   signal ph_busy : std_logic;
   signal ph_track : std_logic_vector(6 downto 0);
   signal f_density, f_motora, f_motorb, f_selecta, f_selectb, f_side1 : std_logic;
   signal f_stepdir, f_step, f_wdata, f_wgate : std_logic;
   signal f_index  : std_logic := '1';
   signal f_track0 : std_logic := '0';
   signal f_wp     : std_logic := '1';
   signal f_dskchg : std_logic := '1';
   signal f_rdata  : std_logic := '1';

   signal disk_present : std_logic := '1';
   signal swap_cnt     : integer := 0;
   signal chg_latch    : std_logic := '1';
   signal drv_track    : integer range 0 to 79 := 0;
   signal steps_total  : integer := 0;
   signal cur_gen      : integer := 0;          -- identidad del disquete que hay (-1 = ninguno)

   ------------------------------------------------------------------ secuenciador
   signal sc_seek_track : std_logic_vector(6 downto 0);
   signal sc_seek_start, sc_mfm_restart : std_logic;
   signal sc_expect     : std_logic_vector(4 downto 0);
   signal sc_fmt_start  : std_logic;
   signal fmt_done      : std_logic := '1';
   signal fmt_skip      : std_logic;
   signal copy_hold_sel : std_logic;
   signal trk_last      : std_logic_vector(6 downto 0) := std_logic_vector(to_unsigned(39, 7));
   signal trk_last_sel  : std_logic_vector(6 downto 0);
   -- copiador REAL (floppy_copy) leyendo la imagen de la OTRA unidad (modelada con una funcion)
   signal copy_en       : std_logic := '0';
   signal copy_seq      : integer := 0;
   signal copy_skip, copy_hold, copy_busy, copy_done, copy_refused, copy_wrote : std_logic;
   signal copy_wrote_trk : std_logic_vector(6 downto 0);
   signal copy_trk_last : std_logic_vector(6 downto 0);
   signal copy_blk      : std_logic_vector(7 downto 0);
   signal copy_tlm_trk  : std_logic_vector(7 downto 0);
   signal copy_err      : std_logic_vector(3 downto 0);
   signal copy_addr     : std_logic_vector(17 downto 0);
   signal copy_q        : std_logic_vector(7 downto 0) := x"E5";
   signal cw_nsec       : std_logic_vector(4 downto 0);
   signal cw_c, cw_h, cw_r, cw_n, cw_gap3, cw_data : std_logic_vector(7 downto 0);
   signal cw_len        : std_logic_vector(13 downto 0);
   signal cw_noiam, cw_dam, cw_nodam, cw_badcrc : std_logic;
   signal img_tracks    : integer := 43;           -- pistas de la imagen origen
   signal sc_done, sc_nodisk : std_logic;
   signal sc_cur_track  : std_logic_vector(6 downto 0);
   signal sc_dsk_start, sc_one_start, sc_trk_done : std_logic;
   signal sc_done_track : std_logic_vector(6 downto 0);
   signal sc_bad        : std_logic_vector(4 downto 0);
   signal sc_ref        : std_logic_vector(4 downto 0);
   signal sc_pos        : std_logic_vector(4 downto 0);
   signal sc_idcpc      : std_logic;
   signal sc_dbg        : std_logic_vector(7 downto 0);
   signal lz_rdy, lz_done, lz_acc : std_logic;
   signal lz_req        : std_logic;
   signal lz_trk        : std_logic_vector(6 downto 0);
   signal lz_cur        : natural range 0 to 39;

   signal mfm_done      : std_logic := '1';
   signal mfm_count     : std_logic_vector(4 downto 0) := "01001";

   ------------------------------------------------------------------ mapas
   type t_gen is array (0 to 39) of integer;
   signal ok_map  : std_logic_vector(39 downto 0) := (others => '0');
   signal buf_gen : t_gen := (others => -2);
   signal dirty   : std_logic_vector(39 downto 0) := (others => '0');
   signal wb_pend : std_logic;
   signal wb_keep : std_logic;
   signal wb_cnt  : natural range 0 to 600 := 0;
   signal wdone_seq, wdone_trk : integer := 0;

   ------------------------------------------------------------------ mascara
   signal u_rd, u_wr   : std_logic_vector(1 downto 0);
   signal u_lba        : std_logic_vector(31 downto 0);
   signal msk_rd, msk_wr : std_logic_vector(1 downto 0);
   signal mk_req, mk_busy, mk_idle : std_logic;
   signal mk_code      : std_logic_vector(2 downto 0);
   signal t_trkchg, t_maskms, t_maskmx, t_lbabad, t_lzreq, t_lzfail, t_lzmax : unsigned(15 downto 0);

   ------------------------------------------------------------------ deteccion de cambio y montaje
   signal ident_cold, ident_hot : std_logic;
   signal swap_any, swap_d : std_logic := '0';
   signal swaps_cold, swaps_hot : integer := 0;
   signal mc_flush, mc_remount, mnt_req : std_logic;
   signal u_dbg : std_logic_vector(15 downto 0);
   signal remounts, flushes : integer := 0;

   ------------------------------------------------------------------ CPC y u765
   signal cmd_seq, cmd_trk : integer := 0;
   signal cmd_wr   : std_logic := '0';
   signal cmd_done, cmd_fail : integer;
   signal last_access : time := 0 ns;
   signal sh_ack      : std_logic := '0';
   signal errors      : integer := 0;
   signal watch_err   : integer := 0;
   signal shell_err   : integer := 0;
   signal wb_runs     : integer := 0;
   signal allow_unloaded : boolean := false;     -- el guion permite servir pistas sin cargar (unidad vacia)

   -- La imagen .dsk estandar de la otra unidad: cabecera de disco, y por pista una Track-Info con
   -- 9 sectores C1..C9 de 512 bytes; los datos son 0xE5 (el copiador solo los pide al escritor).
   function img_byte(addr : natural; ntrk : integer) return std_logic_vector is
      variable off, t, r, k : integer;
      constant sig : string := "MV - CPCEMU Disk-File" & character'val(13) & character'val(10) &
                               "Disk-Info" & character'val(13) & character'val(10);
   begin
      if addr < 256 then
         if addr < sig'length then
            return std_logic_vector(to_unsigned(character'pos(sig(addr + 1)), 8));
         elsif addr = 16#30# then return std_logic_vector(to_unsigned(ntrk, 8));
         elsif addr = 16#31# then return x"01";
         elsif addr = 16#32# then return x"00";
         elsif addr = 16#33# then return x"13";
         else return x"00";
         end if;
      end if;
      off := addr - 256;
      t   := off / 4864;
      r   := off mod 4864;
      if r >= 256 or t >= ntrk then return x"E5"; end if;
      if r < 12 then
         case r is
            when 0 => return x"54";  when 1 => return x"72";  when 2 => return x"61";
            when 3 => return x"63";  when 4 => return x"6B";  when 5 => return x"2D";
            when 6 => return x"49";  when 7 => return x"6E";  when 8 => return x"66";
            when 9 => return x"6F";  when 10 => return x"0D"; when others => return x"0A";
         end case;
      end if;
      if r = 16#10# then return std_logic_vector(to_unsigned(t, 8)); end if;
      if r = 16#11# then return x"00"; end if;
      if r = 16#14# then return x"02"; end if;
      if r = 16#15# then return x"09"; end if;
      if r = 16#16# then return x"4E"; end if;
      if r = 16#17# then return x"E5"; end if;
      if r >= 16#18# and r < 16#18# + 72 then
         k := (r - 16#18#) / 8;
         case (r - 16#18#) mod 8 is
            when 0 => return std_logic_vector(to_unsigned(t, 8));
            when 1 => return x"00";
            when 2 => return std_logic_vector(to_unsigned(16#C1# + k, 8));
            when 3 => return x"02";
            when 6 => return x"00";
            when 7 => return x"02";
            when others => return x"00";
         end case;
      end if;
      return x"00";
   end function;

   function lba_track(lba : natural) return integer is
   begin
      if lba = 0 then return 0; end if;
      return (lba * 512 - 256) / 4864;
   end function;

begin

   clk <= not clk after 500 ns when not finish else clk;

   wb_pend  <= '1' when (dirty and ok_map) /= (ok_map'range => '0') else '0';
   wb_keep  <= wb_pend and not wb_refused;
   swap_any <= ident_cold or ident_hot;
   cur_gen  <= swap_cnt / 2 when disk_present = '1' else -1;
   -- una reescritura REAL (no formateo/copia): para mount_ctrl, que no remonta tras ella
   wb_real  <= wb_act and not copy_mode;
   -- Referencia independiente para el detector del Shell: si dependiera de la salida del propio core, una
   -- mutacion que la anulara cegaria al detector a la vez (la prueba de mutaciones lo destapo).
   startup_ref <= enable and live and lz_first and not sc_done;
   wb_act   <= wb_req or force_act or copy_en;
   copy_mode <= force_act or copy_en;

   --==============================================================================================
   -- Piezas reales
   --==============================================================================================
   i_glue : entity work.live_glue
      generic map (G_CLK_HZ => CLK_HZ, G_LINGER_S => 5)
      port map (
         clk_i => clk, enable_i => enable, live_i => live, fmt_op_i => wb_act,
         lz_rdy_i => lz_rdy, motor_i => motor, mk_busy_i => mk_busy, wb_pend_i => wb_keep,
         scan_done_i => sc_done,
         phys_en_o => phys_en, scan_enable_o => scan_en, scan_live_o => scan_live,
         scan_resume_o => scan_resume, live_run_o => live_run, lz_first_o => lz_first,
         startup_o => live_startup,
         first_rdy_o => first_rdy);

   i_mount : entity work.mount_ctrl
      generic map (G_REMOUNT_CYC => 63)
      port map (
         clk_i => clk, live_i => live, lz_first_i => lz_first, first_rdy_i => first_rdy,
         fmt_op_i => wb_act, wb_act_i => wb_real, swap_evt_i => swap_d, motor_i => motor,
         u765_slock_i => u_dbg(2), u765_tlock_i => u_dbg(3), u765_idle_i => u_dbg(4),
         flush_o => mc_flush, remount_o => mc_remount, mnt_req_o => mnt_req);

   i_phys : entity work.floppy_phys
      generic map (G_CLK_HZ => CLK_HZ)
      port map (
         clk_i => clk, rst_i => rst, enable_i => phys_en, density_i => '1',
         seek_track_i => sc_seek_track, seek_start_i => sc_seek_start,
         busy_o => ph_busy, ready_o => ph_ready, error_o => ph_error,
         index_pulse_o => ph_idx, disk_in_o => ph_disk_in, write_prot_o => ph_wprot,
         track_o => ph_track,
         f_density_o => f_density, f_motora_o => f_motora, f_motorb_o => f_motorb,
         f_selecta_o => f_selecta, f_selectb_o => f_selectb, f_side1_o => f_side1,
         f_stepdir_o => f_stepdir, f_step_o => f_step, f_wdata_o => f_wdata, f_wgate_o => f_wgate,
         f_index_i => f_index, f_track0_i => f_track0, f_writeprotect_i => f_wp,
         f_diskchanged_i => f_dskchg, f_rdata_i => f_rdata);

   i_scan : entity work.floppy_scan
      generic map (G_TRACKS => 40, G_CLK_HZ => CLK_HZ)
      port map (
         clk_i => clk, rst_i => rst, enable_i => scan_en,
         phys_ready_i => ph_ready, phys_error_i => ph_error,
         seek_track_o => sc_seek_track, seek_start_o => sc_seek_start,
         mfm_restart_o => sc_mfm_restart, mfm_expect_o => sc_expect,
         fmt_mode_i => wb_act, fmt_start_o => sc_fmt_start, fmt_done_i => fmt_done,
         fmt_refused_i => fmt_refused, fmt_hold_i => copy_hold_sel, fmt_skip_i => fmt_skip,
         trk_last_i => trk_last_sel,
         disk_in_i => ph_disk_in,
         live_i => scan_live, phys_on_i => phys_en, resume_i => scan_resume,
         dance_req_i => '0',
         lz_req_i => lz_req, lz_trk_i => lz_trk, lz_rdy_o => lz_rdy, dbg_o => sc_dbg,
         lz_acc_o => lz_acc,
         lz_done_o => lz_done,
         mfm_done_i => mfm_done, mfm_count_i => mfm_count,
         mfm_id_track_i => x"00", mfm_id_sector_i => x"C1",
         scan_done_o => sc_done, no_disk_o => sc_nodisk, bad_tracks_o => sc_bad,
         sect_ref_o => sc_ref, cur_track_o => sc_cur_track,
         dsk_start_o => sc_dsk_start, dsk_one_start_o => sc_one_start,
         track_done_o => sc_trk_done, done_track_o => sc_done_track,
         pos_code_o => sc_pos, id_is_cpc_o => sc_idcpc);

   i_mask : entity work.req_mask
      generic map (G_CLK_HZ => CLK_HZ)
      port map (
         clk_main_i => clk, reset_hard_i => rst,
         u765_sd_rd => u_rd, u765_sd_wr => u_wr, u765_sd_lba => u_lba,
         floppy_tgt_b_i => '0', fdc_dly_i => "00",
         live_run => live_run, startup_i => live_startup, floppy_lz_rdy => lz_rdy, floppy_lz_done => lz_done,
         floppy_lz_acc => lz_acc,
         floppy_fmt_enable_i => wb_act, floppy_ready => ph_ready, ok_map => ok_map,
         swap_evt_i => swap_any,
         msk_sd_rd_o => msk_rd, msk_sd_wr_o => msk_wr,
         lz_req_o => lz_req, lz_trk_o => lz_trk, lz_cur_o => lz_cur,
         req_o => mk_req, state_o => mk_code, busy_o => mk_busy, idle_o => mk_idle,
         tlm_trkchg_o => t_trkchg, tlm_maskms_o => t_maskms, tlm_maskmx_o => t_maskmx,
         tlm_lbabad_o => t_lbabad, tlm_lzreq_o => t_lzreq, tlm_lzfail_o => t_lzfail,
         tlm_lzmax_o => t_lzmax);

   i_wbtrg : entity work.wb_trigger
      generic map (G_CLK_HZ => CLK_HZ, G_IDLE_MS => 500)
      port map (
         clk_i => clk, en_i => '1', write_i => wb_write_edge, pend_i => wb_pend, go_i => wb_go,
         done_i => wb_done_any, refused_i => '0', clr_i => swap_any,
         req_o => wb_req, fire_o => wb_fire, refused_o => wb_refused);

   wb_go <= '1' when (live_run = '0' or (lz_rdy = '1' and mk_idle = '1' and mk_req = '0' and
                                         ph_disk_in = '1' and ph_ready = '1')) else '0';
   wb_done_any <= sc_done and wb_req;       -- fin del recorrido de una reescritura automatica

   -- COPIADOR REAL, conectado igual que en main.vhd: hold/skip/trk_last solo mandan en modo copia
   i_copy : entity work.floppy_copy
      port map (
         clk_i => clk, rst_i => rst, enable_i => copy_en, mode_wb_i => '0',
         dirty_i => dirty, ok_i => ok_map,
         skip_o => copy_skip, wrote_o => copy_wrote, wrote_trk_o => copy_wrote_trk,
         tlm_blocked_o => copy_blk,
         buf_addr_o => copy_addr, buf_q_i => copy_q,
         hold_o => copy_hold, trk_last_o => copy_trk_last,
         track_i => sc_cur_track, scan_done_i => sc_done,
         w_sec_i => "0000", w_off_i => (others => '0'),
         w_nsec_o => cw_nsec, w_id_c_o => cw_c, w_id_h_o => cw_h, w_id_r_o => cw_r, w_id_n_o => cw_n,
         w_gap3_o => cw_gap3, w_noiam_o => cw_noiam, w_len_o => cw_len, w_dam_o => cw_dam,
         w_nodam_o => cw_nodam, w_badcrc_o => cw_badcrc, w_data_o => cw_data,
         busy_o => copy_busy, done_o => copy_done, refused_o => copy_refused,
         err_code_o => copy_err, tlm_trk_o => copy_tlm_trk);

   copy_hold_sel <= copy_hold when copy_en = '1' else '0';
   trk_last_sel  <= copy_trk_last when copy_en = '1' else trk_last;

   -- memoria de la imagen origen: respuesta en un ciclo
   copy_mem : process (clk)
   begin
      if rising_edge(clk) then
         copy_q <= img_byte(to_integer(unsigned(copy_addr)), img_tracks);
      end if;
   end process copy_mem;

   -- el "firmware": al terminar el recorrido desmarca la opcion de copia (con su latencia)
   copy_fw : process (clk)
      variable seen : integer := 0;
      variable lat  : natural := 0;
   begin
      if rising_edge(clk) then
         if copy_seq /= seen and copy_en = '0' then
            seen := copy_seq;
            copy_en <= '1';
            lat := 0;
         elsif copy_en = '1' and (sc_done = '1' or copy_refused = '1') then
            lat := lat + 1;
            if lat = 20 * CYC_MS then
               copy_en <= '0';
            end if;
         end if;
      end if;
   end process copy_fw;

   i_ident : entity work.disk_ident
      port map (
         clk_i => clk, rst_i => rst, phys_on_i => phys_en, ready_i => ph_ready,
         disk_in_i => ph_disk_in, dskchg_i => f_dskchg,
         evt_cold_o => ident_cold, evt_hot_o => ident_hot);

   i_u765 : entity work.u765_model
      port map (
         clk_i => clk, mounted_i => mc_remount, flush_i => mc_flush, ack_i => sh_ack,
         sd_rd_o => u_rd, sd_wr_o => u_wr, sd_lba_o => u_lba,
         cmd_seq_i => cmd_seq, cmd_trk_i => cmd_trk, cmd_wr_i => cmd_wr,
         cmd_done_o => cmd_done, cmd_fail_o => cmd_fail, dbg_o => u_dbg);

   --==============================================================================================
   -- Modelo de la unidad
   --==============================================================================================
   drive : process (clk)
      variable step_d  : std_logic := '1';
      variable idx_cnt : natural := 0;
      variable swap_seen : integer := 0;
      variable sel     : boolean;
      variable mot     : boolean;
   begin
      if rising_edge(clk) then
         sel := (f_selecta = '0');
         mot := (f_motora = '0');

         if step_d = '1' and f_step = '0' and sel then
            steps_total <= steps_total + 1;
            if f_stepdir = '1' then
               if drv_track > 0 then drv_track <= drv_track - 1; end if;
            else
               if drv_track < 79 then drv_track <= drv_track + 1; end if;
            end if;
            if disk_present = '1' then
               chg_latch <= '0';
            end if;
         end if;
         step_d := f_step;
         if swap_cnt /= swap_seen then
            swap_seen := swap_cnt;
            chg_latch <= '1';
         end if;

         if drv_track = 0 then f_track0 <= '0'; else f_track0 <= '1'; end if;

         if mot and sel and disk_present = '1' then
            if idx_cnt = 200 * CYC_MS - 1 then idx_cnt := 0; else idx_cnt := idx_cnt + 1; end if;
            if idx_cnt < 2 * CYC_MS then f_index <= '0'; else f_index <= '1'; end if;
         else
            idx_cnt := 0;
            f_index <= '1';
         end if;

         if sel and chg_latch = '1' then f_dskchg <= '0'; else f_dskchg <= '1'; end if;
      end if;
   end process drive;

   --==============================================================================================
   -- MFM + floppy_dsk reducidos
   --==============================================================================================
   mfm_stub : process (clk)
      variable cnt : natural := 0;
      variable run : boolean := false;
   begin
      if rising_edge(clk) then
         if sc_mfm_restart = '1' then
            mfm_done <= '0'; cnt := 0; run := true;
         elsif run then
            if disk_present = '1' and phys_en = '1' then
               cnt := cnt + 1;
               if cnt = 220 * CYC_MS then
                  mfm_done <= '1'; run := false;
               end if;
            end if;
         end if;
      end if;
   end process mfm_stub;

   dsk_stub : process (clk)
      variable t : integer;
      variable wd_seen : integer := 0;
      variable copy_d : std_logic := '0';
      variable uw_d   : std_logic := '0';
   begin
      if rising_edge(clk) then
         -- el CPC escribe: el u765 sube sd_wr (flanco) => pista sucia (dirty_proc de main.vhd)
         if u_wr(0) = '1' and uw_d = '0' then
            t := lba_track(to_integer(unsigned(u_lba)));
            if t >= 0 and t < 40 then dirty(t) <= '1'; end if;
         end if;
         uw_d := u_wr(0);
         if wdone_seq /= wd_seen then
            wd_seen := wdone_seq;
            dirty(wdone_trk) <= '0';
         end if;
         if sc_dsk_start = '1' then
            ok_map <= (others => '0');
         end if;
         if copy_mode = '1' and copy_d = '0' then
            ok_map <= (others => '0');      -- ok_clr: formateo/copia (main.vhd)
         end if;
         copy_d := copy_mode;
         if sc_trk_done = '1' then
            t := to_integer(unsigned(sc_done_track));
            if t < 40 then
               ok_map(t)  <= '1';
               buf_gen(t) <= cur_gen;       -- de que disquete es lo que acaba de entrar al buffer
            end if;
         end if;
         -- cambio de disquete: igual que dirty_proc de main.vhd (gana a lo anterior)
         if ident_cold = '1' or ident_hot = '1' then
            ok_map <= (others => '0');
            dirty  <= (others => '0');
         end if;
         swap_d <= swap_any;
      end if;
   end process dsk_stub;

   fmt_skip <= copy_skip when copy_en = '1' else
               '0' when copy_mode = '1' else
               '0' when (to_integer(unsigned(sc_cur_track)) < 40 and
                         dirty(to_integer(unsigned(sc_cur_track))) = '1' and
                         ok_map(to_integer(unsigned(sc_cur_track))) = '1') else '1';

   writer_stub : process (clk)
      variable cnt : natural := 0;
      variable run : boolean := false;
   begin
      if rising_edge(clk) then
         if wb_act = '0' then fmt_refused <= '0'; end if;
         if sc_fmt_start = '1' then
            fmt_done <= '0'; cnt := 0; run := true;
            if wp_on = '1' then
               fmt_refused <= '1';         -- disquete protegido: se niega (floppy_write)...
               run := false;               -- ...y NO escribe nada
            end if;
         elsif run then
            cnt := cnt + 1;
            if cnt = 215 * CYC_MS then
               fmt_done <= '1'; run := false;
               if to_integer(unsigned(sc_cur_track)) < 40 then
                  wdone_trk <= to_integer(unsigned(sc_cur_track));
                  wdone_seq <= wdone_seq + 1;
               end if;
            end if;
         end if;
      end if;
   end process writer_stub;

   --==============================================================================================
   -- Reescritura automatica (copia simplificada de wb_auto_proc de main.vhd) y formateo/copia
   --==============================================================================================
   -- borde de escritura del u765 (el que usa wb_trigger) y formateo/copia forzados por el guion
   force_proc : process (clk)
      variable uw_d : std_logic := '0';
      variable force_seen : integer := 0;
      variable fires : integer := 0;
   begin
      if rising_edge(clk) then
         if u_wr(0) = '1' and uw_d = '0' then
            wb_write_edge <= '1';
         else
            wb_write_edge <= '0';
         end if;
         uw_d := u_wr(0);
         if wb_fire = '1' then wb_runs <= wb_runs + 1; end if;

         if force_seq /= force_seen and force_act = '0' and wb_req = '0' then
            force_seen := force_seq;
            force_act  <= '1';
         elsif force_act = '1' and sc_done = '1' then
            force_act  <= '0';
         end if;
      end if;
   end process force_proc;

   --==============================================================================================
   -- El Shell y el DETECTOR DE BLOQUES SERVIDOS DE UN DISQUETE QUE YA NO ESTA
   --==============================================================================================
   shell : process (clk)
      variable cnt : natural := 0;
      variable lba : natural;
      variable t   : integer;
      variable nxt : boolean;
   begin
      if rising_edge(clk) then
         if (msk_rd(0) or msk_wr(0)) = '1' and sh_ack = '0' then
            cnt := cnt + 1;
            if cnt = 100 then
               sh_ack <= '1'; cnt := 0;
               -- M5021: durante el ARRANQUE del modo live no se puede servir nada (buffer en obras)
               if startup_ref = '1' then
                  report "FALLO: se sirvio el LBA " & integer'image(to_integer(unsigned(u_lba))) & " DURANTE EL ARRANQUE del modo live" severity error;
                  shell_err <= shell_err + 1;
               end if;
               -- se sirve el bloque AHORA: comprobar que es de este disquete y esta cargado
               if live_run = '1' then
                  lba := to_integer(unsigned(u_lba));
                  t   := lba_track(lba);
                  nxt := (lba > 0) and ((lba * 512 + 512) > (256 + (t + 1) * 4864)) and t < 39;
                  if t >= 0 and t < 40 then
                     if ok_map(t) = '1' then
                        if buf_gen(t) /= cur_gen then
                           report "FALLO: se sirvio el LBA " & integer'image(lba) & " (pista " &
                                  integer'image(t) & ") con datos de OTRO disquete" severity error;
                           shell_err <= shell_err + 1;
                        end if;
                     elsif not allow_unloaded then
                        report "FALLO: se sirvio el LBA " & integer'image(lba) & " (pista " &
                               integer'image(t) & ") SIN estar cargada" severity error;
                        shell_err <= shell_err + 1;
                     end if;
                  end if;
                  if nxt and (t + 1) < 40 then
                     if ok_map(t + 1) = '1' and buf_gen(t + 1) /= cur_gen then
                        report "FALLO: LBA " & integer'image(lba) & " pisa la pista " &
                               integer'image(t + 1) & " con datos de OTRO disquete" severity error;
                        shell_err <= shell_err + 1;
                     end if;
                  end if;
               end if;
            end if;
         elsif sh_ack = '1' then
            cnt := cnt + 1;
            if cnt = 100 then sh_ack <= '0'; cnt := 0; end if;
         else
            cnt := 0;
         end if;
      end if;
   end process shell;

   amsdos_motor : process (clk)
   begin
      if rising_edge(clk) then
         if motor_req = '1' and (now - last_access) <= 3 sec then
            motor <= '1';
         else
            motor <= '0';
         end if;
      end if;
   end process amsdos_motor;

   --==============================================================================================
   -- Vigilancia continua
   --==============================================================================================
   watch : process (clk)
      variable busy_cnt : natural := 0;
      variable msk_prev : std_logic := '0';
   begin
      if rising_edge(clk) then
         -- INVARIANTE DE SEGURIDAD DEL CDC: una vez que la mascara deja pasar una peticion, no
         -- puede retirarla antes del acuse.
         if msk_prev = '1' and (msk_rd(0) or msk_wr(0)) = '0' and
            (u_rd(0) or u_wr(0)) = '1' and sh_ack = '0' then
            report "VIGILANCIA: la mascara retiro una peticion ya liberada antes del acuse" severity error;
            watch_err <= watch_err + 1;
         end if;
         msk_prev := msk_rd(0) or msk_wr(0);

         if ident_cold = '1' then swaps_cold <= swaps_cold + 1; end if;
         if ident_hot  = '1' then swaps_hot  <= swaps_hot  + 1; end if;
         if live_run = '1' and wb_act = '0' and sc_dbg(3 downto 0) = "0110" and sc_done = '1' then
            busy_cnt := busy_cnt + 1;
            if busy_cnt > 100 and busy_cnt < 9999 then
               report "VIGILANCIA: floppy_scan se ha quedado en SC_DONE en modo live" severity error;
               watch_err <= watch_err + 1;
               busy_cnt := 9999;
            end if;
         else
            busy_cnt := 0;
         end if;
      end if;
   end process watch;

   count_mnt : process (clk)
      variable rm_d : std_logic := '0';
   begin
      if rising_edge(clk) then
         if mc_remount = '1' and rm_d = '0' then remounts <= remounts + 1; end if;
         rm_d := mc_remount;
         if mc_flush = '1' then flushes <= flushes + 1; end if;
      end if;
   end process count_mnt;

   --==============================================================================================
   -- El guion
   --==============================================================================================
   script : process

      procedure tick(n : natural) is
      begin
         for i in 1 to n loop wait until rising_edge(clk); end loop;
      end procedure;

      procedure wait_s(s : real) is
      begin
         tick(natural(s * real(CLK_HZ)));
      end procedure;

      -- Un comando del CPC sobre una pista (lectura o escritura): Track-Info + 4 sectores
      procedure cpc_cmd(t : natural; wr : boolean; variable took : out time; variable ok : out boolean) is
         variable t0 : time;
         variable d0, f0 : integer;
      begin
         t0 := now; d0 := cmd_done; f0 := cmd_fail;
         motor_req <= '1'; last_access <= now; tick(5);
         cmd_trk <= t;
         if wr then cmd_wr <= '1'; else cmd_wr <= '0'; end if;
         tick(2);
         cmd_seq <= cmd_seq + 1;
         wait until cmd_done /= d0 or cmd_fail /= f0 for 14 sec;
         ok := (cmd_done /= d0);
         took := now - t0;
         last_access <= now;
         tick(50);
      end procedure;

      procedure access_track(t : natural; variable took : out time) is
         variable ok : boolean;
      begin
         cpc_cmd(t, false, took, ok);
         if not ok then
            report "ERROR: el comando sobre la pista " & integer'image(t) & " no termino (u765 sin imagen lista?)" severity error;
            errors <= errors + 1;
         end if;
      end procedure;

      procedure cpc_write(t : natural; variable took : out time) is
         variable ok : boolean;
      begin
         cpc_cmd(t, true, took, ok);
         if not ok then
            report "ERROR: la escritura en la pista " & integer'image(t) & " no termino" severity error;
            errors <= errors + 1;
         end if;
      end procedure;

      procedure expect(cond : boolean; msg : string) is
      begin
         if not cond then
            report "FALLO: " & msg severity error;
            errors <= errors + 1;
         end if;
      end procedure;

      variable took : time;
      variable n0, n1 : integer;
   begin
      tick(20);

      ----------------------------------------------------------------------------------------
      report "S0 arranque del modo live: listo, pista 0 cargada, montaje completado y u765 libre";
      -- EL CPC LANZA UN CAT EN CUANTO SE ELIGE LA UNIDAD (antes de que el modo este listo):
      -- la peticion tiene que esperar al arranque y no servirse con el buffer en obras (M5021)
      motor_req <= '1'; last_access <= now; tick(5);
      cmd_trk <= 0; tick(2); cmd_seq <= cmd_seq + 1;
      wait until first_rdy = '1' for 8 sec;
      expect(lz_first = '0', "el arranque no se completo en 8 s");
      wait until cmd_done /= 0 or cmd_fail /= 0 for 10 sec;
      expect(cmd_done /= 0, "S0: el CAT lanzado durante el arranque no termino");
      wait_s(0.5);
      expect(lz_rdy = '1', "tras el arranque el secuenciador no esta libre");
      expect(ok_map(0) = '1', "tras el arranque la pista 0 no esta cargada");
      expect(sc_dbg(3 downto 0) = "1001", "el secuenciador no esta en SC_LIVE_IDLE tras el arranque");
      expect(remounts = 1, "el arranque debe provocar UN montaje (hubo " & integer'image(remounts) & ")");
      wait_s(1.0);
      expect(u_dbg(0) = '1', "tras el montaje el u765 no tiene la imagen lista");
      expect(u_dbg(2) = '0' and u_dbg(3) = '0', "tras el montaje el u765 se quedo con un cerrojo a 1");

      ----------------------------------------------------------------------------------------
      report "S1 CAT de la pista 0 (ya cargada): rapido, sin leer el disquete";
      access_track(0, took);
      report "    tardo " & time'image(took);
      expect(took < 1500 ms, "CAT de pista cargada tardo demasiado");

      ----------------------------------------------------------------------------------------
      report "S2 lectura de una pista NO cargada (la 5): se carga bajo demanda";
      expect(ok_map(5) = '0', "la pista 5 ya estaba cargada");
      access_track(5, took);
      report "    tardo " & time'image(took);
      expect(ok_map(5) = '1', "la pista 5 no quedo cargada");
      expect(took < 3 sec, "la carga de la pista 5 tardo mas de 3 s");
      expect(lz_rdy = '1', "tras la carga el secuenciador no vuelve a reposo");

      ----------------------------------------------------------------------------------------
      report "S3 mecanica parada (>8 s) y luego acceso a una pista ya cargada";
      wait_s(9.0);
      expect(phys_en = '0', "la mecanica no se paro tras el tiempo de gracia");
      n0 := swaps_cold + swaps_hot;
      access_track(5, took);
      report "    tardo " & time'image(took);
      expect(swaps_cold + swaps_hot = n0, "arranque en frio SIN cambio de disquete genero un evento");
      expect(ok_map(5) = '1', "el arranque en frio perdio la pista 5 sin cambio de disquete");
      expect(took < 4 sec, "acceso en frio tardo mas de 4 s");

      ----------------------------------------------------------------------------------------
      report "S4 CAMBIO EN CALIENTE: se saca y se mete otro disquete con la mecanica girando";
      motor_req <= '1'; last_access <= now; wait_s(0.5);
      expect(phys_en = '1', "S4 requiere la mecanica encendida");
      n0 := swaps_hot;
      disk_present <= '0'; swap_cnt <= swap_cnt + 1;
      wait_s(1.2);
      expect(swaps_hot > n0, "no se detecto la retirada del disquete");
      expect(ok_map = (ok_map'range => '0'), "la retirada no vacio el mapa");
      disk_present <= '1'; swap_cnt <= swap_cnt + 1;
      wait_s(1.0);
      access_track(0, took);
      report "    tardo " & time'image(took);
      expect(ok_map(0) = '1', "tras el cambio la pista 0 no se recargo");
      expect(took < 3500 ms, "el CAT tras el cambio tardo mas de 3,5 s");
      expect(lz_rdy = '1', "tras el cambio el secuenciador no vuelve a reposo");

      ----------------------------------------------------------------------------------------
      report "S5 CAMBIO EN FRIO: se espera a que pare el motor y se cambia el disquete";
      wait_s(9.0);
      expect(phys_en = '0', "S5: la mecanica no se paro");
      n0 := swaps_cold;
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(0.5);
      access_track(0, took);
      report "    tardo " & time'image(took);
      expect(swaps_cold > n0, "el cambio en frio no se detecto");
      expect(ok_map(0) = '1', "tras el cambio en frio la pista 0 no se recargo");
      expect(took < 5 sec, "CAT tras cambio en frio tardo mas de 5 s");

      ----------------------------------------------------------------------------------------
      report "S6 TRES CAMBIOS SEGUIDOS SIN PASOS DE CABEZA (el fallo de M5014..M5017)";
      for k in 1 to 3 loop
         wait_s(0.5);                  -- un humano no saca el disquete en el mismo instante que acaba un comando
         n0 := swaps_cold + swaps_hot;
         disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.2);
         disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
         access_track(0, took);
         report "    cambio " & integer'image(k) & ": tardo " & time'image(took);
         expect(swaps_cold + swaps_hot > n0, "cambio " & integer'image(k) & " no detectado");
         expect(ok_map(0) = '1', "cambio " & integer'image(k) & ": pista 0 no recargada");
      end loop;

      ----------------------------------------------------------------------------------------
      report "S7 ESCRITURA: el CPC escribe en la pista 0 y la reescritura termina sola";
      n0 := wb_runs; n1 := remounts;
      cpc_write(0, took);
      wait until wb_act = '1' for 6 sec;
      expect(wb_act = '1' or wb_runs > n0, "la reescritura no arranco en 6 s");
      wait until wb_act = '0' for 15 sec;
      expect(wb_act = '0', "la reescritura no termino en 15 s");
      wait_s(1.0);
      expect(dirty(0) = '0', "la reescritura no dejo la pista 0 como escrita");
      expect(lz_rdy = '1', "tras la reescritura el secuenciador no vuelve a reposo");
      expect(ok_map(0) = '1', "la reescritura vacio el mapa");
      expect(sc_dbg(3 downto 0) = "1001", "tras la reescritura el secuenciador no esta en SC_LIVE_IDLE");
      expect(remounts = n1, "una reescritura NO debe provocar un montaje");

      ----------------------------------------------------------------------------------------
      report "S8 DESPUES DE ESCRIBIR, cambio de disquete en caliente y en frio (el fallo del usuario)";
      motor_req <= '1'; last_access <= now; wait_s(0.5);
      n0 := swaps_cold + swaps_hot;
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.2);
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
      access_track(0, took);
      expect(swaps_cold + swaps_hot > n0, "tras escribir, el cambio en caliente no se detecto");
      expect(ok_map(0) = '1', "tras escribir y cambiar la pista 0 no se recargo");
      wait_s(9.0);
      n0 := swaps_cold + swaps_hot;
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(0.5);
      access_track(0, took);
      expect(swaps_cold + swaps_hot > n0, "tras escribir, el cambio en frio no se detecto");

      ----------------------------------------------------------------------------------------
      report "S9 SAVE EN EL DISCO NUEVO: la reescritura vuelve a funcionar tras un cambio";
      n0 := wb_runs;
      cpc_write(0, took);
      wait until wb_runs > n0 for 8 sec;
      expect(wb_runs > n0, "tras el cambio de disquete la reescritura no arranca");
      wait until wb_act = '0' for 15 sec;
      expect(wb_act = '0', "tras el cambio de disquete la reescritura no termina");
      wait_s(1.0);
      expect(dirty(0) = '0', "SAVE tras el cambio: la pista sigue sucia (LED amarillo para siempre)");

      ----------------------------------------------------------------------------------------
      report "S10 PETICION DE UNA PISTA SIN CARGAR DURANTE UNA REESCRITURA";
      n0 := wb_runs;
      cpc_write(0, took);
      wait until wb_act = '1' for 6 sec;
      expect(wb_act = '1', "S10: la reescritura no arranco");
      access_track(9, took);
      report "    la pista 9 tardo " & time'image(took) & " (con una reescritura en marcha)";
      expect(ok_map(9) = '1', "S10: la pista 9 no se cargo");
      expect(took < 7 sec, "S10: la peticion espero demasiado");
      wait until wb_act = '0' for 15 sec;
      expect(wb_act = '0', "S10: la reescritura no termino");

      ----------------------------------------------------------------------------------------
      report "S11 SIN DISQUETE: la peticion no se cuelga y el modo sigue vivo despues";
      motor_req <= '1'; last_access <= now; wait_s(0.3);
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.2);
      allow_unloaded <= true;          -- con la unidad vacia es inevitable servir algo tras el tope
      access_track(7, took);
      report "    con la unidad vacia el comando tardo " & time'image(took);
      expect(took < 14 sec, "S11: la peticion sin disquete se colgo");
      wait_s(4.0);                     -- la recarga automatica de Track-Info tambien vence a los 3,5 s
      allow_unloaded <= false;
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(2.0);
      access_track(7, took);
      report "    con el disquete de vuelta tardo " & time'image(took);
      expect(ok_map(7) = '1', "S11: tras volver el disquete la pista 7 no se cargo");

      ----------------------------------------------------------------------------------------
      report "S12 CAT repetido: nada tarda mas de 1,5 s con todo cargado y la mecanica girando";
      for k in 1 to 5 loop
         access_track(0, took);
         expect(took < 1500 ms, "S12: CAT lento con todo cargado");
         wait_s(0.3);
      end loop;

      ----------------------------------------------------------------------------------------
      report "S13 FORMATEO / COPIA DE TODO EL DISCO seguido de CAT (el fallo de M5013)";
      motor_req <= '1'; last_access <= now; wait_s(0.3);
      n1 := remounts;
      force_seq <= force_seq + 1;
      wait until wb_act = '1' for 3 sec;
      expect(wb_act = '1', "S13: la operacion no arranco");
      wait until wb_act = '0' for 30 sec;
      expect(wb_act = '0', "S13: la operacion de 40 pistas no termino en 30 s");
      wait_s(1.5);
      expect(lz_rdy = '1', "S13: tras la operacion el secuenciador no esta libre");
      -- (la pista 0 puede haberse recargado ya: el montaje la pide)
      expect(ok_map(5) = '0' and ok_map(9) = '0' and ok_map(7) = '0', "S13: el mapa no se vacio tras formatear");
      expect(remounts = n1 + 1, "S13: debe haber UN montaje tras formatear (hubo " & integer'image(remounts - n1) & ")");
      expect(u_dbg(0) = '1', "S13: tras el montaje el u765 no tiene la imagen lista");
      expect(u_dbg(2) = '0' and u_dbg(3) = '0', "S13: el u765 quedo con un cerrojo a 1 (el bloqueo de M5013)");
      access_track(0, took);
      report "    el primer CAT tras la operacion tardo " & time'image(took);
      expect(ok_map(0) = '1', "S13: tras la operacion la pista 0 no se cargo");
      expect(took < 5 sec, "S13: el CAT tras la operacion tardo mas de 5 s");
      access_track(3, took);
      expect(ok_map(3) = '1', "S13: tras la operacion la pista 3 no se cargo");
      wait_s(0.5);
      n0 := swaps_cold + swaps_hot;
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.2);
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
      access_track(0, took);
      expect(swaps_cold + swaps_hot > n0, "S13: tras formatear el cambio de disquete no se detecta");
      expect(ok_map(0) = '1', "S13: tras formatear y cambiar la pista 0 no se recargo");

      ----------------------------------------------------------------------------------------
      report "S13b COPIA REAL (floppy_copy) de una imagen de 43 pistas, seguida de CAT";
      wait_s(0.5);
      motor_req <= '1'; last_access <= now; wait_s(0.3);
      n1 := remounts;
      copy_seq <= copy_seq + 1;
      wait until wb_act = '1' for 3 sec;
      expect(wb_act = '1', "S13b: la copia no arranco");
      wait until wb_act = '0' for 60 sec;
      expect(wb_act = '0', "S13b: la copia de 43 pistas no termino en 60 s");
      expect(copy_refused = '0', "S13b: floppy_copy rechazo la imagen (codigo " & integer'image(to_integer(unsigned(copy_err))) & ")");
      wait_s(2.0);
      expect(lz_rdy = '1', "S13b: tras la copia el secuenciador no esta libre");
      expect(remounts = n1 + 1, "S13b: debe haber UN montaje tras copiar (hubo " & integer'image(remounts - n1) & ")");
      expect(u_dbg(0) = '1' and u_dbg(2) = '0' and u_dbg(3) = '0', "S13b: el u765 quedo atascado tras copiar");
      expect(sc_dbg(3 downto 0) = "1001", "S13b: el secuenciador no esta en SC_LIVE_IDLE tras copiar");
      access_track(0, took);
      report "    el primer CAT tras copiar tardo " & time'image(took);
      expect(ok_map(0) = '1', "S13b: tras la copia la pista 0 no se cargo");
      expect(took < 6 sec, "S13b: el CAT tras la copia tardo mas de 6 s");
      access_track(3, took);
      expect(ok_map(3) = '1', "S13b: tras la copia la pista 3 no se cargo");
      ----------------------------------------------------------------------------------------
      report "S14 RESET HARD sin apagar y despues cambio de disquete (el fallo del usuario)";
      motor_req <= '1'; last_access <= now; wait_s(0.3);
      rst <= '1'; wait_s(0.00002); rst <= '0';
      wait_s(4.0);
      access_track(0, took);
      report "    el CAT tras el reset tardo " & time'image(took);
      expect(took < 6 sec, "S14: CAT tras el reset tardo mas de 6 s");
      expect(lz_rdy = '1', "S14: tras el reset el secuenciador no esta libre");
      n0 := swaps_cold + swaps_hot;
      motor_req <= '1'; last_access <= now; wait_s(0.5);
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.2);
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
      access_track(0, took);
      expect(swaps_cold + swaps_hot > n0, "S14: tras el reset el cambio de disquete no se detecta");
      expect(ok_map(0) = '1', "S14: tras el reset y el cambio la pista 0 no se recargo");
      wait_s(9.0);
      n0 := swaps_cold + swaps_hot;
      disk_present <= '0'; swap_cnt <= swap_cnt + 1; wait_s(1.0);
      disk_present <= '1'; swap_cnt <= swap_cnt + 1; wait_s(0.5);
      access_track(0, took);
      expect(swaps_cold + swaps_hot > n0, "S14: tras el reset el cambio EN FRIO no se detecta");

      ----------------------------------------------------------------------------------------
      report "S16 DISQUETE PROTEGIDO CONTRA ESCRITURA: un intento, sin bucle, y la mecanica se para";
      motor_req <= '1'; last_access <= now; wait_s(0.3);
      wp_on <= '1';
      n0 := wb_runs; n1 := steps_total;
      cpc_write(0, took);
      wait_s(8.0);
      report "    intentos de reescritura: " & integer'image(wb_runs - n0) &
             "   pasos de cabeza: " & integer'image(steps_total - n1);
      expect(wb_runs - n0 <= 2, "S16: la reescritura se reintenta en bucle con el disquete protegido");
      expect(steps_total - n1 < 400, "S16: la cabeza no para de moverse con el disquete protegido");
      expect(dirty(0) = '1', "S16: la pista deberia seguir pendiente (no se pudo escribir)");
      wait_s(7.0);
      expect(phys_en = '0', "S16: la mecanica sigue encendida por una escritura imposible");
      expect(wb_act = '0', "S16: la reescritura sigue activa");
      -- se quita la pestana y el CPC vuelve a escribir: ahora si
      wp_on <= '0';
      n0 := wb_runs;
      cpc_write(0, took);
      wait until wb_runs > n0 for 8 sec;
      expect(wb_runs > n0, "S16: sin la pestana la reescritura no se reintento");
      wait until wb_act = '0' for 15 sec;
      wait_s(1.0);
      expect(dirty(0) = '0', "S16: sin la pestana la pista sigue sucia");

      ----------------------------------------------------------------------------------------
      report "S15 el u765 NO se queda con un cerrojo en todo el recorrido: image_ready alto y sin cerrojos";
      wait_s(1.0);
      expect(u_dbg(0) = '1', "S15: image_ready bajo al final");
      expect(u_dbg(2) = '0' and u_dbg(3) = '0', "S15: cerrojo del u765 a 1 al final");
      expect(cmd_fail = 0, "S15: algun comando del CPC fue abandonado (u765 sin imagen lista)");

      ----------------------------------------------------------------------------------------
      tick(5);      -- deja que los contadores de errores (senales) se actualicen antes de resumir
      report "errores totales: " & integer'image(errors + watch_err + shell_err) &
             "   montajes: " & integer'image(remounts) & "   flush: " & integer'image(flushes);
      if errors + watch_err + shell_err = 0 then
         report "tb_live: TODAS LAS PRUEBAS OK" severity note;
      else
         report "tb_live: HAY FALLOS" severity failure;
      end if;
      finish <= true;
      wait;
   end process script;

end architecture sim;
