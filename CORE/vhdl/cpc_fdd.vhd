----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: cpc_fdd - la disquetera interna del MEGA65 como unidad del CPC
--
-- Junta la mecanica (floppy_phys: motor, seleccion, pasos, recalibrado) con fdc_phys (lectura,
-- escritura y formateo por sectores). El u765 (parche M5100) habla con esto por ph_*.
--
--   * MOTOR: gira mientras el CPC tenga el suyo encendido (&FA7E), o mientras haya una
--     peticion en curso (una escritura no se corta nunca a medias). Al pararse, floppy_phys
--     pierde la posicion y recalibra en el siguiente arranque; fdc_phys vacia el buffer.
--   * CABEZA: sigue a head_tgt_o de fdc_phys (el cilindro de la peticion en curso; en reposo
--     el cilindro presente del u765, asi el SEEK del CPC se oye cuando lo da).
--   * RECALIBRADO a peticion de fdc_phys (vio ID de otro cilindro): se retiene hasta que la
--     mecanica lo acepta.
--   * DSKCHG: la linea solo se borra con un PASO con disquete dentro. Si sigue activa con la
--     mecanica girando y con un indice nuevo (hay disquete), se da un paso de ida y vuelta. Como
--     mucho DOS por cambio de disquete: si la linea no se borra, no se convierte en un bucle (la
--     leccion de M5017). Sin borrarla todo funciona igual, solo que cada peticion relee la
--     pista.
--   * ready_o para el u765: hay indice (disquete girando).
--
-- Licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_fdd is
generic (
   G_CLK_HZ     : natural := 64_000_000;
   G_FMT_TRACKS : natural := 40
);
port (
   clk_i        : in  std_logic;
   rst_i        : in  std_logic;
   enable_i     : in  std_logic;                      -- la disquetera fisica esta elegida
   cpc_motor_i  : in  std_logic;                      -- el motor del CPC

   -- u765
   ph_req_i     : in  std_logic;
   ph_op_i      : in  std_logic_vector(1 downto 0);
   ph_c_i       : in  std_logic_vector(7 downto 0);
   ph_h_i       : in  std_logic_vector(7 downto 0);
   ph_r_i       : in  std_logic_vector(7 downto 0);
   ph_n_i       : in  std_logic_vector(7 downto 0);
   ph_side_i    : in  std_logic;
   ph_pcn_i     : in  std_logic_vector(7 downto 0);
   ph_done_o    : out std_logic;
   ph_err_o     : out std_logic_vector(15 downto 0);
   ph_deleted_o : out std_logic;
   ph_id_o      : out std_logic_vector(31 downto 0);
   ph_addr_i    : in  std_logic_vector(8 downto 0);
   ph_q_o       : out std_logic_vector(7 downto 0);
   ph_del_i     : in  std_logic;                      -- WRITE DELETED
   ph_we_i      : in  std_logic;                      -- byte a grabar (en ph_addr_i)
   ph_wd_i      : in  std_logic_vector(7 downto 0);
   ph_ffirst_i  : in  std_logic := '0';               -- FORMAT: primer ID
   ph_flast_i   : in  std_logic := '0';               -- FORMAT: ultimo ID (graba la pista)
   ph_fgap_i    : in  std_logic_vector(7 downto 0) := x"52";
   ph_ffill_i   : in  std_logic_vector(7 downto 0) := x"E5";
   ready_o      : out std_logic;                      -- hay disquete girando (para el u765)

   -- las utilidades del menu (fdd_util): FORMAT y COPY de la imagen de la otra unidad
   util_fmt_i   : in  std_logic := '0';
   util_copy_i  : in  std_logic := '0';
   util_active_o  : out std_logic;
   util_done_o    : out std_logic;
   util_refused_o : out std_logic;
   util_nodisk_o  : out std_logic;
   util_bad_o     : out std_logic;
   util_wrote_o   : out std_logic;
   buf_addr_o   : out std_logic_vector(17 downto 0);  -- el buffer de montaje de la otra unidad
   buf_q_i      : in  std_logic_vector(7 downto 0) := (others => '0');
   wp_o         : out std_logic;                      -- protegido

   -- estado
   spin_o       : out std_logic;                      -- la mecanica gira
   busy_o       : out std_logic;                      -- peticion en curso
   error_o      : out std_logic;                      -- recalibrado fallido (sin pista 0)
   stat_o       : out std_logic_vector(255 downto 0);

   -- la disquetera
   f_density_o  : out std_logic;
   f_motora_o   : out std_logic;
   f_motorb_o   : out std_logic;
   f_selecta_o  : out std_logic;
   f_selectb_o  : out std_logic;
   f_side1_o    : out std_logic;
   f_stepdir_o  : out std_logic;
   f_step_o     : out std_logic;
   f_wdata_o    : out std_logic;
   f_wgate_o    : out std_logic;
   f_index_i    : in  std_logic;
   f_track0_i   : in  std_logic;
   f_writeprotect_i : in std_logic;
   f_diskchanged_i  : in std_logic;
   f_rdata_i    : in  std_logic
);
end entity cpc_fdd;

