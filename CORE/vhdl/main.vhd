----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Wrapper for the MiSTer core that runs exclusively in the core's clock domanin
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.video_modes_pkg.all;
-- M4058: C_U765_CYCLES vive en globals.vhd, pero NO se hace "use work.globals.all" aqui: eso
-- mete el tipo crtrom_buf_array en el espacio de nombres y vuelve AMBIGUAS las concatenaciones
-- de std_logic_vector de este fichero (main.vhd:981 y siguientes). Se cualifica en el uso.

-- CPC4MEGA65 M2: xpm_cdc_array_single para el cruce core->QNICE del lado SD del u765
library xpm;
use xpm.vcomponents.all;

entity main is
   generic (
      G_VDNUM                 : natural;                    -- amount of virtual drives
      -- CPC4MEGA65 M4A: frecuencia de clk_main_i. Hace falta como GENERICO y no vale el puerto
      -- clk_main_speed_i que ya existe: floppy_phys deriva de el constantes de tiempo (arranque
      -- de motor, ancho del pulso de step...) que dimensionan contadores, y eso tiene que ser
      -- una expresion constante en tiempo de elaboracion. Un puerto no lo es.
      G_CLK_HZ                : natural
   );
   port (
      clk_main_i              : in  std_logic;
      reset_soft_i            : in  std_logic;
      reset_hard_i            : in  std_logic;
      pause_i                 : in  std_logic;

      -- CPC4MEGA65 M1A: acceso QNICE a las ROMs (carga por SD). Desde la v1.4 (M6) las ROMs son
      -- 17 dispositivos QNICE (la ROM baja y los 16 bancos de ROM alta) que viven en cpc_roms.vhd;
      -- mega65.vhd decodifica cual es y pasa aqui el bus de QNICE tal cual. Flanco de QNICE
      -- (S72/S73 de la Porting Guide: el puerto B de las BRAMs va en flanco de bajada).
      qnice_clk_i             : in  std_logic;
      qnice_rst_i             : in  std_logic;
      qnice_dev_addr_i        : in  std_logic_vector(27 downto 0);
      qnice_dev_data_i        : in  std_logic_vector(15 downto 0);
      qnice_dev_ce_i          : in  std_logic;
      qnice_dev_we_i          : in  std_logic;
      qnice_rom_sel_i         : in  std_logic;                      -- el dispositivo es una ROM
      qnice_rom_slot_i        : in  std_logic_vector(4 downto 0);   -- 0..15 = banco alto, 16 = OS
      qnice_rom_data_o        : out std_logic_vector(15 downto 0);

      -- CPC4MEGA65 (v1.4, M7): instantaneas .SNA, ver cpc_sna.vhd
      qnice_sna_sel_i         : in  std_logic;
      qnice_sna_data_o        : out std_logic_vector(15 downto 0);
      qnice_sna_wait_o        : out std_logic;

      -- CPC4MEGA65 (v1.4, M7): casete. El reproductor (cpc_tape.vhd) vive en mega65.vhd porque
      -- necesita la HyperRAM; aqui solo entra la senal de la cinta y sale el rele del motor.
      tape_in_i               : in  std_logic;
      tape_running_i          : in  std_logic;
      tape_sound_i            : in  std_logic;   -- opcion del menu: oir la carga
      tape_motor_o            : out std_logic;

      -- CPC4MEGA65 (v1.5, M9): cartucho .CPR. El cargador (cpc_cart.vhd) vive en mega65.vhd
      -- porque el cartucho entero va a la HyperRAM; aqui entra lo que escribe en la BRAM de los
      -- bancos (dominio QNICE) y el interfaz de la cache de paginas (dominio core).
      qnice_cart_we_i         : in  std_logic;
      qnice_cart_addr_i       : in  std_logic_vector(17 downto 0);
      qnice_cart_data_i       : in  std_logic_vector(7 downto 0);
      qnice_cart_begin_i      : in  std_logic;
      qnice_cart_unload_i     : in  std_logic;
      qnice_cart_loading_i    : in  std_logic;
      qnice_cart_plus_i       : in  std_logic;
      qnice_cart_dan_i        : in  std_logic;   -- v1.7 (A3-01): hay ROM de Dandanator
      cart_pages_i            : in  std_logic_vector(31 downto 0);
      cart_cold_i             : in  std_logic;                       -- M9203: cartucho de sistema
      cart_fill_tgl_o         : out std_logic;
      cart_fill_page_o        : out std_logic_vector(4 downto 0);
      cart_fill_slot_o        : out std_logic_vector(3 downto 0);
      cart_fill_done_i        : in  std_logic;
      -- CPC4MEGA65 (v1.6): ROM del Dandanator cargada (cpc_cart.vhd, dominio core). Comparte la
      -- cache de paginas con el cartucho (nunca estan los dos a la vez), ver cpc_dan.vhd.
      cart_dan_i              : in  std_logic;

      -- CPC4MEGA65 (v1.5, M8): modelo elegido en el menu: 00 6128, 01 664, 10 464, 11 464+DDI-1
      model_i                 : in  std_logic_vector(1 downto 0);

      -- CPC4MEGA65 M2: disquetera por imagen (.DSK/EDSK) - u765 + vdrives.
      -- El reparto de dominios NO es simetrico y es la trampa que marca la Porting Guide
      -- (Parte III seccion 3.I.3); ver PORTING-PLAN.md seccion 9:
      --   - "SD config" (img_*): dominio del CORE. vdrives ya hace el CDC internamente.
      --   - "SD block/byte" (sd_*): dominio de QNICE, sin CDC por parte de vdrives.
      -- Las salidas qnice_sd_lba/rd/wr las genera el u765 en dominio core y se sincronizan
      -- aqui dentro antes de salir por estos puertos (ver i_cdc_u765_main2qnice).
      main_img_mounted_i      : in  std_logic_vector(G_VDNUM - 1 downto 0);
      main_img_readonly_i     : in  std_logic;
      main_img_size_i         : in  std_logic_vector(31 downto 0);

      qnice_sd_lba_o          : out std_logic_vector(31 downto 0);
      qnice_sd_rd_o           : out std_logic_vector(G_VDNUM - 1 downto 0);
      qnice_sd_wr_o           : out std_logic_vector(G_VDNUM - 1 downto 0);
      qnice_sd_ack_i          : in  std_logic;
      qnice_sd_buff_addr_i    : in  std_logic_vector(8 downto 0);
      qnice_sd_buff_dout_i    : in  std_logic_vector(7 downto 0);
      qnice_sd_buff_din_o     : out std_logic_vector(7 downto 0);
      qnice_sd_buff_wr_i      : in  std_logic;

      -- CPC4MEGA65 M2 (M2002): "la disquetera esta girando" para el LED de la placa. Es el
      -- latch del motor, que es literalmente lo que enciende el LED en un CPC real. Dominio
      -- del core, un solo nivel - no necesita CDC para un LED (mismo criterio que el
      -- drive_led_o de QL4M65).
      main_drive_active_o     : out std_logic;

      -- CPC4MEGA65 M4A: disquetera fisica interna. enable la enciende el usuario desde el menu;
      -- las tres senales de estado son las que pinta el LED de la placa (ver mega65.vhd).
      floppy_enable_i         : in  std_logic;
      floppy_busy_o           : out std_logic;
      floppy_ready_o          : out std_logic;
      floppy_error_o          : out std_logic;
      -- Conmuta en cada pulso de indice: a 300 RPM el indice llega 5 veces por segundo, asi que
      -- esto da una onda cuadrada de 2,5 Hz - perfectamente visible en el LED. El pulso crudo
      -- dura un ciclo de 64MHz y no se veria.
      floppy_index_blink_o    : out std_logic;
      floppy_disk_in_o        : out std_logic;
      -- M4052: '1' = el volcado de telemetria que se pidio ya esta servido. Es lo que le
      -- faltaba a 'Dump telemetry' para desmarcarse sola como las otras cuatro acciones.
      -- dump_done a secas no vale: se pone al PEDIRLO, no al servirlo.
      floppy_dump_done_o      : out std_logic;
      floppy_no_disk_o        : out std_logic;   -- M4053
      -- M4B: resultado de leer una vuelta de la pista 0
      floppy_mfm_done_o       : out std_logic;
      floppy_sector_count_o   : out std_logic_vector(4 downto 0);
      floppy_is_hd_o          : out std_logic;
      -- M4B2b-i: resultado del recorrido de las 40 pistas
      floppy_scan_done_o      : out std_logic;
      floppy_bad_tracks_o     : out std_logic_vector(4 downto 0);
      floppy_pos_code_o       : out std_logic_vector(4 downto 0);
      floppy_wr_code_o        : out std_logic_vector(4 downto 0);
      -- M4B2b-ii: puerto de escritura hacia el buffer de imagen (puerto B, libre desde M2)
      floppy_buf_addr_o       : out std_logic_vector(17 downto 0);
      floppy_buf_data_o       : out std_logic_vector(7 downto 0);
      floppy_buf_we_o         : out std_logic;
      -- M4034: lectura del buffer de montaje por el lado del core. El puerto ya existia en
      -- mega65.vhd y estaba sin usar (q_b => open); sacarlo aqui es lo que permite copiar un
      -- .dsk al disquete fisico sin gastar ni un bloque de RAM nuevo. Llegan las DOS unidades
      -- porque el origen de la copia es la que NO sea la disquetera fisica.
      floppy_buf_qa_i         : in  std_logic_vector(7 downto 0) := (others => '0');
      floppy_buf_qb_i         : in  std_logic_vector(7 downto 0) := (others => '0');
      -- M4034: opcion de menu 'copiar disco'
      floppy_copy_en_i        : in  std_logic := '0';
      floppy_copy_busy_o      : out std_logic;
      floppy_copy_done_o      : out std_logic;
      floppy_copy_refused_o   : out std_logic;
      -- M4035: reescritura por pistas
      floppy_wb_en_i          : in  std_logic := '0';   -- boton manual del menu
      floppy_wb_auto_i        : in  std_logic := '0';   -- interruptor de automatico
      floppy_wb_active_o      : out std_logic;          -- '1' = hay una reescritura en marcha
      floppy_wb_pending_o     : out std_logic;          -- '1' = quedan pistas sin volcar
      floppy_spin_o           : out std_logic;          -- M5022: '1' = la mecanica del disquete gira
      -- M4039: '1' = la ultima operacion de escritura abrio WGATE durante al menos media
      -- vuelta. Sin esto el LED verde de fin de operacion solo miraba que el recorrido
      -- terminara, no que se hubiera escrito algo - y en M4034..M4038 salio verde 40 veces
      -- seguidas con la puerta abierta 50 ciclos. Un indicador que no puede decir que no,
      -- no informa.
      floppy_wrote_ok_o       : out std_logic;
      -- M4044: el volcado de telemetria pasa a ser una ACCION EXPLICITA del menu.
      --
      -- Se disparaba solo al terminar cada lectura, y eso DESTRUIA IMAGENES del usuario: la
      -- lectura fisica llena el buffer de montaje, que es el MISMO donde vive el .dsk montado,
      -- y el volcado pedia una escritura a proposito para forzar al Shell a volcar ese buffer
      -- ENTERO sobre el fichero de la tarjeta. Resultado: el .dsk original sobrescrito con el
      -- contenido del disquete fisico, sin aviso y sin vuelta atras. Ya se cargo dos imagenes
      -- del usuario, se anoto como 'hay que hacerlo explicito' y se dejo aparcado.
      --
      -- Ahora el camino normal -montar un .dsk y leer un disquete fisico- no escribe en la
      -- tarjeta absolutamente nada.
      floppy_dump_en_i        : in  std_logic := '0';
      -- M4014: a que unidad va la disquetera fisica ('0' = A:, '1' = B:). Hace falta aqui
      -- para saber en cual de las dos hay que volver a disparar el montaje al terminar.
      floppy_tgt_b_i          : in  std_logic;
      -- CPC4MEGA65 M5001: RETARDO DE BLOQUE POR CAMBIO DE PISTA (fase 0 del Milestone 5).
      --
      -- 00 = sin retardo (identico a la v1.0), 01 = 100 ms, 10 = 200 ms, 11 = 400 ms.
      --
      -- Retiene la peticion de bloque del u765 cuando pide una pista DISTINTA de la
      -- anterior. Mide cuanto tolera AMSDOS esperando un bloque, que es exactamente el
      -- coste que pagaria la lectura por pistas bajo demanda de M5: una vuelta de disco
      -- (~215 ms) cada vez que el CPC cambia de pista.
      --
      -- NO confundir con el retardo de M4018, que era por BLOQUE y se descarto: aquel
      -- hacia fallar el CAT ya con 100 ms porque una sola operacion son decenas de
      -- bloques. Este se cobra UNA vez por pista, que es lo que de verdad va a pasar.
      --
      -- Ver .research/M5-BUILD1-fase0.md.
      fdc_dly_i               : in  std_logic_vector(1 downto 0) := "00";
      -- CPC4MEGA65 M5003: MODO DEL RECORRIDO (fase 1 del Milestone 5).
      -- '0' = las 40 pistas, como siempre. '1' = solo la pista floppy_one_num_i, y sin borrar
      -- el resto de la imagen. Es el ladrillo de la lectura bajo demanda; ver floppy_scan.vhd.
      floppy_one_i            : in  std_logic := '0';
      floppy_one_num_i        : in  std_logic_vector(6 downto 0) := (others => '0');
      -- M5006: '1' = modo LIVE, relleno perezoso (ver floppy_scan.vhd y la mascara)
      floppy_live_i           : in  std_logic := '0';
      -- M4023: '1' = separador DPLL, '0' = clasificador de ventanas fijas
      dpll_en_i               : in  std_logic;
      -- M4C1: formateo de pista. floppy_fmt_enable_i es el permiso Y el disparo.
      floppy_fmt_enable_i     : in  std_logic;
      floppy_density_i        : in  std_logic;
      floppy_fmt_busy_o       : out std_logic;
      floppy_fmt_done_o       : out std_logic;
      floppy_fmt_refused_o    : out std_logic;
      floppy_fmt_full_o       : out std_logic;
      floppy_id_is_cpc_o      : out std_logic;

      f_density_o             : out std_logic;
      f_motora_o              : out std_logic;
      f_motorb_o              : out std_logic;
      f_selecta_o             : out std_logic;
      f_selectb_o             : out std_logic;
      f_side1_o               : out std_logic;
      f_stepdir_o             : out std_logic;
      f_step_o                : out std_logic;
      f_wdata_o               : out std_logic;
      f_wgate_o               : out std_logic;
      f_index_i               : in  std_logic;
      f_track0_i              : in  std_logic;
      f_writeprotect_i        : in  std_logic;
      f_diskchanged_i         : in  std_logic;
      f_rdata_i               : in  std_logic;

      -- MiSTer core main clock speed:
      -- Make sure you pass very exact numbers here, because they are used for avoiding clock drift at derived clocks
      clk_main_speed_i        : in  natural;

      -- Video output
      video_ce_o              : out std_logic;
      video_ce_ovl_o          : out std_logic;
      video_red_o             : out std_logic_vector(7 downto 0);
      video_green_o           : out std_logic_vector(7 downto 0);
      video_blue_o            : out std_logic_vector(7 downto 0);
      video_vs_o              : out std_logic;
      video_hs_o              : out std_logic;
      video_hblank_o          : out std_logic;
      video_vblank_o          : out std_logic;

      -- Audio output (Signed PCM)
      audio_left_o            : out signed(15 downto 0);
      audio_right_o           : out signed(15 downto 0);

      -- M2M Keyboard interface
      kb_key_num_i            : in  integer range 0 to 79;    -- cycles through all MEGA65 keys
      kb_key_pressed_n_i      : in  std_logic;                -- low active: debounced feedback: is kb_key_num_i pressed right now?

      -- MEGA65 joysticks and paddles/mouse/potentiometers
      joy_1_up_n_i            : in  std_logic;
      joy_1_down_n_i          : in  std_logic;
      joy_1_left_n_i          : in  std_logic;
      joy_1_right_n_i         : in  std_logic;
      joy_1_fire_n_i          : in  std_logic;

      joy_2_up_n_i            : in  std_logic;
      joy_2_down_n_i          : in  std_logic;
      joy_2_left_n_i          : in  std_logic;
      joy_2_right_n_i         : in  std_logic;
      joy_2_fire_n_i          : in  std_logic;

      pot1_x_i                : in  std_logic_vector(7 downto 0);
      pot1_y_i                : in  std_logic_vector(7 downto 0);
      pot2_x_i                : in  std_logic_vector(7 downto 0);
      pot2_y_i                : in  std_logic_vector(7 downto 0)
   );
