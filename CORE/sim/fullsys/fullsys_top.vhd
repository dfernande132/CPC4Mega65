----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.7, auditoria A2-17): top de la simulacion del sistema completo
--
-- main.vhd entero (CPC, CPC+, Dandanator, ROMs, SNA, disquetera) y el cargador de cartuchos
-- real (cpc_cart.vhd), cableados como en mega65.vhd. Lo que en el MEGA65 hace el framework lo
-- hace sim.cpp desde fuera:
--   - el bus de dispositivos de QNICE (q_*): carga de ROMs, cartuchos, Dandanator y SNA con
--     el mismo protocolo CSR que el firmware (M2M/rom/crts-and-roms.asm);
--   - la HyperRAM (hr_*): un modelo Avalon con rafagas, servido desde C++;
--   - el teclado del MEGA65 (kb_*), los joysticks y el video/audio de salida.
-- La cinta (cpc_tape) y la disquetera fisica no estan: la cinta comparte la HyperRAM con un
-- arbitro que aqui no hace falta, y la disquetera necesita un modelo de la mecanica.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.globals.all;

entity fullsys_top is
   port (
      clk_main      : in  std_logic;     -- 64 MHz
      clk_qnice     : in  std_logic;     -- 50 MHz
      clk_hr        : in  std_logic;     -- 100 MHz
      reset_hard    : in  std_logic;     -- dominio core
      reset_soft    : in  std_logic;
      qnice_rst     : in  std_logic;

      -- QNICE
      q_addr        : in  std_logic_vector(27 downto 0);
      q_wdata       : in  std_logic_vector(15 downto 0);
      q_ce          : in  std_logic;
      q_we          : in  std_logic;
      q_rom_sel     : in  std_logic;
      q_rom_slot    : in  std_logic_vector(4 downto 0);
      q_sna_sel     : in  std_logic;
      q_cart_sel    : in  std_logic;
      q_sys_sel     : in  std_logic;
      q_dan_sel     : in  std_logic;
      q_rdata       : out std_logic_vector(15 downto 0);
      q_wait        : out std_logic;

      -- Menu
      model         : in  std_logic_vector(1 downto 0);
      model_plus    : in  std_logic;

      -- HyperRAM (Avalon, clk_hr)
      hr_write      : out std_logic;
      hr_read       : out std_logic;
      hr_address    : out std_logic_vector(31 downto 0);
      hr_writedata  : out std_logic_vector(15 downto 0);
      hr_byteenable : out std_logic_vector(1 downto 0);
      hr_burstcount : out std_logic_vector(7 downto 0);
      hr_readdata   : in  std_logic_vector(15 downto 0);
      hr_rdvalid    : in  std_logic;
      hr_waitreq    : in  std_logic;

      -- Teclado (exploracion de M2M) y joysticks (activos a 0: up, down, left, right, fire)
      kb_key_num    : in  std_logic_vector(6 downto 0);
      kb_pressed_n  : in  std_logic;
      joy1_n        : in  std_logic_vector(4 downto 0);
      joy2_n        : in  std_logic_vector(4 downto 0);

      -- Salida
      video_ce      : out std_logic;
      video_r       : out std_logic_vector(7 downto 0);
      video_g       : out std_logic_vector(7 downto 0);
      video_b       : out std_logic_vector(7 downto 0);
      video_hs      : out std_logic;
      video_vs      : out std_logic;
      video_hblank  : out std_logic;
      video_vblank  : out std_logic;
      audio_l       : out signed(15 downto 0);
      audio_r       : out signed(15 downto 0);

      -- Observacion
      cart_plus     : out std_logic;
      cart_dan      : out std_logic;
      fill_tgl      : out std_logic
   );
end entity fullsys_top;

architecture sim of fullsys_top is

   signal rom_data    : std_logic_vector(15 downto 0);
   signal sna_data    : std_logic_vector(15 downto 0);
   signal sna_wait    : std_logic;
   signal cart_data   : std_logic_vector(15 downto 0);
   signal cart_wait   : std_logic;

   signal c_we        : std_logic;
   signal c_addr      : std_logic_vector(17 downto 0);
   signal c_wdata     : std_logic_vector(7 downto 0);
   signal c_begin     : std_logic;
   signal c_unload    : std_logic;
   signal c_loading   : std_logic;
   signal c_plus      : std_logic;
   signal c_dan       : std_logic;

   signal m_pages     : std_logic_vector(31 downto 0);
   signal m_cold      : std_logic;
   signal m_dan       : std_logic;
   signal m_fill_tgl  : std_logic;
   signal m_fill_page : std_logic_vector(4 downto 0);
   signal m_fill_slot : std_logic_vector(3 downto 0);
   signal m_fill_done : std_logic;