architecture rtl of cpc_fdd is

   constant C_SEL_OK : natural := (G_CLK_HZ / 1_000_000) * 20;   -- 20 us seleccionada

   signal phys_en    : std_logic;
   signal fdc_busy   : std_logic;
   signal h_ready    : std_logic;
   signal h_cyl      : std_logic_vector(6 downto 0);
   signal disk_in    : std_logic;
   signal sel_cnt    : natural range 0 to C_SEL_OK := 0;
   signal sel_ok     : std_logic := '0';
   signal idx_m, idx_s, chg_m, chg_s : std_logic := '1';
   signal fdc_tgt    : std_logic_vector(6 downto 0);
   signal fdc_recal  : std_logic;
   signal recal_pend : std_logic := '0';
   signal recal_go   : std_logic := '0';
   signal seek_go    : std_logic := '0';
   signal seek_tgt   : std_logic_vector(6 downto 0) := (others => '0');
   signal holdoff    : natural range 0 to 7 := 0;
   signal dance      : std_logic := '0';
   signal dance_tgt  : std_logic_vector(6 downto 0) := (others => '0');
   signal dance_n    : natural range 0 to 2 := 0;
   signal tgt_eff    : std_logic_vector(6 downto 0);
   signal fdc_chg    : std_logic;
   signal idx_pulse  : std_logic;
   signal idx_new    : std_logic := '0';

   -- el arbitro: u765 o utilidad, una peticion cada vez
   signal a_req      : std_logic := '0';
   signal a_done     : std_logic;
   signal fly        : std_logic := '0';
   signal own_u      : std_logic := '1';
   signal u_tog, u_done, t_tog, t_done : std_logic := '0';
   signal a_op       : std_logic_vector(1 downto 0);
   signal a_c, a_h, a_r, a_n, a_pcn, a_fgap, a_ffill : std_logic_vector(7 downto 0);
   signal a_side, a_del, a_ffirst, a_flast : std_logic;
   signal a_we       : std_logic;
   signal a_waddr    : std_logic_vector(8 downto 0);
   signal a_wd       : std_logic_vector(7 downto 0);
   signal ut_active  : std_logic;
   signal ut_req     : std_logic;
   signal ut_op      : std_logic_vector(1 downto 0);
   signal ut_c, ut_h, ut_r, ut_n, ut_pcn, ut_fgap, ut_ffill : std_logic_vector(7 downto 0);
   signal ut_side, ut_del, ut_ffirst, ut_flast : std_logic;
   signal ut_we      : std_logic;
   signal ut_waddr   : std_logic_vector(8 downto 0);
   signal ut_wd      : std_logic_vector(7 downto 0);
   signal fdc_err    : std_logic_vector(15 downto 0);

   -- el u765 ve la unidad lista mientras hay indice, y los 2 s del arranque (AMSDOS da la
   -- primera orden ~1 s despues de encender el motor; sin disquete esa orden acaba en MA)
   constant C_GRACE  : natural := G_CLK_HZ * 2;
   signal grace_cnt  : natural range 0 to C_GRACE := 0;

   attribute async_reg : string;
   attribute async_reg of idx_m, idx_s, chg_m, chg_s : signal is "true";