end entity main;

architecture synthesis of main is

----------------------------------------------------------------------------------------------
-- CPC4MEGA65 M1A: subsistema de memoria
--
-- Sustituye rtl/sdram.v (SDRAM externa unica para RAM+ROM+VRAM+cinta del core original) por
-- BRAM propia, en dos bloques separados por la regla S72 de la Porting Guide (la memoria se
-- divide por quien necesita alcanzarla, no por como estaba organizada en el original):
--
--   - RAM (128KB, CPC6128 sin ampliar): privada al core, SIN puerto QNICE (nada la escribe
--     desde fuera hasta M7/.SNA). Puerto A = CPU/Amstrad_MMU, puerto B = lectura de video del
--     CRTC/Gate Array (crtc_vram_addr, ver Amstrad_motherboard.v:191). Razonamiento de timing
--     completo (regla S75) en PORTING-PLAN.md secciones 4.4 y 4.5.
--   - ROM (2x16KB: OS/firmware bajo, BASIC banco 0 alto): SI necesita puerto QNICE, se carga
--     por SD via el mecanismo CRTROM de M2M (globals.vhd) igual que el Kickstart del Amiga o
--     Minerva del QL. Sin ROM_PRELOAD (contenido con copyright).
--
-- Amstrad_MMU.v (rtl/Amstrad_MMU.v) NO se modifica: para M1 (modelo CPC6128 fijo, sin
-- expansion) la seleccion de ROM (romen + cpu_addr(15)) se resuelve directamente aqui a
-- partir de la direccion cruda del Z80, sin pasar por el calculo de ROMbank del MMU (que
-- sigue calculando algo internamente pero no se consume mientras romen=1, hasta que
-- M2/AMSDOS lo necesite). mem_addr(16 downto 0) (los 17 bits bajos de la salida de 23 bits
-- de la MMU, sin tocar la aritmetica de RAMmap/RAMpage) es la direccion de RAM.
----------------------------------------------------------------------------------------------

constant C_CPC_RAM_ADDR_WIDTH : natural := 17;   -- 128KB (CPC6128 sin ampliar; M6 lo revisita)

-- Puerto A (CPU/Amstrad_MMU, dentro de Amstrad_motherboard) de la RAM
signal main_ram_addr_a  : std_logic_vector(C_CPC_RAM_ADDR_WIDTH-1 downto 0);
signal main_ram_data_a  : std_logic_vector(7 downto 0);
signal main_ram_wren_a  : std_logic;
signal main_ram_q_a     : std_logic_vector(7 downto 0);

-- Puerto B (lectura de video CRTC/GA, via el ensamblador de 16 bits mas abajo)
signal main_ram_addr_b  : std_logic_vector(C_CPC_RAM_ADDR_WIDTH-1 downto 0);
signal main_ram_q_b     : std_logic_vector(7 downto 0);

-- CPC4MEGA65 (v1.4, M6): salida de las dos ROMs hacia la CPU (ver cpc_roms.vhd). La ROM alta es
-- una sola BRAM con los 16 bancos; el banco lo pone la MMU en la direccion, ya no es un mux.
signal rom_lower_q      : std_logic_vector(7 downto 0);
signal rom_upper_q      : std_logic_vector(7 downto 0);

-- CPC4MEGA65 (v1.5, M9 fase 1): CPC+ con cartucho (cpc_plus.vhd)
signal plus_mode        : std_logic;                       -- hay cartucho .CPR: el CPC es un 6128+
signal qnice_cache_busy : std_logic;                       -- v1.7 (A3-01)
signal plus_unlocked    : std_logic;
signal plus_cart_rd     : std_logic;
signal plus_cart_page   : std_logic_vector(3 downto 0);
signal plus_wait              : std_logic;
-- CPC4MEGA65 (v1.6): Dandanator (cpc_dan.vhd)
signal dan_rd                 : std_logic;
signal dan_slot               : std_logic_vector(3 downto 0);
signal dan_wait               : std_logic;
signal dan_ready              : std_logic;
signal dan_bus                : std_logic_vector(7 downto 0);
signal dan_fill_tgl           : std_logic;
signal dan_fill_page          : std_logic_vector(4 downto 0);
signal dan_fill_slot          : std_logic_vector(3 downto 0);
signal plus_fill_tgl          : std_logic;
signal plus_fill_page         : std_logic_vector(4 downto 0);
signal plus_fill_slot         : std_logic_vector(3 downto 0);
signal mb_wait                : std_logic;
signal mb_mreq                : std_logic;
signal mb_phi_en_p            : std_logic;
signal mb_phi_en_n            : std_logic;
signal mb_ga_ready            : std_logic;
-- v1.5 (M9 fases 2 y 3): interrupciones, pantalla partida, scroll, sprites y DMA del ASIC
signal mb_m1                  : std_logic;
signal mb_disp                : std_logic;
signal mb_ga_int              : std_logic;
signal mb_crtc_hs             : std_logic;
signal mb_crtc_vs             : std_logic;
signal mb_crtc_row            : std_logic_vector(6 downto 0);
signal mb_crtc_ra             : std_logic_vector(4 downto 0);
signal mb_crtc_in_adj         : std_logic;
signal plus_splt              : std_logic_vector(7 downto 0);
signal plus_ssa               : std_logic_vector(13 downto 0);
signal plus_vscroll           : std_logic_vector(2 downto 0);
signal plus_int               : std_logic;
signal plus_ga_int_off        : std_logic;
signal plus_ivec              : std_logic_vector(7 downto 0);
signal plus_psg_we            : std_logic;
signal plus_psg_reg           : std_logic_vector(3 downto 0);
signal plus_psg_data          : std_logic_vector(7 downto 0);
signal plus_dma_req           : std_logic;
signal plus_dma_addr          : std_logic_vector(15 downto 0);
signal plus_dma_ack           : std_logic := '0';
signal plus_dma_data          : std_logic_vector(15 downto 0) := (others => '0');
signal dma_lo                 : std_logic_vector(7 downto 0) := (others => '0');
signal plus_asic_sel    : std_logic;
signal plus_asic_q      : std_logic_vector(7 downto 0);
signal plus_red         : std_logic_vector(7 downto 0);
signal plus_green       : std_logic_vector(7 downto 0);
signal plus_blue        : std_logic_vector(7 downto 0);
signal mb_pen           : std_logic_vector(5 downto 0);
signal cpc_rom_bank     : std_logic_vector(3 downto 0);
signal cpc_red, cpc_green, cpc_blue : std_logic_vector(7 downto 0);
signal rom_map_16       : std_logic_vector(15 downto 0);
signal rom_loading      : std_logic;   -- carga de una ROM desde el menu: CPC en reset

-- CPC4MEGA65 (v1.4, M7): instantaneas (ver cpc_sna.vhd)
signal sna_hold         : std_logic;
signal sna_ram_addr     : std_logic_vector(16 downto 0);
signal sna_ram_data     : std_logic_vector(7 downto 0);
signal sna_ram_we       : std_logic;
signal sna_load         : std_logic;
signal sna_cpu_dir      : std_logic_vector(211 downto 0);
signal sna_crtc_addr    : std_logic_vector(4 downto 0);
signal sna_crtc_regs    : std_logic_vector(143 downto 0);
signal sna_ga_inksel    : std_logic_vector(4 downto 0);
signal sna_ga_palette   : std_logic_vector(135 downto 0);
signal sna_ga_config    : std_logic_vector(7 downto 0);
signal sna_ram_config   : std_logic_vector(7 downto 0);
signal sna_rom_select   : std_logic_vector(7 downto 0);
signal sna_ppi_a        : std_logic_vector(7 downto 0);
signal sna_ppi_b        : std_logic_vector(7 downto 0);
signal sna_ppi_c        : std_logic_vector(7 downto 0);
signal sna_ppi_control  : std_logic_vector(7 downto 0);
signal sna_psg_addr     : std_logic_vector(3 downto 0);
signal sna_psg_regs     : std_logic_vector(127 downto 0);

-- Reset de la placa del CPC: el de M2M mas los de las cargas de ROM y de instantanea. El u765 y
-- la disquetera fisica NO lo reciben: siguen con el de M2M, como hasta la v1.2.
signal mb_reset         : std_logic;