begin

   q_rdata <= rom_data  when q_rom_sel = '1' else
              sna_data  when q_sna_sel = '1' else
              cart_data when (q_cart_sel or q_sys_sel or q_dan_sel) = '1' else
              (others => '0');
   q_wait  <= sna_wait  when q_sna_sel = '1' else
              cart_wait when (q_cart_sel or q_sys_sel or q_dan_sel) = '1' else
              '0';

   cart_plus <= c_plus;
   cart_dan  <= c_dan;
   fill_tgl  <= m_fill_tgl;

   i_cpc_cart : entity work.cpc_cart
      generic map (
         G_BASE_ADDRESS     => C_HMAP_CART(9 downto 0) & x"000",
         G_SYS_BASE_ADDRESS => C_HMAP_SYSCART(9 downto 0) & x"000"
      )
      port map (
         qnice_clk_i        => clk_qnice,
         qnice_rst_i        => qnice_rst,
         qnice_sel_i        => q_cart_sel,
         qnice_sys_sel_i    => q_sys_sel,
         qnice_dan_sel_i    => q_dan_sel,
         qnice_addr_i       => q_addr,
         qnice_data_i       => q_wdata,
         qnice_ce_i         => q_ce,
         qnice_we_i         => q_we,
         qnice_data_o       => cart_data,
         qnice_wait_o       => cart_wait,
         bram_we_o          => c_we,
         bram_addr_o        => c_addr,
         bram_data_o        => c_wdata,
         begin_o            => c_begin,
         unload_o           => c_unload,
         loading_o          => c_loading,
         plus_o             => c_plus,
         dan_o              => c_dan,
         main_clk_i         => clk_main,
         main_sys_mode_i    => model_plus,
         main_pages_o       => m_pages,
         main_cold_o        => m_cold,
         main_dan_o         => m_dan,
         main_fill_tgl_i    => m_fill_tgl,
         main_fill_page_i   => m_fill_page,
         main_fill_slot_i   => m_fill_slot,
         main_fill_done_o   => m_fill_done,
         hr_clk_i           => clk_hr,
         hr_rst_i           => qnice_rst,
         hr_write_o         => hr_write,
         hr_read_o          => hr_read,
         hr_address_o       => hr_address,
         hr_writedata_o     => hr_writedata,
         hr_byteenable_o    => hr_byteenable,
         hr_burstcount_o    => hr_burstcount,
         hr_readdata_i      => hr_readdata,
         hr_readdatavalid_i => hr_rdvalid,
         hr_waitrequest_i   => hr_waitreq
      );

   i_main : entity work.main
      generic map (
         G_VDNUM  => 2,
         G_CLK_HZ => 64_000_000
      )
      port map (
         clk_main_i            => clk_main,
         reset_soft_i          => reset_soft,
         reset_hard_i          => reset_hard,
         pause_i               => '0',
         qnice_clk_i           => clk_qnice,
         qnice_rst_i           => qnice_rst,
         qnice_dev_addr_i      => q_addr,
         qnice_dev_data_i      => q_wdata,
         qnice_dev_ce_i        => q_ce,
         qnice_dev_we_i        => q_we,
         qnice_rom_sel_i       => q_rom_sel,
         qnice_rom_slot_i      => q_rom_slot,
         qnice_rom_data_o      => rom_data,
         qnice_sna_sel_i       => q_sna_sel,
         qnice_sna_data_o      => sna_data,
         qnice_sna_wait_o      => sna_wait,
         tape_in_i             => '0',
         tape_running_i        => '0',
         tape_sound_i          => '0',
         tape_motor_o          => open,
         qnice_cart_we_i       => c_we,
         qnice_cart_addr_i     => c_addr,
         qnice_cart_data_i     => c_wdata,
         qnice_cart_begin_i    => c_begin,
         qnice_cart_unload_i   => c_unload,
         qnice_cart_loading_i  => c_loading,
         qnice_cart_plus_i     => c_plus,
         qnice_cart_dan_i      => c_dan,
         cart_pages_i          => m_pages,
         cart_cold_i           => m_cold,
         cart_fill_tgl_o       => m_fill_tgl,
         cart_fill_page_o      => m_fill_page,
         cart_fill_slot_o      => m_fill_slot,
         cart_fill_done_i      => m_fill_done,
         cart_dan_i            => m_dan,
         model_i               => model,
         main_img_mounted_i    => "00",
         main_img_readonly_i   => '0',
         main_img_size_i       => (others => '0'),
         qnice_sd_lba_o        => open,
         qnice_sd_rd_o         => open,
         qnice_sd_wr_o         => open,
         qnice_sd_ack_i        => '0',
         qnice_sd_buff_addr_i  => (others => '0'),
         qnice_sd_buff_dout_i  => (others => '0'),
         qnice_sd_buff_din_o   => open,
         qnice_sd_buff_wr_i    => '0',
         main_drive_active_o   => open,
         floppy_enable_i       => '0',
         floppy_tgt_b_i        => '0',
         dpll_en_i             => '0',
         fdc_dly_i             => "00",
         floppy_one_i          => '0',
         floppy_one_num_i      => (others => '0'),
         floppy_live_i         => '0',
         floppy_fmt_enable_i   => '0',
         floppy_density_i      => '0',
         floppy_dump_en_i      => '0',
         f_index_i             => '1',
         f_track0_i            => '1',
         f_writeprotect_i      => '1',
         f_diskchanged_i       => '1',
         f_rdata_i             => '1',
         clk_main_speed_i      => 64_000_000,
         video_ce_o            => video_ce,
         video_ce_ovl_o        => open,
         video_red_o           => video_r,
         video_green_o         => video_g,
         video_blue_o          => video_b,
         video_vs_o            => video_vs,
         video_hs_o            => video_hs,
         video_hblank_o        => video_hblank,
         video_vblank_o        => video_vblank,
         audio_left_o          => audio_l,
         audio_right_o         => audio_r,
         kb_key_num_i          => to_integer(unsigned(kb_key_num)),
         kb_key_pressed_n_i    => kb_pressed_n,
         joy_1_up_n_i          => joy1_n(4),
         joy_1_down_n_i        => joy1_n(3),
         joy_1_left_n_i        => joy1_n(2),
         joy_1_right_n_i       => joy1_n(1),
         joy_1_fire_n_i        => joy1_n(0),
         joy_2_up_n_i          => joy2_n(4),
         joy_2_down_n_i        => joy2_n(3),
         joy_2_left_n_i        => joy2_n(2),
         joy_2_right_n_i       => joy2_n(1),
         joy_2_fire_n_i        => joy2_n(0),
         pot1_x_i              => x"FF",
         pot1_y_i              => x"FF",
         pot2_x_i              => x"FF",
         pot2_y_i              => x"FF"
      );

end architecture sim;