begin

   -- la mecanica gira con el motor del CPC, con una peticion en curso y con una utilidad
   phys_en <= enable_i and (cpc_motor_i or fdc_busy or ut_active);
   spin_o  <= phys_en;
   busy_o  <= fdc_busy;
   ready_o <= '1' when phys_en = '1' and ut_active = '0' and (disk_in = '1' or grace_cnt /= 0) else '0';
   util_active_o <= ut_active;

   i_mech : entity work.floppy_phys
      generic map (
         G_CLK_HZ         => G_CLK_HZ
      )
      port map (
         clk_i            => clk_i,
         rst_i            => rst_i,
         enable_i         => phys_en,
         density_i        => '1',                 -- M4041: el que funciona en esta mecanica
         seek_track_i     => seek_tgt,
         seek_start_i     => seek_go,
         recal_i          => recal_go,
         busy_o           => open,
         ready_o          => h_ready,
         error_o          => error_o,
         index_pulse_o    => idx_pulse,
         disk_in_o        => disk_in,
         write_prot_o     => open,
         track_o          => h_cyl,
         f_density_o      => f_density_o,
         f_motora_o       => f_motora_o,
         f_motorb_o       => f_motorb_o,
         f_selecta_o      => f_selecta_o,
         f_selectb_o      => f_selectb_o,
         f_side1_o        => open,                -- la cara la pone fdc_phys
         f_stepdir_o      => f_stepdir_o,
         f_step_o         => f_step_o,
         f_wdata_o        => open,                -- la escritura la hace fdc_phys
         f_wgate_o        => open,
         f_index_i        => f_index_i,
         f_track0_i       => f_track0_i,
         f_writeprotect_i => f_writeprotect_i,
         f_diskchanged_i  => f_diskchanged_i,
         f_rdata_i        => f_rdata_i
      ); -- i_mech

   i_fdc : entity work.fdc_phys
      generic map (
         G_CLK_HZ     => G_CLK_HZ
      )
      port map (
         clk_i        => clk_i,
         rst_i        => rst_i,
         enable_i     => enable_i,
         f_rdata_i    => f_rdata_i,
         f_wprot_i    => f_writeprotect_i,
         f_side1_o    => f_side1_o,
         f_wdata_o    => f_wdata_o,
         f_wgate_o    => f_wgate_o,
         sel_ok_i     => sel_ok,
         idx_n_i      => idx_s,
         chg_n_i      => chg_s,
         motor_i      => phys_en,
         head_cyl_i   => h_cyl,
         head_ready_i => h_ready,
         recal_o      => fdc_recal,
         head_tgt_o   => fdc_tgt,
         req_i        => a_req,
         req_op_i     => a_op,
         req_c_i      => a_c,
         req_h_i      => a_h,
         req_r_i      => a_r,
         req_n_i      => a_n,
         req_side_i   => a_side,
         req_pcn_i    => a_pcn,
         done_o       => a_done,
         err_o        => fdc_err,
         deleted_o    => ph_deleted_o,
         id_o         => ph_id_o,
         buf_addr_i   => ph_addr_i,
         buf_q_o      => ph_q_o,
         req_del_i    => a_del,
         wbuf_we_i    => a_we,
         wbuf_addr_i  => a_waddr,
         wbuf_wd_i    => a_wd,
         req_ffirst_i => a_ffirst,
         req_flast_i  => a_flast,
         req_fgap_i   => a_fgap,
         req_ffill_i  => a_ffill,
         wp_o         => wp_o,
         chg_o        => fdc_chg,
         busy_o       => fdc_busy,
         stat_o       => stat_o
      ); -- i_fdc

   ph_err_o <= fdc_err;
   ph_done_o <= u_done;

   i_util : entity work.fdd_util
      generic map (
         G_FMT_TRACKS => G_FMT_TRACKS
      )
      port map (
         clk_i      => clk_i,
         rst_i      => rst_i,
         fmt_i      => util_fmt_i,
         copy_i     => util_copy_i,
         active_o   => ut_active,
         done_o     => util_done_o,
         refused_o  => util_refused_o,
         nodisk_o   => util_nodisk_o,
         bad_o      => util_bad_o,
         wrote_o    => util_wrote_o,
         track_o    => open,
         buf_addr_o => buf_addr_o,
         buf_q_i    => buf_q_i,
         req_o      => ut_req,
         op_o       => ut_op,
         c_o        => ut_c,
         h_o        => ut_h,
         r_o        => ut_r,
         n_o        => ut_n,
         side_o     => ut_side,
         pcn_o      => ut_pcn,
         del_o      => ut_del,
         ffirst_o   => ut_ffirst,
         flast_o    => ut_flast,
         fgap_o     => ut_fgap,
         ffill_o    => ut_ffill,
         done_i     => t_done,
         err_i      => fdc_err,
         we_o       => ut_we,
         waddr_o    => ut_waddr,
         wd_o       => ut_wd
      ); -- i_util

   -- EL ARBITRO. fdc_phys atiende una peticion cada vez, con su propio conmutador (a_req). Una
   -- peticion del u765 o de la utilidad se le pasa cuando no hay otra en vuelo; su respuesta
   -- vuelve solo a quien la hizo (u_done / t_done). Mientras una utilidad trabaja, el u765 ve la
   -- unidad NO lista (ready_o) y no pide nada; si tenia una en vuelo al empezar, espera.
   -- Los campos van multiplexados por own_u, que no cambia con una peticion en vuelo.
   a_op     <= ph_op_i     when own_u = '1' else ut_op;
   a_c      <= ph_c_i      when own_u = '1' else ut_c;
   a_h      <= ph_h_i      when own_u = '1' else ut_h;
   a_r      <= ph_r_i      when own_u = '1' else ut_r;
   a_n      <= ph_n_i      when own_u = '1' else ut_n;
   a_side   <= ph_side_i   when own_u = '1' else ut_side;
   a_pcn    <= ph_pcn_i    when own_u = '1' else ut_pcn;
   a_del    <= ph_del_i    when own_u = '1' else ut_del;
   a_ffirst <= ph_ffirst_i when own_u = '1' else ut_ffirst;
   a_flast  <= ph_flast_i  when own_u = '1' else ut_flast;
   a_fgap   <= ph_fgap_i   when own_u = '1' else ut_fgap;
   a_ffill  <= ph_ffill_i  when own_u = '1' else ut_ffill;
   -- el buffer de escritura: del u765, salvo con una utilidad en marcha
   a_we     <= ph_we_i     when ut_active = '0' else ut_we;
   a_waddr  <= ph_addr_i   when ut_active = '0' else ut_waddr;
   a_wd     <= ph_wd_i     when ut_active = '0' else ut_wd;

   p_arb : process (clk_i)
   begin
      if rising_edge(clk_i) then
         if fly = '1' then
            if a_done = a_req then
               fly <= '0';
               if own_u = '1' then
                  u_done <= u_tog;
               else
                  t_done <= t_tog;
               end if;
            end if;
         elsif ut_active = '1' and ut_req /= t_done then
            own_u <= '0';
            t_tog <= ut_req;
            a_req <= not a_req;
            fly   <= '1';
         elsif ut_active = '0' and ph_req_i /= u_done then
            own_u <= '1';
            u_tog <= ph_req_i;
            a_req <= not a_req;
            fly   <= '1';
         elsif ut_active = '0' then
            own_u <= '1';                          -- en reposo la cabeza sigue al u765
         end if;

         -- el margen de arranque del ready
         if phys_en = '0' then
            grace_cnt <= C_GRACE;
         elsif grace_cnt /= 0 then
            grace_cnt <= grace_cnt - 1;
         end if;
      end if;
   end process p_arb;

   tgt_eff <= dance_tgt when dance = '1' else fdc_tgt;
   p_head : process (clk_i)
   begin
      if rising_edge(clk_i) then
         idx_m <= f_index_i;        idx_s <= idx_m;
         chg_m <= f_diskchanged_i;  chg_s <= chg_m;

         -- seleccionada hace 20 us: las lineas de la unidad valen
         if phys_en = '0' then
            sel_cnt <= 0;
            sel_ok  <= '0';
         elsif sel_cnt = C_SEL_OK then
            sel_ok <= '1';
         else
            sel_cnt <= sel_cnt + 1;
         end if;

         seek_go  <= '0';
         recal_go <= '0';
         if holdoff /= 0 then
            holdoff <= holdoff - 1;
         end if;
         if fdc_recal = '1' then
            recal_pend <= '1';
         end if;
         -- El paso de ida y vuelta solo con un indice NUEVO desde el anterior: recien sacado el
         -- disquete, disk_in tarda 500 ms en caer y sin esto se gastaban los dos intentos sin
         -- disco dentro (visto en simulacion). Y la cuenta se rearma cuando la linea se borra:
         -- cada cambio de disquete tiene sus dos intentos.
         if idx_pulse = '1' then
            idx_new <= '1';
         end if;
         if chg_s = '1' then
            dance_n <= 0;
         end if;

         if phys_en = '0' then
            recal_pend <= '0';
            idx_new    <= '0';
            dance      <= '0';
            dance_n    <= 0;
         elsif h_ready = '1' and holdoff = 0 then
            if recal_pend = '1' then
               recal_go   <= '1';
               recal_pend <= '0';
               holdoff    <= 7;
            elsif dance = '1' and h_cyl = dance_tgt then
               dance <= '0';                       -- ida hecha: ahora la vuelta (tgt_eff)
            elsif dance = '0' and chg_s = '0' and sel_ok = '1' and idx_new = '1' and fdc_busy = '0' and
                  dance_n /= 2 then
               dance   <= '1';
               dance_n <= dance_n + 1;
               idx_new <= '0';
               if unsigned(h_cyl) < 83 then
                  dance_tgt <= std_logic_vector(unsigned(h_cyl) + 1);
               else
                  dance_tgt <= std_logic_vector(unsigned(h_cyl) - 1);
               end if;
            elsif h_cyl /= tgt_eff then
               seek_tgt <= tgt_eff;
               seek_go  <= '1';
               holdoff  <= 7;
            end if;
         end if;
      end if;
   end process p_head;

end architecture rtl;