-- CPC4MEGA65 (v1.5, M8): modelo. model_i es el del menu; model_eff el que lleva la maquina: el
-- del menu, salvo que una instantanea diga otro (Amstrad.sv:634-639: "if(sna_load) model <=
-- sna_model; else if(reset) model <= menu_model"). Cambiar el modelo en el menu reinicia el CPC
-- (model_rst_cnt), porque el firmware solo mira la memoria y las ROMs al arrancar.
signal sna_model        : std_logic_vector(1 downto 0);
signal sna_model_ok     : std_logic;
signal model_eff        : std_logic_vector(1 downto 0) := "00";
signal model_menu_d     : std_logic_vector(1 downto 0) := "00";
signal model_rst_cnt    : unsigned(15 downto 0) := (others => '0');   -- ~1,3 ms a 50 MHz
signal model_rst        : std_logic;
signal mb_ram64k        : std_logic;

-- CPC4MEGA65 (v1.4, M7): sonido de la cinta. Amstrad.sv:1206 suma la senal de la cinta al audio
-- de 8 bits con peso 8 (un 3 %); aqui lo mismo en 16 bits.
constant C_TAPE_SND_AMP : natural := 2048;
signal tape_snd_audio   : signed(15 downto 0);

----------------------------------------------------------------------------------------------
-- CPC4MEGA65 M1B: Amstrad_motherboard (CPU+GA+CRTC+PSG+PPI+MMU reales) y su interfaz externa
----------------------------------------------------------------------------------------------

-- cen_16: equivalente a "ce_16" en Amstrad.sv (Amstrad.sv:119-129) - 16MHz derivados de los
-- 64MHz de clk_main_i por clock-enable (divide por 4), sin PLL adicional. Ritmo del
-- secuenciador S[7:0] del Gate Array - ver PORTING-PLAN.md seccion 4.4.
-- CPC4MEGA65 M2: el contador pasa de 2 a 3 bits para sacar ademas cen_u765 (8MHz, "ce_u765"
-- en Amstrad.sv:127) del MISMO contador, igual que el original. Compartir contador no es
-- cosmetico: garantiza que cada pulso de cen_u765 cae sobre un pulso de cen_16, que es la
-- relacion de fase que tienen en el core original (div[2:0]=0 implica div[1:0]=0).
signal cen_16_div : unsigned(2 downto 0) := (others => '0');
signal cen_16     : std_logic := '0';
signal cen_32     : std_logic := '0';   -- M5104: pixel de salida del scandoubler (video_ce_ovl_o)
signal cen_u765   : std_logic := '0';

-- Interfaz de memoria de Amstrad_motherboard hacia el subsistema de memoria (seccion de
-- arriba) - mismos nombres que sus puertos (mem_addr/mem_rd/mem_wr/romen/cpu_din/cpu_addr/
-- cpu_dout), ver rtl/Amstrad_motherboard.v.
signal mb_mem_addr  : std_logic_vector(22 downto 0);
signal mb_mem_rd    : std_logic;
signal mb_mem_wr    : std_logic;
signal mb_romen     : std_logic;
signal mb_cpu_addr  : std_logic_vector(15 downto 0);
signal mb_cpu_dout  : std_logic_vector(7 downto 0);
signal mb_cpu_din   : std_logic_vector(7 downto 0);

-- CPC4MEGA65 M2: bus de E/S del Z80. En M1 estos tres puertos de Amstrad_motherboard estaban
-- a "open" porque nada fuera del propio motherboard hacia E/S; el FDC es el primer periferico
-- externo que los necesita.
signal mb_iorq      : std_logic;
signal mb_rd        : std_logic;
signal mb_wr        : std_logic;

-- CPC4MEGA65 M2: banco de ROM alta seleccionado, extraido de mem_addr (ver mas abajo)
signal mb_rom_bank  : std_logic_vector(7 downto 0);

----------------------------------------------------------------------------------------------
-- CPC4MEGA65 M2: controlador de disquete uPD765 (u765.sv) y su decodificado de bus
--
-- Replica de Amstrad.sv:732-780. Nuestro main.vhd instancia Amstrad_motherboard directamente
-- (no Amstrad.sv), asi que el pegamento que en el core original vive en el modulo "emu" hay
-- que reponerlo aqui. Los valores no son inventados: salen de leer ese bloque.
--
-- Mapa de E/S del FDC en el CPC (Amstrad.sv:732): el chip select se forma con 4 bits sueltos
-- de la direccion del Z80 - A10, A8, A7 y A0. Con fdc_sel[3:1] = "010" (A10=0, A8=1, A7=0) el
-- acceso es al uPD765 (&FB7E/&FB7F), y A0 elige registro de estado (0) o de datos (1). Con
-- fdc_sel[3:1] = "000" (A10=0, A8=0, A7=0) el acceso es al latch del motor (&FA7E).
----------------------------------------------------------------------------------------------

signal fdc_sel      : std_logic_vector(3 downto 0);
signal io_rd        : std_logic;
signal io_wr        : std_logic;
signal io_wr_d      : std_logic := '0';
signal u765_sel     : std_logic;
signal u765_dout    : std_logic_vector(7 downto 0);
signal u765_motor   : std_logic := '0';
signal u765_ready   : std_logic_vector(1 downto 0) := "00";

-- Lado SD del u765 en dominio CORE (lo genera su bloque "sdcontrol", que se queda en dominio
-- core - ver PORTING-PLAN.md 9.3/9.4) antes de sincronizarse hacia QNICE
signal u765_sd_lba  : std_logic_vector(31 downto 0);
signal u765_sd_rd   : std_logic_vector(1 downto 0);
signal u765_sd_wr   : std_logic_vector(1 downto 0);
signal u765_sd_sel  : std_logic_vector(2 downto 0);   -- {sd_buff_type, tinfo_ds0, tinfo_hds}

-- Version en dominio QNICE de los 3 bits de seleccion, y version en dominio core de sd_ack
signal qnice_sd_sel : std_logic_vector(2 downto 0);
signal main_sd_ack  : std_logic;

----------------------------------------------------------------------------------------------
-- CPC4MEGA65 M2 (M2002): zumbido del motor de la disquetera
--
-- Portado del core del QL, que es de donde lo pidio el usuario ("coge ese mismo sonido").
-- Alli es una onda cuadrada sintetizada y mezclada con el audio de la maquina
-- (QL4M65 CORE/vhdl/main.vhd, procesos mdv1_motor_snd/mdv2_motor_snd). No hay ninguna senal
-- de "audio de disquetera" real que reutilizar en el u765, igual que no la habia en el
-- zx8302 del QL: el sonido de una disquetera es mecanico, no electrico.
--
-- Se reutilizan tal cual el tono y la amplitud que el usuario ya afino DE OIDO en hardware
-- real en el QL (~100Hz y amplitud baja, tras pedir "mas grave y mas bajo" en M2021): son
-- valores elegidos por el, no inventados aqui, y no hay razon para que una disquetera suene
-- distinta de la otra en el mismo MEGA65.
--
-- Diferencia real entre las dos maquinas, y por que el ritmo se saca de otro sitio: el
-- microdrive del QL es una cinta sin fin movida por un motor de continua, y el QL ata el tono
-- a su senal de "gap" para que no suene un tono plano (leccion M2020: un tono continuo salio
-- "monotono"). La disquetera de 3" del CPC si tiene un motor que gira de forma continua
-- mientras esta encendido, asi que aqui el tono suena todo el rato que el motor esta en marcha
-- - pero la AMPLITUD sube mientras hay transferencia real de bloques y baja cuando el motor
-- solo esta girando en vacio. Asi se evita el tono plano sin inventarse ningun ritmo: el gate
-- es actividad de verdad del FDC (sd_rd/sd_wr/sd_ack), no un contador decorativo.
----------------------------------------------------------------------------------------------

-- 64MHz / (2*320000) = 100Hz. En el QL era 84MHz/(2*420000), el mismo tono con su reloj.
-- M4015: el zumbido no sonaba NADA desde M4012, y no era cuestion de volumen sino de
-- aritmetica. 320.000 ciclos a 64 MHz son 5 ms de semiperiodo (tono de 100 Hz), dimensionado
-- para cuando el sonido duraba todo lo que el motor girase. Al atarlo a fdc_busy, cada rafaga
-- dura lo que tarda QNICE en bombear un bloque de 512 bytes -medio milisegundo largo- y
-- ademas el contador se reiniciaba en cada rafaga: fdc_snd_tone no llegaba a conmutar ni una
-- vez y se quedaba en '0', justo el valor que la salida exige que sea '1'.
--
-- Arreglo en tres partes: subir a ~2 kHz (mas parecido a una disquetera de verdad ademas),
-- dejar el oscilador LIBRE mientras el motor gira -lo que se enciende y apaga es la salida,
-- no el oscilador- y estirar cada acceso a 20 ms para que se oiga como un "brrp" en vez de
-- como un fragmento de onda. Accesos seguidos se funden en un zumbido continuo.
-- M4016: vuelta a los 100 Hz originales. Los 2 kHz de M4015 sonaban, pero al usuario le
-- resultaron demasiado agudos; pidio "el mismo que tenian las primeras versiones". Ese era
-- este: 320.000 ciclos de semiperiodo, el mismo registro grave que usa QL4M65 para el zumbido
-- del microdrive. (Se busco tambien en AExp por si tenia uno propio que copiar: no lo tiene,
-- lo del Amiga son los clicks de paso del cabezal del propio Minimig, que es otra cosa.)
--
-- Ahora 100 Hz SI suena, que antes no: lo que impedia oirlo no era la frecuencia sino que el
-- oscilador se reiniciaba en cada rafaga. Con el oscilador libre y la retencion, cada acceso
-- deja sonar varios ciclos completos.
constant C_FDC_SND_HALF_PERIOD : natural := 320000;     -- 5 ms -> 100 Hz
constant C_FDC_SND_HOLD        : natural := 3200000;    -- 50 ms: ~5 ciclos completos a 100 Hz
constant C_FDC_SND_AMP_ACTIVE  : natural := 1500;   -- transferiendo bloques
constant C_FDC_SND_AMP_IDLE    : natural := 500;    -- motor girando en vacio

signal fdc_snd_cnt   : natural range 0 to C_FDC_SND_HALF_PERIOD - 1 := 0;
signal fdc_snd_tone  : std_logic := '0';
signal fdc_snd_hold  : natural range 0 to C_FDC_SND_HOLD := 0;
signal fdc_busy      : std_logic;
signal fdc_snd_audio : signed(15 downto 0);

-- Audio de la maquina ya convertido a PCM con signo, antes de mezclar el zumbido
signal mb_audio_l_s  : signed(15 downto 0);
signal mb_audio_r_s  : signed(15 downto 0);
signal audio_mix_l   : signed(16 downto 0);
signal audio_mix_r   : signed(16 downto 0);

-- Interfaz de video de Amstrad_motherboard (crtc_vram_addr, ver Amstrad_motherboard.v:191) -
-- palabra de 16 bits, ensamblada a partir de dos lecturas de 8 bits del puerto B de la RAM
-- (seccion "Ensamblador de video" mas abajo; razonamiento de margen de tiempo en
-- PORTING-PLAN.md seccion 4.5).
signal mb_vram_addr : std_logic_vector(14 downto 0);
signal mb_vram_din  : std_logic_vector(15 downto 0);

-- Salida de video cruda del core (2 bits por componente, "0..3") y audio (8 bits sin signo)
signal mb_red, mb_green, mb_blue : std_logic_vector(1 downto 0);
signal mb_hsync, mb_vsync, mb_hblank, mb_vblank : std_logic;
signal mb_audio_l, mb_audio_r : std_logic_vector(7 downto 0);

-- CPC4MEGA65 (v1.2, M5103): salida de color_mix, y sincronismos propios para cuando el core esta
-- en reset (ver "Sincronismos durante el reset", junto a i_color_mix).
signal cm_red, cm_green, cm_blue : std_logic_vector(7 downto 0);
signal cm_hs, cm_vs, cm_hblank, cm_vblank : std_logic;
signal core_in_reset : std_logic;
signal rv_h          : unsigned(9 downto 0) := (others => '0');   -- 1024 x 62,5 ns = 64 us
signal rv_v          : unsigned(8 downto 0) := (others => '0');   -- 312 lineas
signal rv_hs, rv_vs, rv_hblank, rv_vblank : std_logic := '0';

-- Teclado: fila seleccionada por el i8255 (Y) / columna leida por el YM2149 (X) - ver
-- CORE/vhdl/keyboard.vhd y doc/m2m/exceptions.md (submodulo "hid" original quitado)
signal mb_kbd_row : std_logic_vector(3 downto 0);
signal mb_kbd_col : std_logic_vector(7 downto 0);

-- CPC4MEGA65 M3: joysticks en activo alto y en el orden de bits de la matriz del CPC
-- (0=Arriba 1=Abajo 2=Izquierda 3=Derecha 4=Fire1 5=Fire2 6=Fire3) - ver seccion "joysticks"
signal joy1_cpc   : std_logic_vector(6 downto 0);
signal joy2_cpc   : std_logic_vector(6 downto 0);
-- v1.5 (M9): botones 2 y 3 por las lineas POT (ver p_pot_buttons)
constant C_POT_DELTA : integer := 64;
signal pot_settle : natural range 0 to G_CLK_HZ / 10 := G_CLK_HZ / 10;
signal pot_idle   : std_logic_vector(31 downto 0) := (others => '1');
signal pot_btn    : std_logic_vector(3 downto 0) := (others => '0');   -- 1X 1Y 2X 2Y

-- CPC4MEGA65 M5100: la disquetera fisica (cpc_fdd) y su interfaz con el u765 (ph_*). Ver la
-- seccion de cpc_fdd mas abajo. Todo lo que habia aqui hasta M5022 (mapa de pistas, mascara de
-- peticiones, montajes falsos, reescritura, traza...) se ha ido con el modelo por imagen.
signal u765_dbg           : std_logic_vector(15 downto 0);
signal u765_dbg2          : std_logic_vector(15 downto 0);
signal u765_img_mounted   : std_logic_vector(1 downto 0);
signal u765_img_size      : std_logic_vector(31 downto 0);
signal u765_rdy_all       : std_logic_vector(1 downto 0);

signal ph_req, ph_side, ph_del, ph_ffirst, ph_flast, ph_done, ph_deleted, ph_we : std_logic;
signal ph_op              : std_logic_vector(1 downto 0);
signal ph_c, ph_h, ph_r, ph_n, ph_fgap, ph_ffill, ph_pcn, ph_q, ph_wd : std_logic_vector(7 downto 0);
signal ph_err             : std_logic_vector(15 downto 0);
signal ph_id              : std_logic_vector(31 downto 0);
signal ph_addr            : std_logic_vector(8 downto 0);

signal fdd_ready, fdd_wp, fdd_spin, fdd_busy, fdd_err : std_logic;
signal fdd_stat           : std_logic_vector(255 downto 0);
signal fdd_ut_fmt         : std_logic;
signal fdd_ut_active, fdd_ut_done, fdd_ut_refused, fdd_ut_nodisk, fdd_ut_bad, fdd_ut_wrote : std_logic;
signal fdd_buf_q          : std_logic_vector(7 downto 0);

signal led_hold           : natural range 0 to G_CLK_HZ / 5 := 0;
signal led_act            : std_logic;

-- rom_map: mapa de bancos de ROM alta que existen de verdad. La MMU lo usa para filtrar la
-- seleccion de banco que hace el software: "ROMbank <= rom_map[D] ? D : 8'h00"
-- (Amstrad_MMU.v:71), o sea que un banco no declarado cae en el 0 (BASIC).
-- CPC4MEGA65 M2: en M1 este mapa era decorativo (solo existia el banco 0 y nada leia ROMbank).
-- Ahora es funcional: el bit 7 declara AMSDOS, que es donde el CPC6128 real la tiene y donde
-- el core original la carga (Amstrad.sv:343, "2,6: boot_a[22:14] <= 9'h107").
-- CPC4MEGA65 (v1.4, M6): ya no es fijo; lo da cpc_roms.vhd segun las ranuras que tienen ROM.
signal mb_rom_map : std_logic_vector(255 downto 0);

----------------------------------------------------------------------------------------------
-- Ensamblador de video: 2 lecturas de 8 bits del puerto B de la RAM -> 1 palabra de 16 bits
-- para Amstrad_motherboard.vram_din. Ver PORTING-PLAN.md seccion 4.5: la direccion de video
-- (crtc_vram_addr) esta estable ~64 ciclos de clk_main_i entre cambios, frente a los 3 que
-- necesita este ensamblador - margen amplio, no hace falta ir a la par de cada cambio.
----------------------------------------------------------------------------------------------

type t_vram_fetch_state is (S_ADDR_EVEN, S_ADDR_ODD, S_CAP_EVEN, S_CAP_ODD,
                            S_DMA_ODD, S_DMA_CAP_EVEN, S_DMA_CAP_ODD);   -- v1.5: DMA del CPC+
signal vram_fetch_state : t_vram_fetch_state := S_ADDR_EVEN;
signal vram_word_addr   : std_logic_vector(14 downto 0) := (others => '0');
signal vram_even_byte   : std_logic_vector(7 downto 0) := (others => '0');
signal vram_din_reg     : std_logic_vector(15 downto 0) := (others => '0');

begin

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M1A: instanciacion de los tres bloques de memoria
   ----------------------------------------------------------------------------------------------

   i_cpc_ram : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH => C_CPC_RAM_ADDR_WIDTH,
         DATA_WIDTH => 8,
         FALLING_A  => false,   -- CPU: flanco de subida, clk_main_i
         FALLING_B  => false    -- video CRTC/GA: flanco de subida, mismo clk_main_i (NO es QNICE)
      )
      port map (
         clock_a   => clk_main_i,
         address_a => main_ram_addr_a,
         data_a    => main_ram_data_a,
         wren_a    => main_ram_wren_a,
         q_a       => main_ram_q_a,

         clock_b   => clk_main_i,
         address_b => main_ram_addr_b,
         data_b    => (others => '0'),   -- video nunca escribe
         wren_b    => '0',
         q_b       => main_ram_q_b
      ); -- i_cpc_ram

   -- CPC4MEGA65 (v1.4, M6): las ROMs (baja + 16 bancos altos) y su carga desde QNICE.
   -- Sustituye a las tres BRAMs de OS, BASIC y AMSDOS que habia aqui desde M1/M2.
   -- v1.7 (A3-01): con cartucho o Dandanator los bancos 0..15 son cache; cpc_roms rechaza ROMs ahi
   qnice_cache_busy <= qnice_cart_plus_i or qnice_cart_dan_i;

   i_cpc_roms : entity work.cpc_roms
      port map (
         qnice_clk_i  => qnice_clk_i,
         qnice_rst_i  => qnice_rst_i,
         qnice_sel_i  => qnice_rom_sel_i,
         qnice_slot_i => qnice_rom_slot_i,
         qnice_addr_i => qnice_dev_addr_i,
         qnice_data_i => qnice_dev_data_i,
         qnice_ce_i   => qnice_dev_ce_i,
         qnice_we_i   => qnice_dev_we_i,
         qnice_data_o => qnice_rom_data_o,

         clk_main_i   => clk_main_i,
         cpu_addr_i   => mb_cpu_addr(13 downto 0),
         rom_bank_i   => cpc_rom_bank,
         model_i      => model_eff,
         cache_rd_i   => dan_rd,
         lower_q_o    => rom_lower_q,
         upper_q_o    => rom_upper_q,
         rom_map_o    => rom_map_16,
         loading_o    => rom_loading,
         plus_o       => plus_mode,

         cart_we_i      => qnice_cart_we_i,
         cart_addr_i    => qnice_cart_addr_i,
         cart_data_i    => qnice_cart_data_i,
         cart_begin_i   => qnice_cart_begin_i,
         cart_unload_i  => qnice_cart_unload_i,
         cart_loading_i => qnice_cart_loading_i,
         cart_plus_i    => qnice_cart_plus_i,
         cache_busy_i   => qnice_cache_busy
      ); -- i_cpc_roms

   -- v1.5 (M9): con cartucho, el banco de la BRAM de la ROM alta es la pagina del cartucho
   -- v1.6: con Dandanator, sus lecturas van al hueco de la cache donde esta el slot
   cpc_rom_bank <= plus_cart_page when plus_mode = '1' else
                   dan_slot       when dan_rd = '1' else
                   mb_rom_bank(3 downto 0);

   -- CPC4MEGA65 (v1.5, M9 fase 1): el ASIC del 6128+ (MMU del cartucho, desbloqueo y paleta)
   i_cpc_plus : entity work.cpc_plus
      port map (
         clk_i        => clk_main_i,
         reset_i      => mb_reset,
         plus_i       => plus_mode,
         cpu_addr_i   => mb_cpu_addr,
         cpu_dout_i   => mb_cpu_dout,
         iorq_i       => mb_iorq,
         wr_i         => mb_wr,
         mem_rd_i     => mb_mem_rd,
         mem_wr_i     => mb_mem_wr,
         unlocked_o   => plus_unlocked,
         cart_rd_o    => plus_cart_rd,
         cart_page_o  => plus_cart_page,
         wait_o       => plus_wait,
         pages_i      => cart_pages_i,
         cold_i       => cart_cold_i,
         fill_tgl_o   => plus_fill_tgl,
         fill_page_o  => plus_fill_page,
         fill_slot_o  => plus_fill_slot,
         fill_done_i  => cart_fill_done_i,
         asic_sel_o   => plus_asic_sel,
         asic_q_o     => plus_asic_q,
         m1_i         => mb_m1,
         crtc_hs_i    => mb_crtc_hs,
         crtc_vs_i    => mb_crtc_vs,
         crtc_row_i   => mb_crtc_row,
         crtc_ra_i    => mb_crtc_ra,
         crtc_in_adj_i => mb_crtc_in_adj,
         ga_int_i     => mb_ga_int,
         splt_o       => plus_splt,
         ssa_o        => plus_ssa,
         vscroll_o    => plus_vscroll,
         int_o        => plus_int,
         ga_int_off_o => plus_ga_int_off,
         ivec_o       => plus_ivec,
         psg_we_o     => plus_psg_we,
         psg_reg_o    => plus_psg_reg,
         psg_data_o   => plus_psg_data,
         dma_req_o    => plus_dma_req,
         dma_addr_o   => plus_dma_addr,
         dma_ack_i    => plus_dma_ack,
         dma_data_i   => plus_dma_data,
         ce_pix_i     => cen_16,
         pen_i        => mb_pen,
         disp_i       => mb_disp,
         red_o        => plus_red,
         green_o      => plus_green,
         blue_o       => plus_blue
      ); -- i_cpc_plus

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 (v1.6): CPC Dandanator Mini (ROM de 512 KB en la HyperRAM, cache en la BRAM de
   -- los bancos de ROM alta). Mira el bus como el CPLD real; en un ciclo de escritura el dato
   -- del bus es el que saca el Z80 (en MiSTer la SDRAM devuelve el dato escrito).
   ----------------------------------------------------------------------------------------------
   dan_bus   <= mb_cpu_dout when mb_wr = '1' else mb_cpu_din;
   dan_ready <= mb_ga_ready and not mb_wait;

   i_cpc_dan : entity work.cpc_dan
      port map (
         clk_i        => clk_main_i,
         reset_i      => mb_reset,
         dan_i        => cart_dan_i,
         phi_en_p_i   => mb_phi_en_p,
         phi_en_n_i   => mb_phi_en_n,
         ready_i      => dan_ready,
         cpu_addr_i   => mb_cpu_addr,
         cpu_data_i   => dan_bus,
         m1_i         => mb_m1,
         mreq_i       => mb_mreq,
         rd_i         => mb_rd,
         wr_i         => mb_wr,
         romen_i      => mb_romen,
         rd_o         => dan_rd,
         slot_o       => dan_slot,
         wait_o       => dan_wait,
         fill_tgl_o   => dan_fill_tgl,
         fill_page_o  => dan_fill_page,
         fill_slot_o  => dan_fill_slot,
         fill_done_i  => cart_fill_done_i,
         pages_i      => cart_pages_i          -- v1.7 (A3-04)
      ); -- i_cpc_dan

   -- Un solo relleno a la vez (cpc_cart.vhd): cada bloque cambia su toggle y manda su pagina
   cart_fill_tgl_o  <= plus_fill_tgl xor dan_fill_tgl;
   cart_fill_page_o <= dan_fill_page when cart_dan_i = '1' else plus_fill_page;
   cart_fill_slot_o <= dan_fill_slot when cart_dan_i = '1' else plus_fill_slot;
   mb_wait          <= plus_wait or dan_wait;

   -- rom_map: solo los bancos 0-15 pueden existir. Un banco por encima de 15 la MMU lo convierte
   -- en el 0, igual que un banco vacio (Amstrad_MMU.v:71).
   mb_rom_map <= (255 downto 16 => '0') & rom_map_16;

   -- CPC4MEGA65 (v1.4, M7): instantaneas .SNA
   i_cpc_sna : entity work.cpc_sna
      port map (
         qnice_clk_i       => qnice_clk_i,
         qnice_rst_i       => qnice_rst_i,
         qnice_sel_i       => qnice_sna_sel_i,
         qnice_addr_i      => qnice_dev_addr_i,
         qnice_data_i      => qnice_dev_data_i,
         qnice_ce_i        => qnice_dev_ce_i,
         qnice_we_i        => qnice_dev_we_i,
         qnice_data_o      => qnice_sna_data_o,
         qnice_wait_o      => qnice_sna_wait_o,

         clk_main_i        => clk_main_i,
         hold_o            => sna_hold,
         ram_addr_o        => sna_ram_addr,
         ram_data_o        => sna_ram_data,
         ram_we_o          => sna_ram_we,

         sna_load_o        => sna_load,
         sna_cpu_dir_o     => sna_cpu_dir,
         sna_crtc_addr_o   => sna_crtc_addr,
         sna_crtc_regs_o   => sna_crtc_regs,
         sna_ga_inksel_o   => sna_ga_inksel,
         sna_ga_palette_o  => sna_ga_palette,
         sna_ga_config_o   => sna_ga_config,
         sna_ram_config_o  => sna_ram_config,
         sna_rom_select_o  => sna_rom_select,
         sna_ppi_a_o       => sna_ppi_a,
         sna_ppi_b_o       => sna_ppi_b,
         sna_ppi_c_o       => sna_ppi_c,
         sna_ppi_control_o => sna_ppi_control,
         sna_psg_addr_o    => sna_psg_addr,
         sna_psg_regs_o    => sna_psg_regs,
         sna_model_o       => sna_model,
         sna_model_ok_o    => sna_model_ok
      ); -- i_cpc_sna

   -- CPC4MEGA65 (v1.5, M8): modelo de la maquina (ver la declaracion de model_eff)
   p_model : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         model_menu_d <= model_i;
         if model_rst_cnt /= 0 then
            model_rst_cnt <= model_rst_cnt - 1;
         end if;
         if model_i /= model_menu_d then
            model_rst_cnt <= (others => '1');
         end if;

         if sna_load = '1' then
            if sna_model_ok = '0' then
               model_eff <= model_i;
            elsif sna_model = "10" and model_i = "11" then
               model_eff <= "11";          -- una de 464 en un 464 con DDI-1: se queda la DDI-1
            else
               model_eff <= sna_model;
            end if;
         elsif mb_reset = '1' then
            model_eff <= model_i;
         end if;
      end if;
   end process p_model;

   model_rst <= '1' when model_rst_cnt /= 0 else '0';

   -- 464 y 664: 64 KB. La MMU ignora entonces las escrituras de configuracion de RAM
   -- (Amstrad_MMU.v:64, "~ram64k"), igual que Amstrad.sv:1022 ("ram64k(model != 2'd0)").
   -- v1.5 (M9): el 6128+ tiene 128 KB, como el 6128
   mb_ram64k <= '0' when model_eff = "00" or plus_mode = '1' else '1';

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M1B: cen_16 (16MHz desde los 64MHz de clk_main_i, ver Amstrad.sv:119-129)
   ----------------------------------------------------------------------------------------------

   process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         cen_16_div <= cen_16_div + 1;
         if cen_16_div(1 downto 0) = "00" then
            cen_16 <= '1';
         else
            cen_16 <= '0';
         end if;
         if cen_16_div = "000" then
            cen_u765 <= '1';
         else
            cen_u765 <= '0';
         end if;
         cen_32 <= not cen_16_div(0);   -- M5104: 32MHz, uno de cada dos ciclos (overlay VGA)
      end if;
   end process;

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M1B: arbitraje de memoria (RAM/ROM) para Amstrad_motherboard
   --
   -- Las escrituras SIEMPRE van a RAM, nunca a ROM (romen solo afecta lecturas - igual que en
   -- hardware real, donde el chip de ROM no tiene pin de escritura). Esto es una pequena
   -- mejora deliberada sobre el core original: alli, al compartir una unica SDRAM, una
   -- escritura con romen_n=0 corrompia la copia de la ROM en la SDRAM en vez de no hacer nada
   -- - inofensivo en la practica (ningun software de arranque depende de ese comportamiento)
   -- pero ya no reproducible tal cual con dos BRAMs separadas, y el nuevo comportamiento es
   -- mas fiel al hardware real. Ver DECISIONES.md para el razonamiento completo.
   ----------------------------------------------------------------------------------------------

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 (M4062): un 6128 NO decodifica los bits de banco. Antes de esto, truncar la
   -- direccion de la MMU a 17 bits dejaba el core diciendo que tenia 192 KB y colgaba los
   -- diagnosticos reales (CPC Doctor, Amstrad-Diagnostics). Reportado por un usuario.
   --
   -- QUE PASABA. La MMU calcula "RAMpage = {1'b0, ~A[8], D[5:3]} + 3" (Amstrad_MMU.v:65) y la
   -- coloca en ram_A(20:16) (Amstrad_MMU.v:80). Eso son 16 bancos de expansion, porque el core
   -- de MiSTer en modo 6128 es una maquina de 576 KB a proposito y lo dice su README. Nosotros
   -- le damos 128 KB y cortabamos a 17 bits, con lo que de los cinco bits de RAMpage solo
   -- sobrevivia el bit 0: de toda la seleccion de banco llegaba a la memoria LA PARIDAD.
   --
   --   RAM base          RAMpage=2  (par)    -> bloque 0   correcto
   --   banco expansion 0 RAMpage=3  (impar)  -> bloque 1   correcto
   --   banco expansion 1 RAMpage=4  (par)    -> bloque 0   = LA RAM BASE
   --   banco expansion 2 RAMpage=5  (impar)  -> bloque 1   alias del banco 0
   --
   -- El banco 1 no era "RAM de mas": era una ventana a la propia RAM base de la maquina. Por
   -- eso el test del banco alto se suicidaba, se sobreescribia a si mismo mientras corria.
   --
   -- QUE HACE UN 6128 DE VERDAD. Su expansion de 64 KB esta reflejada por todo el rango de
   -- 512 KB: C4,C5,C6,C7 acceden a la misma RAM que CC,CD,CE,CF, y los bits de banco se
   -- ignoran (CPCWiki, "Standard Memory Expansions"). Son dos bloques y solo dos.
   --
   -- QUE HACEMOS AHORA. Exactamente eso: bloque 0 si la pagina es la base, bloque 1 para
   -- CUALQUIER pagina de expansion. No se toca Amstrad_MMU.v - su aritmetica es correcta para
   -- lo que el core original pretende ser, y el defecto era nuestro al conectarle 128 KB.
   --
   -- Los ciclos de ROM no se ven afectados: las ROM tienen BRAM propias direccionadas desde
   -- mb_cpu_addr(13 downto 0) (ver justo debajo), no desde mb_mem_addr.
   ----------------------------------------------------------------------------------------------

   -- CPC4MEGA65 (v1.4, M7): mientras se carga una instantanea el CPC esta en reset y el puerto A
   -- de la RAM es del cargador (cpc_sna.vhd); la direccion de la instantanea ya viene en el
   -- formato de dos bloques de esta RAM (0-64 KB base, 64-128 KB ampliacion).
   main_ram_addr_a <= sna_ram_addr when sna_ram_we = '1' else
                      '0' & mb_mem_addr(15 downto 0) when mb_mem_addr(20 downto 16) = "00010" else
                      '1' & mb_mem_addr(15 downto 0);
   main_ram_data_a <= sna_ram_data when sna_ram_we = '1' else mb_cpu_dout;
   -- v1.5 (M9): la pagina del ASIC tapa la RAM de debajo tambien para escribir
   main_ram_wren_a <= sna_ram_we or (mb_mem_wr and not mb_romen and not plus_asic_sel);

   -- CPC4MEGA65 M2: banco de ROM alta seleccionado. NO hace falta tocar Amstrad_MMU.v ni sacar
   -- un puerto nuevo: la MMU ya publica el banco dentro de la direccion que saca por mem_addr.
   -- Su calculo es "ram_A[22:14] = {9{A[15]}} & {1'b1, ROMbank}" (Amstrad_MMU.v:78), o sea que
   -- con A15=1 (ROM alta) mem_addr(22)='1' y mem_addr(21 downto 14) ES el ROMbank. Ademas la
   -- MMU ya aplica el filtro de rom_map por nosotros: "ROMbank <= rom_map[D] ? D : 8'h00"
   -- (Amstrad_MMU.v:71), asi que un banco no declarado cae solo en el 0 (BASIC), que es el
   -- comportamiento del CPC real.
   mb_rom_bank <= mb_mem_addr(21 downto 14);

   -- CPC4MEGA65 M2: el FDC va PRIMERO, con prioridad sobre ROM y RAM. Razon: las dos ramas de
   -- ROM solo miran romen y cpu_addr(15), no mb_mem_rd, asi que durante un ciclo de E/S con
   -- romen='1' la ROM ganaria el mux y el Z80 leeria basura en vez del registro del uPD765.
   -- (En el core original esto no pasaba porque cpu_din es un AND cableado de buses tipo
   -- colector abierto - Amstrad.sv:955 - donde cada periferico no seleccionado devuelve FF.)
   -- Se prefiere anadir la rama del FDC arriba antes que meter mb_mem_rd en las ramas de ROM:
   -- eso ultimo tocaria el camino de arranque ya validado en hardware en M1.
   -- CPC4MEGA65 (v1.4, M6): la ROM alta ya no se elige aqui por banco (antes: AMSDOS si el banco
   -- era el 7, BASIC si no). El banco forma parte de la direccion de su BRAM (cpc_roms.vhd).
   -- v1.5 (M9): con cartucho manda cpc_plus.vhd: pagina del ASIC, o pagina del cartucho (que
   -- sale de la BRAM de la ROM alta, rom_upper_q, tanto para la ROM baja como para la alta).
   -- El romen del Gate Array no se mira: la ROM baja puede estar en &4000 o en &8000 (RMR2).
   -- M9204: el vector solo en el reconocimiento de verdad (M1 + IORQ sin MREQ). El T80pa saca
   -- IORQ a la vez que M1 en el primer fetch tras configurar la FPGA (IntCycleD_n arranca a 0).
   mb_cpu_din <= plus_ivec           when (plus_mode = '1' and mb_m1 = '1' and mb_iorq = '1' and mb_mem_rd = '0') else  -- v1.5: IM 2
                 u765_dout           when (u765_sel = '1' and io_rd = '1') else
                 rom_upper_q         when dan_rd = '1' else      -- v1.6: Dandanator (tapa ROM y RAM)
                 plus_asic_q         when (plus_mode = '1' and plus_asic_sel = '1' and mb_mem_rd = '1') else
                 rom_upper_q         when (plus_mode = '1' and plus_cart_rd = '1') else
                 main_ram_q_a        when (plus_mode = '1' and mb_mem_rd = '1') else
                 rom_lower_q         when (mb_romen = '1' and mb_cpu_addr(15) = '0') else
                 rom_upper_q         when (mb_romen = '1' and mb_cpu_addr(15) = '1') else
                 main_ram_q_a        when mb_mem_rd = '1' else
                 x"FF";

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M1B: ensamblador de video (ver declaracion de tipos/senales mas arriba)
   ----------------------------------------------------------------------------------------------

   process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         -- CPC4MEGA65 (M1B005): la version anterior capturaba los dos bytes un ciclo antes de
         -- tiempo, y el efecto neto era ensamblar {par, impar} en vez de {impar, par}: la
         -- palabra salia con los bytes intercambiados. Sintoma en pantalla, descrito por el
         -- usuario mirando la letra "R" de "Ready": en Modo 1 cada byte son 4 pixeles, asi que
         -- las 4 primeras columnas de cada caracter salian donde van las 4 ultimas y viceversa
         -- (las filas, correctas). Huella exacta de un byte swap en un fetch de 2 bytes.
         --
         -- Contabilidad de latencia (dualport_2clk_ram: direccion registrada en un flanco ->
         -- dato valido durante el ciclo SIGUIENTE, es decir q_b en el ciclo N corresponde a la
         -- direccion que estaba puesta en el ciclo N-1):
         --   S_ADDR_EVEN: pone direccion par     -> q_b la refleja en S_CAP_EVEN
         --   S_ADDR_ODD : pone direccion impar   -> q_b la refleja en S_CAP_ODD
         --   S_CAP_EVEN : captura el byte par
         --   S_CAP_ODD  : captura el byte impar y ensambla
         --
         -- Orden de bytes: {impar, par} en {15:8, 7:0}, igual que hacia sdram.v en el core
         -- original (escribia el byte par por DQML/data[7:0] y el impar por DQMH/data[15:8],
         -- y leia con "ram_dout <= a[0] ? data[15:8] : data[7:0]").
         -- v1.5 (M9, fase 3): el DMA de sonido del CPC+ (cpc_plus_dma.vhd) lee una palabra por
         -- canal y linea de los primeros 64 KB. Se cuela entre dos lecturas de video: la
         -- direccion del CRTC/GA dura ~64 ciclos y esto son 4 mas.
         plus_dma_ack <= '0';
         case vram_fetch_state is
            when S_ADDR_EVEN =>
               if plus_dma_req = '1' and plus_dma_ack = '0' then
                  main_ram_addr_b  <= '0' & plus_dma_addr(15 downto 1) & '0';
                  vram_fetch_state <= S_DMA_ODD;
               else
                  vram_word_addr   <= mb_vram_addr;              -- foto del pedido actual del CRTC/GA
                  -- video siempre lee de los primeros 64KB (bit alto a '0') - ver PORTING-PLAN.md
                  -- seccion 4.5
                  main_ram_addr_b  <= '0' & mb_vram_addr & '0';  -- direccion del byte par
                  vram_fetch_state <= S_ADDR_ODD;
               end if;
            when S_DMA_ODD =>
               main_ram_addr_b  <= '0' & plus_dma_addr(15 downto 1) & '1';
               vram_fetch_state <= S_DMA_CAP_EVEN;
            when S_DMA_CAP_EVEN =>
               dma_lo           <= main_ram_q_b;
               vram_fetch_state <= S_DMA_CAP_ODD;
            when S_DMA_CAP_ODD =>
               plus_dma_data    <= main_ram_q_b & dma_lo;        -- {impar, par}: formato Z80
               plus_dma_ack     <= '1';
               vram_fetch_state <= S_ADDR_EVEN;
            when S_ADDR_ODD =>
               main_ram_addr_b  <= '0' & vram_word_addr & '1';   -- direccion del byte impar
               vram_fetch_state <= S_CAP_EVEN;
            when S_CAP_EVEN =>
               vram_even_byte   <= main_ram_q_b;                 -- byte par, ya valido
               vram_fetch_state <= S_CAP_ODD;
            when S_CAP_ODD =>
               vram_din_reg     <= main_ram_q_b & vram_even_byte; -- {impar, par}
               vram_fetch_state <= S_ADDR_EVEN;
         end case;
      end if;
   end process;

   mb_vram_din <= vram_din_reg;

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M1B: conversion de video (2 bits/componente -> 8 bits) y audio (8 bits sin
   -- signo -> PCM de 16 bits con signo)
   ----------------------------------------------------------------------------------------------

   -- CPC4MEGA65 (M1B003): los 2 bits por canal que saca el Gate Array NO son un valor binario
   -- de brillo - son un codigo de 3 estados ("00", "X1", "10") que indexa la paleta real de 27
   -- colores del CPC, medida del hardware real (ver rtl/color_mix.sv y
   -- grimware.org/doku.php/documentations/devices/gatearray). La primera version de este port
   -- hacia replicacion de bits (mb_red & mb_red & ...), lo que daba colores muy equivocados:
   -- p.ej. "10" (rojo full, 0xF3 real) salia como 0xAA, y "11" - que la paleta real trata como
   -- MEDIA intensidad (patron "X1") - salia como 0xFF, o sea al reves. De ahi el aspecto raro
   -- del texto del Amstrad en pantalla. Se usa el propio color_mix.sv del core (que ademas
   -- registra sync/blank junto con el color, alineandolos), con mix=0 = paleta GA en color.
   i_color_mix : entity work.color_mix
      port map (
         clk_vid    => clk_main_i,
         ce_pix     => cen_16,
         mix        => "000",         -- 0 = Color (GA); 1 = Color (ASIC); 2..5 = verde/ambar/cian/gris
         R_in       => mb_red,
         G_in       => mb_green,
         B_in       => mb_blue,
         HSync_in   => mb_hsync,
         VSync_in   => mb_vsync,
         HBlank_in  => mb_hblank,
         VBlank_in  => mb_vblank,
         R_out      => cm_red,
         G_out      => cm_green,
         B_out      => cm_blue,
         HSync_out  => cm_hs,
         VSync_out  => cm_vs,
         HBlank_out => cm_hblank,
         VBlank_out => cm_vblank
      ); -- i_color_mix

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 (v1.2, M5103): Sincronismos durante el reset.
   --
   -- EL FALLO: por VGA la pantalla de bienvenida no se veia; el monitor se quedaba en negro hasta
   -- pulsar espacio. Por HDMI si se veia. El firmware de M2M deja el core EN RESET todo el rato
   -- que la bienvenida esta en pantalla (WELCOME_AT_RESET), y el CRTC del CPC en reset no da
   -- HSYNC ni VSYNC. crt_filter.v mantiene el HSYNC por inercia -solo si ya ha medido alguna
   -- linea, asi que en el primer arranque ni eso- pero el VSYNC no. La salida VGA es la imagen
   -- del core doblada por el scandoubler, con el menu superpuesto (video_overlay), asi que sin
   -- sincronismos del core no hay cuadro. Por HDMI no pasa porque ascal tiene su propia
   -- temporizacion de salida.
   --
   -- EL ORIC65 tuvo el mismo fallo y lo arreglo dejando su ULA fuera del reset de M2M. Aqui no
   -- vale: los sincronismos del CPC salen de los registros del CRTC, que programa el firmware
   -- del CPC, y en el primer arranque (bienvenida) la CPU todavia no ha ejecutado nada.
   --
   -- LA SOLUCION: mientras el core esta en reset, la salida de video es negro con unos
   -- sincronismos PAL generados aqui, con las mismas medidas que da crt_filter con el CRTC
   -- programado por el firmware del 6128: linea de 64 us con HSYNC de 4 us, 312 lineas, VSYNC
   -- de 2 lineas, y la misma zona visible (blankgen de crt_filter.v: HBLANK fuera de 12,25 us a
   -- 60,25 us desde el HSYNC; VBLANK fuera de las lineas 30 a 302). Al salir del reset vuelve
   -- la salida del CRTC, que el firmware reprograma en el primer milisegundo. No se toca ni el
   -- core de MiSTer ni M2M.
   ----------------------------------------------------------------------------------------------

   -- v1.4: tambien durante la carga de una ROM o de una instantanea (mismo motivo: CRTC parado)
   core_in_reset <= mb_reset;
   mb_reset      <= reset_soft_i or reset_hard_i or rom_loading or sna_hold or model_rst;

   p_reset_video : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if cen_16 = '1' then
            rv_h <= rv_h + 1;                        -- da la vuelta sola en 1024
            if rv_h = 1023 then
               if rv_v = 311 then
                  rv_v <= (others => '0');
               else
                  rv_v <= rv_v + 1;
               end if;
            end if;

            rv_hs     <= '1' when rv_h < 64 else '0';                    -- 4 us
            rv_hblank <= '1' when rv_h < 196 or rv_h >= 964 else '0';   -- 12,25 us .. 60,25 us
            rv_vs     <= '1' when rv_v < 2 else '0';                     -- 2 lineas
            rv_vblank <= '1' when rv_v < 30 or rv_v >= 302 else '0';
         end if;
      end if;
   end process p_reset_video;

   -- v1.5 (M9): en el 6128+ el color sale de la paleta de 12 bits del ASIC (cpc_plus.vhd), con
   -- la misma latencia que color_mix; los sincronismos siguen saliendo de color_mix.
   cpc_red   <= plus_red   when plus_mode = '1' else cm_red;
   cpc_green <= plus_green when plus_mode = '1' else cm_green;
   cpc_blue  <= plus_blue  when plus_mode = '1' else cm_blue;

   video_red_o    <= (others => '0') when core_in_reset = '1' else cpc_red;
   video_green_o  <= (others => '0') when core_in_reset = '1' else cpc_green;
   video_blue_o   <= (others => '0') when core_in_reset = '1' else cpc_blue;
   video_hs_o     <= rv_hs           when core_in_reset = '1' else cm_hs;
   video_vs_o     <= rv_vs           when core_in_reset = '1' else cm_vs;
   video_hblank_o <= rv_hblank       when core_in_reset = '1' else cm_hblank;
   video_vblank_o <= rv_vblank       when core_in_reset = '1' else cm_vblank;
   video_ce_o     <= cen_16;   -- reloj de pixel nativo del CPC = 16MHz (modo 640, el mas rapido)
   -- CPC4MEGA65 (v1.2, M5104): video_ce_ovl_o es el pixel de SALIDA del scandoubler (wiki
   -- Video Pipeline S2.5/S4.4): tiene que dar VGA_DX pulsos por linea visible doblada, porque
   -- con el se dibuja el menu por VGA (vga_recover_counters cuenta columnas con el) y se
   -- muestrea la imagen. Para el CPC eso es 2 x 16MHz = 32MHz: la zona visible (48 us nativos,
   -- 24 us doblada) da 768 pulsos, y los 720 de VGA_DX caben con 48 de holgura.
   --
   -- Hasta la M5103 valia '1' (64MHz, como el C64, que corre a 31,5MHz): 1536 pulsos por linea
   -- visible, y el menu por VGA salia a media anchura y pegado a la izquierda (la bienvenida
   -- ocupaba el 47% de la pantalla). El Oric65 lo tiene bien por casualidad: su reloj de 24MHz
   -- da 480 pulsos = su VGA_DX.
   --
   -- Sin batido: cada pixel de salida dura 2 ciclos de clk_main_i y la linea son 4096 ciclos
   -- (1024 de cen_16), asi que cen_32 cae siempre en la misma fase de cada pixel y del HSYNC
   -- doblado. La imagen del CPC por VGA no cambia: se toma cada pixel de salida una vez.
   video_ce_ovl_o <= cen_32;

   -- Descentra la muestra sin signo de 8 bits (0..255, centro 128) a con signo (-128..127)
   -- invirtiendo el bit de signo - identico a restar 128 en aritmetica de complemento a 2 -
   -- y la desplaza a la mitad alta de los 16 bits.
   mb_audio_l_s <= signed((not mb_audio_l(7)) & mb_audio_l(6 downto 0) & x"00");
   mb_audio_r_s <= signed((not mb_audio_r(7)) & mb_audio_r(6 downto 0) & x"00");

   -- CPC4MEGA65 M2 (M2002): mezcla del zumbido de la disquetera (ver seccion de declaraciones).
   -- Se mezcla en 17 bits y se satura antes de volver a 16, exactamente como hace el QL: asi un
   -- pico del PSG coincidiendo con el zumbido nunca puede dar la vuelta y convertirse en un
   -- chasquido. Peor caso 0x7FFF + 1500 = 34267, de sobra dentro del rango de 17 bits con signo.
   -- CPC4MEGA65 (M4011): el zumbido de la disquetera se quita a peticion del usuario. El CPC
   -- ya hace su propio ruido al acceder al disco, y el motor sigue girando varios segundos
   -- despues del acceso (timeout de AMSDOS), asi que el zumbido se alargaba mucho mas que la
   -- lectura real y molestaba. El generador de tono se deja en el fichero pero sin mezclar.
   -- CPC4MEGA65 (v1.4, M7): mas la senal de la cinta mientras gira, si el menu lo pide
   tape_snd_audio <= to_signed(C_TAPE_SND_AMP, 16) when (tape_sound_i = '1' and tape_running_i = '1' and tape_in_i = '1')
                     else to_signed(0, 16);

   audio_mix_l <= resize(mb_audio_l_s, 17) + resize(fdc_snd_audio, 17) + resize(tape_snd_audio, 17);
   audio_mix_r <= resize(mb_audio_r_s, 17) + resize(fdc_snd_audio, 17) + resize(tape_snd_audio, 17);

   audio_left_o  <= to_signed(16#7FFF#, 16)  when audio_mix_l > to_signed(16#7FFF#, 17) else
                    to_signed(-16#8000#, 16) when audio_mix_l < to_signed(-16#8000#, 17) else
                    audio_mix_l(15 downto 0);
   audio_right_o <= to_signed(16#7FFF#, 16)  when audio_mix_r > to_signed(16#7FFF#, 17) else
                    to_signed(-16#8000#, 16) when audio_mix_r < to_signed(-16#8000#, 17) else
                    audio_mix_r(15 downto 0);

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M1B: Amstrad_motherboard - CPU (T80pa) + Gate Array + CRTC + PSG + PPI + MMU
   --
   -- Instanciado tal cual (sin modificar salvo el teclado, ver doc/m2m/exceptions.md) como
   -- modulo Verilog desde VHDL - frontera de lenguaje mixto estandar del framework (Porting
   -- Guide Parte III seccion 3.E). No se reimplementa el cableado interno CPU<->GA<->CRTC<->
   -- PSG<->PPI<->MMU: ya es correcto en el core original, ver PORTING-PLAN.md seccion "M1B".
   --
   -- Entradas fijadas para el alcance de M1 (arranque nativo, modelo CPC6128, sin cinta/disco/
   -- Dandanator/PlayCity/snapshot/joystick/raton):
   --   ppi_jumpers = "1111"   (Amstrad + 50Hz, igual que Amstrad.sv con status por defecto)
   --   crtc_type   = '1'      (Type 1 = UM6845R, el tipo real del CPC6128 - Amstrad.sv:978,
   --                            status[2] por defecto en 0 -> crtc_type = ~status[2] = 1)
   --   sync_filter = '1'      (fijo en el core original, Amstrad.sv:979)
   --   no_wait     = '0'      (timing de contencion autentico, "CPU timings: Original")
   --   ram64k      = '0'      (modelo CPC6128, Amstrad.sv:1022 - ram64k = model != 0)
   --   sna_*       = desde la v1.4 los da cpc_sna.vhd (instantaneas .SNA, Milestone 7)
   --   tape_in/tape_motor = desde la v1.4, el casete de cpc_tape.vhd; tape_out sin conectar
   --   irq/nmi     = '0'      (ambos vienen de PlayCity en el core original - backlog)
   ----------------------------------------------------------------------------------------------

   i_amstrad_motherboard : entity work.Amstrad_motherboard
      port map (
         reset            => mb_reset,
         clk              => clk_main_i,
         ce_16            => cen_16,

         kbd_row_o        => mb_kbd_row,
         kbd_col_i        => mb_kbd_col,
         joy1_sel         => open,
         joy2_sel         => open,

         ppi_jumpers      => "1111",
         crtc_type        => '1',
         sync_filter      => '1',
         no_wait          => '0',

         sna_load         => sna_load,          -- v1.4 (M7), ver cpc_sna.vhd
         sna_cpu_dir      => sna_cpu_dir,
         sna_crtc_addr    => sna_crtc_addr,
         sna_crtc_regs    => sna_crtc_regs,
         sna_ga_inksel    => sna_ga_inksel,
         sna_ga_palette   => sna_ga_palette,
         sna_ga_config    => sna_ga_config,
         sna_ram_config   => sna_ram_config,
         sna_rom_select   => sna_rom_select,
         sna_ppi_a        => sna_ppi_a,
         sna_ppi_b        => sna_ppi_b,
         sna_ppi_c        => sna_ppi_c,
         sna_ppi_control  => sna_ppi_control,
         sna_psg_addr     => sna_psg_addr,
         sna_psg_regs     => sna_psg_regs,

         tape_in          => tape_in_i,         -- v1.4 (M7), ver cpc_tape.vhd
         tape_out         => open,              -- grabar en cinta: no
         tape_motor       => tape_motor_o,

         audio_l          => mb_audio_l,
         audio_r          => mb_audio_r,

         mode             => open,

         red              => mb_red,
         green            => mb_green,
         blue             => mb_blue,
         hblank           => mb_hblank,
         vblank           => mb_vblank,
         hsync            => mb_hsync,
         vsync            => mb_vsync,
         field            => open,

         vram_din         => mb_vram_din,
         vram_addr        => mb_vram_addr,

         rom_map          => mb_rom_map,
         ram64k           => mb_ram64k,         -- v1.5 (M8): 464 y 664
         mem_addr         => mb_mem_addr,
         mem_rd           => mb_mem_rd,
         mem_wr           => mb_mem_wr,
         romen            => mb_romen,

         phi_n            => open,
         phi_en_n         => mb_phi_en_n,      -- v1.6: Dandanator
         phi_en_p         => mb_phi_en_p,
         cpu_addr         => mb_cpu_addr,
         cpu_dout         => mb_cpu_dout,
         cpu_din          => mb_cpu_din,
         iorq             => mb_iorq,   -- CPC4MEGA65 M2: necesarios para decodificar el FDC
         mreq             => mb_mreq,          -- v1.6: Dandanator
         rd               => mb_rd,
         wr               => mb_wr,
         m1               => mb_m1,
         ga_ready         => mb_ga_ready,      -- v1.6: Dandanator
         irq              => '0',
         nmi              => '0',
         cursor           => open,

         plus_mode        => plus_mode,
         plus_wait        => mb_wait,           -- v1.6: o un fallo de la cache del Dandanator         -- v1.5 (M9): fallo de la cache del cartucho         -- v1.5 (M9), ver cpc_plus.vhd
         plus_unlocked    => plus_unlocked,
         ga_pen           => mb_pen,
         ga_disp          => mb_disp,           -- v1.5 (M9 fases 2 y 3), ver cpc_plus.vhd
         ga_int           => mb_ga_int,
         crtc_hsync       => mb_crtc_hs,
         crtc_vsync       => mb_crtc_vs,
         crtc_row         => mb_crtc_row,
         crtc_ra          => mb_crtc_ra,
         crtc_in_adj      => mb_crtc_in_adj,
         plus_splt        => plus_splt,
         plus_ssa         => plus_ssa,
         plus_vscroll     => plus_vscroll,
         plus_int         => plus_int,
         plus_ga_int_off  => plus_ga_int_off,
         plus_psg_we      => plus_psg_we,
         plus_psg_reg     => plus_psg_reg,
         plus_psg_data    => plus_psg_data
      ); -- i_amstrad_motherboard

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65: teclado MEGA65-nativo (matriz real del CPC, ver keyboard.vhd y
   -- doc/m2m/exceptions.md)
   ----------------------------------------------------------------------------------------------

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M3: joysticks
   --
   -- El framework los entrega en ACTIVO BAJO y ya debotados e intercambiados si toca (el
   -- intercambio de puertos lo hace M2M/vhdl/framework.vhd con su propio "debouncer" y la
   -- senal flip_joys_i, alimentada desde el menu - aqui no hay que hacer nada para eso).
   --
   -- El orden de bits es el de la matriz del CPC, sacado de rtl/hid.sv:47-48: alli el core
   -- original reordena el bus de joystick de MiSTer con
   -- "{joystick[6:4], joystick[0], joystick[1], joystick[2], joystick[3]}", que en el bus de
   -- MiSTer ([0]=Derecha [1]=Izquierda [2]=Abajo [3]=Arriba) equivale a
   -- 0=Arriba 1=Abajo 2=Izquierda 3=Derecha 4=Fire1 5=Fire2 6=Fire3. Como aqui partimos de
   -- senales con nombre y no de ese bus, se escribe directamente en el orden del CPC.
   --
   -- v1.5 (M9): Fire2 y Fire3 por las lineas POT (antes iban a '0', decision de 2026-09-07). Los
   -- joysticks de dos botones (Sega Master System, Atari 7800, los del Spectrum Next) llevan el
   -- boton 2 al pin 9 (POTX) y el 3 al pin 5 (POTY), pero no todos igual: unos lo ponen a masa y
   -- otros a +5 V con una resistencia. Por eso no se mira un nivel fijo: al arrancar (y en cada
   -- reset del core) se guarda la lectura en reposo de cada POT, y el boton cuenta como pulsado
   -- cuando la lectura se aleja mas de C_POT_DELTA de ella. Sin nada enchufado no se dispara.
   -- Lo mismo para el puerto 2. Un raton o un paddle en el puerto darian pulsaciones falsas.
   ----------------------------------------------------------------------------------------------

   p_pot_buttons : process (clk_main_i)
      function away(v, ref : std_logic_vector(7 downto 0)) return std_logic is
         variable d : integer;
      begin
         d := to_integer(unsigned(v)) - to_integer(unsigned(ref));
         if d > C_POT_DELTA or d < -C_POT_DELTA then
            return '1';
         end if;
         return '0';
      end function away;
   begin
      if rising_edge(clk_main_i) then
         if pot_settle /= 0 then
            -- Las lecturas de los POT tardan en asentarse tras el reset: se espera ~100 ms
            pot_settle <= pot_settle - 1;
            pot_idle   <= pot1_x_i & pot1_y_i & pot2_x_i & pot2_y_i;
            pot_btn    <= (others => '0');
         else
            pot_btn <= away(pot1_x_i, pot_idle(31 downto 24)) & away(pot1_y_i, pot_idle(23 downto 16)) &
                       away(pot2_x_i, pot_idle(15 downto 8))  & away(pot2_y_i, pot_idle(7 downto 0));
         end if;
         if reset_hard_i = '1' then
            pot_settle <= G_CLK_HZ / 10;
         end if;
      end if;
   end process p_pot_buttons;

   joy1_cpc <= pot_btn(2) & pot_btn(3) &  -- Fire3 (POTY), Fire2 (POTX)
               (not joy_1_fire_n_i)  &   -- Fire1
               (not joy_1_right_n_i) &
               (not joy_1_left_n_i)  &
               (not joy_1_down_n_i)  &
               (not joy_1_up_n_i);

   joy2_cpc <= pot_btn(0) & pot_btn(1) &
               (not joy_2_fire_n_i)  &
               (not joy_2_right_n_i) &
               (not joy_2_left_n_i)  &
               (not joy_2_down_n_i)  &
               (not joy_2_up_n_i);

   i_keyboard : entity work.keyboard
      port map (
         clk_main_i           => clk_main_i,

         key_num_i            => kb_key_num_i,
         key_pressed_n_i      => kb_key_pressed_n_i,

         cpc_row_i            => mb_kbd_row,
         cpc_col_o            => mb_kbd_col,

         joy1_i               => joy1_cpc,
         joy2_i               => joy2_cpc
      ); -- i_keyboard

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M2: controlador de disquete uPD765
   ----------------------------------------------------------------------------------------------

   -- El u765 tiene exactamente dos unidades cableadas (sd_rd/sd_wr/ready/motor son de 2 bits).
   -- Si alguien cambia C_VDNUM en globals.vhd, que falle aqui y no de forma silenciosa.
   assert G_VDNUM = 2
      report "CPC4MEGA65: el u765 modela exactamente 2 unidades; C_VDNUM debe ser 2"
      severity failure;

   -- Decodificado de bus (Amstrad.sv:732, 959-960)
   io_rd    <= mb_rd and mb_iorq;
   io_wr    <= mb_wr and mb_iorq;
   fdc_sel  <= mb_cpu_addr(10) & mb_cpu_addr(8) & mb_cpu_addr(7) & mb_cpu_addr(0);
   -- En el original: u765_sel = (fdc_sel[3:1] == 'b010) & ~status[17], donde status[17] es la
   -- opcion de OSD "desactivar el FDC" (para software que se confunde si detecta disquetera).
   -- No exponemos esa opcion en M2, asi que el termino se fija a "activo".
   u765_sel <= '1' when fdc_sel(3 downto 1) = "010" else '0';

   -- Latch del motor: escritura de E/S a &FA7E, bit 0 (Amstrad.sv:735-743). Ambas unidades
   -- comparten el mismo motor, igual que en el CPC real (motor({motor,motor}), Amstrad.sv:763).
   process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         io_wr_d <= io_wr;
         if io_wr_d = '0' and io_wr = '1' and fdc_sel(3 downto 1) = "000" then
            u765_motor <= mb_cpu_dout(0);
         end if;
      end if;
   end process;

   -- CPC4MEGA65 M5100: el u765 ve los montajes de la SD tal cual (sin montajes falsos ni
   -- invalidaciones de cache: la unidad fisica ya no pasa por una imagen).
   u765_img_mounted <= main_img_mounted_i;
   u765_img_size    <= main_img_size_i;

   -- "Hay disco dentro": se muestrea el tamano de la imagen en el flanco de montaje
   -- (Amstrad.sv:748-750). img_size = 0 significa "expulsar", no "imagen vacia".
   process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         for i in 0 to 1 loop
            if u765_img_mounted(i) = '1' then
               if u765_img_size = x"00000000" then
                  u765_ready(i) <= '0';
               else
                  u765_ready(i) <= '1';
               end if;
            end if;
         end loop;
      end if;
   end process;

   -- CPC4MEGA65 M5100: la unidad fisica del u765: lista segun cpc_fdd (disquete girando), no
   -- segun un montaje. La otra unidad, la de imagen, como siempre.
   u765_rdy_all(0) <= fdd_ready when (floppy_enable_i = '1' and floppy_tgt_b_i = '0') else u765_ready(0);
   u765_rdy_all(1) <= fdd_ready when (floppy_enable_i = '1' and floppy_tgt_b_i = '1') else u765_ready(1);

   -- CPC4MEGA65 M2 (M2002): LED de la placa. El motor es literalmente lo que enciende el LED
   -- en un CPC real, asi que es la senal honesta - y ademas cubre las dos unidades de una vez,
   -- porque comparten motor igual que en la maquina original.
   -- M5017/M5100: con la disquetera interna elegida el ROJO es ACTIVIDAD (el firmware del CPC
   -- deja el motor encendido varios segundos tras el ultimo acceso): motor Y una peticion a la
   -- disquetera o un bloque de la SD en los ultimos 200 ms. Mientras solo gira, mega65.vhd lo
   -- pinta AMARILLO (floppy_spin_o): sacar el disquete entonces no pierde nada -ya no queda nada
   -- pendiente-, pero el CPC aun puede pedir.
   main_drive_active_o <= u765_motor when floppy_enable_i = '0' else
                          (u765_motor and led_act);
   led_act <= '1' when led_hold /= 0 else '0';

   led_hold_proc : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         if fdd_busy = '1' or u765_sd_rd /= "00" or u765_sd_wr /= "00" then
            led_hold <= G_CLK_HZ / 5;           -- 200 ms
         elsif led_hold /= 0 then
            led_hold <= led_hold - 1;
         end if;
      end if;
   end process led_hold_proc;

   -- "Hay una transferencia de bloque en marcha": desde que el u765 pide (sd_rd/sd_wr, niveles
   -- mantenidos hasta el acuse) hasta que QNICE termina de bombear los bytes (sd_ack alto).
   fdc_busy <= '1' when (u765_sd_rd /= "00" or u765_sd_wr /= "00" or main_sd_ack = '1')
               else '0';

   fdc_motor_snd : process (clk_main_i)
   begin
      if rising_edge(clk_main_i) then
         -- Oscilador libre: solo depende del motor, nunca de la rafaga.
         if u765_motor = '0' then
            fdc_snd_cnt  <= 0;
            fdc_snd_tone <= '0';
         elsif fdc_snd_cnt = C_FDC_SND_HALF_PERIOD - 1 then
            fdc_snd_cnt  <= 0;
            fdc_snd_tone <= not fdc_snd_tone;
         else
            fdc_snd_cnt <= fdc_snd_cnt + 1;
         end if;

         -- Retencion: cualquier transferencia recarga los 20 ms. Esto es lo que hace que un
         -- acceso de medio milisegundo se oiga.
         if fdc_busy = '1' then
            fdc_snd_hold <= C_FDC_SND_HOLD;
         elsif fdc_snd_hold /= 0 then
            fdc_snd_hold <= fdc_snd_hold - 1;
         end if;
      end if;
   end process fdc_motor_snd;

   -- CPC4MEGA65 (M4012): el zumbido suena SOLO mientras hay transferencia real de bloques.
   -- Antes sonaba tambien con el motor girando en vacio, y AMSDOS lo deja girando varios
   -- segundos tras el acceso (su timeout), asi que el ruido se alargaba mucho mas que la
   -- lectura y molestaba. Este es el trozo corto que el usuario si queria conservar.
   fdc_snd_audio <= to_signed(C_FDC_SND_AMP_ACTIVE, 16) when (fdc_snd_tone = '1' and fdc_snd_hold /= 0) else
                    to_signed(0, 16);

   i_u765 : entity work.u765
      generic map (
         CYCLES => work.globals.C_U765_CYCLES     -- M4058: ver globals.vhd
      )
      port map (
         clk_sys      => clk_main_i,
         ce           => cen_u765,
         -- CPC4MEGA65: puerto anadido al u765 (ver doc/m2m/exceptions.md). Solo alimenta el
         -- puerto A de los dos buffers internos, que es el lado que el firmware QNICE recorre
         -- byte a byte con lectura combinacional de sd_buff_din.
         clk_sd       => qnice_clk_i,
         sd_sel_o     => u765_sd_sel,
         sd_sel_sd_i  => qnice_sd_sel,
         reset        => reset_soft_i or reset_hard_i,

         ready        => u765_rdy_all,           -- M5100: la fisica, segun cpc_fdd
         motor        => u765_motor & u765_motor,
         available    => "11",             -- ambas unidades presentes (Amstrad.sv:764)
         -- "fast" = busqueda y lectura de sector inmediatas. El original lo saca de una opcion
         -- de OSD (status[16]); aqui se deja en modo autentico. Candidato a opcion de menu si
         -- la carga real resulta incomoda, pero primero hay que ver el comportamiento fiel.
         fast         => '0',

         a0           => fdc_sel(0),
         nRD          => not (u765_sel and io_rd),
         nWR          => not (u765_sel and io_wr),
         din          => mb_cpu_dout,
         dout         => u765_dout,

         -- Lado "SD config": dominio del core, vdrives ya lo entrega sincronizado
         tinfo_flush  => '0',                    -- M5100: ya no hay montajes falsos
         dbg_state    => u765_dbg,
         dbg_state2   => u765_dbg2,
         img_mounted  => u765_img_mounted,
         img_wp       => main_img_readonly_i,
         img_size     => u765_img_size,

         -- Lado "SD block": generado en dominio core, sincronizado justo debajo
         sd_lba       => u765_sd_lba,
         sd_rd        => u765_sd_rd,
         sd_wr        => u765_sd_wr,
         -- CPC4MEGA65: el acuse va por DOS puertos, uno por dominio (ver comentario en el
         -- propio u765.sv). El de los buffers se queda en dominio QNICE, que es donde nace y
         -- donde esta el puerto A; el de la maquina de estados llega sincronizado al core.
         --
         -- La cadena de 6 etapas que el u765 tiene para "ack" NO sirve como sincronizador de
         -- dominio: alimentandola directamente desde qnice_clk, Vivado la sintetizo como SRL
         -- (un desplazador en LUT, no FFs adyacentes) y reporto el cruce como violacion
         -- (WNS -4.98 ns, primera build de M2). Con el XPM delante pasa a ser main_clk ->
         -- main_clk y hace lo que siempre hizo: filtrar flancos.
         sd_ack       => qnice_sd_ack_i,
         sd_ack_sys   => main_sd_ack,

         -- Lado "SD byte": dominio de QNICE de punta a punta gracias al clk_sd de arriba
         sd_buff_addr => qnice_sd_buff_addr_i,
         sd_buff_dout => qnice_sd_buff_dout_i,
         sd_buff_din  => qnice_sd_buff_din_o,
         sd_buff_wr   => qnice_sd_buff_wr_i,

         -- CPC4MEGA65 M5100: la unidad fisica (ver doc/m2m/exceptions.md y cpc_fdd.vhd)
         ph_en        => floppy_enable_i,
         ph_drv       => floppy_tgt_b_i,
         ph_wp        => fdd_wp,
         ph_req       => ph_req,
         ph_op        => ph_op,
         ph_c         => ph_c,
         ph_h         => ph_h,
         ph_r         => ph_r,
         ph_n         => ph_n,
         ph_side      => ph_side,
         ph_del       => ph_del,
         ph_ffirst    => ph_ffirst,
         ph_flast     => ph_flast,
         ph_fgap      => ph_fgap,
         ph_ffill     => ph_ffill,
         ph_pcn       => ph_pcn,
         ph_done      => ph_done,
         ph_err       => ph_err,
         ph_deleted   => ph_deleted,
         ph_id        => ph_id,
         ph_addr      => ph_addr,
         ph_q         => ph_q,
         ph_we        => ph_we,
         ph_wd        => ph_wd
      ); -- i_u765

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M2: cruces de dominio del lado SD del u765
   --
   -- TODOS los cruces core<->QNICE del FDC pasan por aqui, con macros XPM, y ninguno queda
   -- dentro del u765. La razon es concreta y medida, no estilistica: la primera build de M2
   -- llevaba los sincronizadores escritos a mano en RTL plano dentro de u765.sv, y Vivado
   -- reporto WNS = -4.98 ns con 8 endpoints fallando - los cuatro caminos grandes eran
   -- exactamente esos sincronizadores. Un par de FFs escritos a mano no lleva restricciones
   -- asociadas, asi que el analizador trata el cruce como si fuera sincrono y exige cumplir
   -- una relacion de fase entre main_clk (64MHz) y qnice_clk (50MHz) que no existe. Los macros
   -- xpm_cdc_* traen sus propias restricciones (set_max_delay -datapath_only sobre el primer
   -- FF de la cadena), que es justo lo que faltaba. En aquella build el unico cruce que NO
   -- aparecio en la lista de violaciones fue el que ya usaba XPM.
   ----------------------------------------------------------------------------------------------

   -- core -> QNICE. AExp y QL4M65 dejan cruzar sd_lba/sd_rd/sd_wr sin sincronizar (sd_card.sv
   -- las genera en su dominio clk_spi y entran directas a vdrives) y funciona porque son
   -- NIVELES mantenidos miles de ciclos que el firmware sondea; aqui se sincronizan igualmente.
   -- Coherencia entre bits: sd_lba se fija en el MISMO ciclo que sd_rd/sd_wr (u765.sv:246-265),
   -- asi que el desfase entre bits sincronizados es como mucho 1 ciclo de QNICE - y el firmware
   -- lee sd_lba decenas de ciclos despues de haber detectado sd_rd=1, no en el mismo acceso.
   -- Los 3 bits de sd_sel (destino de las escrituras del puerto A de los buffers del u765)
   -- viajan en la misma instancia: van en el mismo sentido y con el mismo argumento de
   -- estabilidad (fijados antes de levantar sd_rd, sin cambiar hasta despues del ack).
   i_cdc_u765_main2qnice : xpm_cdc_array_single
      generic map (
         WIDTH => 39
      )
      port map (
         src_clk               => clk_main_i,
         -- CPC4MEGA65 M5100: otra vez las peticiones del u765 tal cual, como en la v1.0 (la
         -- mascara de M5001 y el volcado de telemetria se fueron con el modelo por imagen).
         src_in(1 downto 0)    => u765_sd_rd,
         src_in(3 downto 2)    => u765_sd_wr,
         src_in(35 downto 4)   => u765_sd_lba,
         src_in(38 downto 36)  => u765_sd_sel,
         dest_clk              => qnice_clk_i,
         dest_out(1 downto 0)  => qnice_sd_rd_o,
         dest_out(3 downto 2)  => qnice_sd_wr_o,
         dest_out(35 downto 4) => qnice_sd_lba_o,
         dest_out(38 downto 36) => qnice_sd_sel
      ); -- i_cdc_u765_main2qnice

   ----------------------------------------------------------------------------------------------
   -- CPC4MEGA65 M5100: LA DISQUETERA INTERNA DEL MEGA65 COMO UNIDAD DEL CPC (modelo z486)
   --
   -- El u765 pide cada sector a cpc_fdd (puertos ph_*) y la orden espera hasta que el sector
   -- esta leido o grabado en el disquete: no hay imagen intermedia, ni montajes, ni pistas
   -- pendientes de volcar. Ver cpc_fdd.vhd y fdc_phys.vhd. Sustituye a toda la maquinaria de M4/M5
   -- hasta M5022 (floppy_scan, floppy_mfm, floppy_dsk, floppy_write, floppy_copy, req_mask,
   -- live_glue, mount_ctrl, disk_ident, wb_trigger, el mapa de pistas sucias, la traza).
   --
   -- Las dos utilidades del menu (FORMAT y COPY de la imagen de la otra unidad) van por
   -- fdd_util, dentro de cpc_fdd, con las mismas peticiones que el u765.
   ----------------------------------------------------------------------------------------------

   i_cpc_fdd : entity work.cpc_fdd
      generic map (
         G_CLK_HZ     => G_CLK_HZ
      )
      port map (
         clk_i        => clk_main_i,
         rst_i        => reset_hard_i,
         enable_i     => floppy_enable_i,
         cpc_motor_i  => u765_motor,
         ph_req_i     => ph_req,
         ph_op_i      => ph_op,
         ph_c_i       => ph_c,
         ph_h_i       => ph_h,
         ph_r_i       => ph_r,
         ph_n_i       => ph_n,
         ph_side_i    => ph_side,
         ph_pcn_i     => ph_pcn,
         ph_done_o    => ph_done,
         ph_err_o     => ph_err,
         ph_deleted_o => ph_deleted,
         ph_id_o      => ph_id,
         ph_addr_i    => ph_addr,
         ph_q_o       => ph_q,
         ph_del_i     => ph_del,
         ph_we_i      => ph_we,
         ph_wd_i      => ph_wd,
         ph_ffirst_i  => ph_ffirst,
         ph_flast_i   => ph_flast,
         ph_fgap_i    => ph_fgap,
         ph_ffill_i   => ph_ffill,
         ready_o      => fdd_ready,
         util_fmt_i   => fdd_ut_fmt,
         util_copy_i  => floppy_copy_en_i,
         util_active_o  => fdd_ut_active,
         util_done_o    => fdd_ut_done,
         util_refused_o => fdd_ut_refused,
         util_nodisk_o  => fdd_ut_nodisk,
         util_bad_o     => fdd_ut_bad,
         util_wrote_o   => fdd_ut_wrote,
         buf_addr_o   => floppy_buf_addr_o,
         buf_q_i      => fdd_buf_q,
         wp_o         => fdd_wp,
         spin_o       => fdd_spin,
         busy_o       => fdd_busy,
         error_o      => fdd_err,
         stat_o       => fdd_stat,
         f_density_o  => f_density_o,
         f_motora_o   => f_motora_o,
         f_motorb_o   => f_motorb_o,
         f_selecta_o  => f_selecta_o,
         f_selectb_o  => f_selectb_o,
         f_side1_o    => f_side1_o,
         f_stepdir_o  => f_stepdir_o,
         f_step_o     => f_step_o,
         f_wdata_o    => f_wdata_o,
         f_wgate_o    => f_wgate_o,
         f_index_i    => f_index_i,
         f_track0_i   => f_track0_i,
         f_writeprotect_i => f_writeprotect_i,
         f_diskchanged_i  => f_diskchanged_i,
         f_rdata_i    => f_rdata_i
      ); -- i_cpc_fdd

   -- FORMAT del menu: mega65.vhd levanta floppy_fmt_enable_i tambien con COPY
   fdd_ut_fmt <= floppy_fmt_enable_i and not floppy_copy_en_i;
   -- COPY lee la imagen de la OTRA unidad (si la interna es A:, la de B:)
   fdd_buf_q  <= floppy_buf_qb_i when floppy_tgt_b_i = '0' else floppy_buf_qa_i;

   -- Lo que mira mega65.vhd (LED y bits de fin de operacion del menu). Se conservan los puertos
   -- de main para no tocar mega65.vhd ni el firmware: las utilidades se presentan como antes el
   -- recorrido de formateo/copia (blanco mientras graba, destello verde / ambar / rojo al final).
   floppy_busy_o         <= fdd_busy;
   floppy_ready_o        <= fdd_ready;
   floppy_error_o        <= fdd_err;
   floppy_index_blink_o  <= '1';
   floppy_disk_in_o      <= fdd_ready;
   floppy_dump_done_o    <= floppy_dump_en_i;    -- (no hay volcado: se da por hecho)
   floppy_no_disk_o      <= fdd_ut_nodisk;
   floppy_mfm_done_o     <= '0';
   floppy_sector_count_o <= (others => '0');
   floppy_is_hd_o        <= '0';
   floppy_scan_done_o    <= fdd_ut_done;         -- fin de FORMAT / COPY
   floppy_bad_tracks_o   <= "0000" & fdd_ut_bad;
   floppy_pos_code_o     <= (others => '0');
   floppy_wr_code_o      <= (others => '0');
   floppy_buf_data_o     <= (others => '0');
   floppy_buf_we_o       <= '0';                 -- el buffer de montaje ya no se escribe nunca
   floppy_copy_busy_o    <= fdd_ut_active and floppy_copy_en_i;
   floppy_copy_done_o    <= fdd_ut_done and floppy_copy_en_i;
   floppy_copy_refused_o <= '0';                 -- (el rechazo va por floppy_fmt_refused_o)
   floppy_wb_active_o    <= '0';                 -- nada queda pendiente: se graba al momento
   floppy_wb_pending_o   <= '0';
   floppy_spin_o         <= fdd_spin;
   floppy_wrote_ok_o     <= fdd_ut_wrote;
   floppy_fmt_busy_o     <= fdd_ut_active;
   floppy_fmt_done_o     <= '0';
   floppy_fmt_refused_o  <= fdd_ut_refused;
   floppy_fmt_full_o     <= '0';
   floppy_id_is_cpc_o    <= '0';

   -- QNICE -> core: el acuse de vdrives. Un solo bit, nivel mantenido durante toda la
   -- transferencia, asi que xpm_cdc_single es exactamente la primitiva adecuada.
   i_cdc_sd_ack : xpm_cdc_single
      generic map (
         -- SRC_INPUT_REG=1: el ack que llega no es una salida de registro limpia, es el OR de
         -- los dos bits por unidad que hace mega65.vhd (mismo criterio que Amstrad.sv:776,
         -- "sd_ack(|sd_ack)"), o sea combinacional. El registro de entrada del XPM lo limpia.
         SRC_INPUT_REG => 1
      )
      port map (
         src_clk  => qnice_clk_i,
         src_in   => qnice_sd_ack_i,
         dest_clk => clk_main_i,
         dest_out => main_sd_ack
      ); -- i_cdc_sd_ack

end architecture synthesis;
