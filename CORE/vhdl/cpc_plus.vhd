----------------------------------------------------------------------------------
-- CPC4MEGA65 (v1.5, Milestone 9, fase 1): el ASIC del CPC+ (6128+), lo minimo para arrancar
-- el cartucho de sistema
--
-- Con un cartucho .CPR cargado (cpc_roms.vhd, plus_i = '1') el CPC es un 6128+: no tiene ROMs
-- propias, la ROM baja y la alta salen de las paginas de 16 KB del cartucho, y el Gate Array
-- pinta con la paleta de 12 bits del ASIC. Este bloque mira el bus del Z80 (no lo conduce, salvo
-- las lecturas de la pagina del ASIC) y decide:
--
--   1. Desbloqueo del ASIC. La secuencia de 17 bytes escrita en el selector de registro del
--      CRTC (&BCxx): asic_unlock.v, copiado tal cual del fork de renaudguerin.
--
--   2. MMU del cartucho (reglas del ASIC, igual que rtl/plus/plus_mmu.v de ese fork):
--        ROM alta (&C000-&FFFF), elegida con el puerto de seleccion de ROM (&DFxx, A13=0):
--          128..255 -> pagina valor(4:0); 7 -> pagina 3 (AMSDOS); el resto -> pagina 1 (BASIC)
--        ROM baja: RMR2 (Gate Array, 101xxxxx, solo con el ASIC desbloqueado):
--          bits 4:3 = posicion (00 &0000, 01 &4000, 10 &8000, 11 &0000 + pagina del ASIC en
--          &4000-&7FFF), bits 2:0 = pagina del cartucho (0..7).
--        Las dos se apagan con los bits 2 y 3 del MRER del Gate Array (100xxxxx), igual que en
--        un CPC normal. El Gate Array ya no ve las escrituras 101xxxxx con el ASIC desbloqueado
--        (PLUS_UNLOCKED en ga40010.sv).
--      Cache de paginas (decision de Dani, cartuchos de hasta 512 KB): el cartucho entero esta en
--      la HyperRAM (cpc_cart.vhd) y la BRAM de la ROM alta guarda 16 paginas. La tabla de aqui dice
--      en que hueco esta cada pagina. Al cargar, la pagina n (0..15) esta en el hueco n. Si el
--      Z80 lee de una pagina que no esta, se le para (wait_o) mientras cpc_cart la copia a un
--      hueco (por turnos, sin tocar los de la ROM baja y alta en uso). Una pagina 16..31 que el
--      cartucho no trae se refleja en la 0..15, como en un cartucho real sin esas lineas.
--
--   3. Pagina del ASIC (&4000-&7FFF con RMR2 posicion 11). &4000-&4FFF RAM de sprites y
--      &6000-&607F sus registros (cpc_plus_spr.vhd); &6400-&643F paleta (32 entradas: plumas
--      0..15, borde 16 y plumas de sprites 17..31, cada una {R, B} en el byte par y {0, G} en el
--      impar); &6800 PRI, &6801 SPLT, &6802/3 SSA, &6804 SSCR, &6805 IVR; &6808-&680F entradas
--      analogicas (sin mando); &6C00-&6C0F DMA (cpc_plus_dma.vhd). Mientras la pagina esta
--      abierta la RAM de debajo no se lee ni se escribe.
--
--   3b. Interrupciones (fase 2). Con PRI = 0 manda el contador de 52 lineas del Gate Array como
--      en un CPC. Con PRI <> 0 esa no llega al Z80 y salta la del ASIC al acabar el HSYNC de la
--      linea {VC, RC} = PRI. Las del DMA se suman. En IM 2 el vector es IVR(7:3) & fuente & 0
--      (11 raster, 00 DMA 2, 01 DMA 1, 10 DMA 0); el reconocimiento borra la raster y, con IVR
--      bit 0 = 0, la del DMA. El bit 4 del MRER tambien borra la raster.
--
--   4. Escrituras de color del Gate Array (01xxxxxx). En un Plus de verdad el ASIC las recoge y
--      escribe en su paleta el color equivalente de 12 bits. La tabla de equivalencias es la de
--      asic_regs.v (legacy_colour_gbr) del mismo fork.
--
--   5. Video. En modo Plus el Gate Array pinta con tintas identidad (pluma i -> codigo i, borde
--      -> 16) y saca ese codigo por pen_i; aqui se busca en la paleta y sale RGB de 8 bits, con
--      la misma latencia que color_mix.sv (un registro con ce_pix).
--
-- Origen: las reglas del ASIC (MMU, RMR2, desbloqueo, formato y tabla de la paleta) vienen del
-- fork Plus/GX4000 de renaudguerin (https://github.com/renaudguerin/Amstrad_MiSTer, GPL, ver su
-- CREDITS.md), que a su vez cita la documentacion Arnold V del ASIC y CPCWiki. Solo se ha
-- copiado asic_unlock.v; lo demas esta reescrito aqui en VHDL para este core.
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpc_plus is
   port (
      clk_i          : in  std_logic;
      reset_i        : in  std_logic;                       -- reset del CPC
      plus_i         : in  std_logic;                       -- hay cartucho: modo 6128+

      -- Bus del Z80 (Amstrad_motherboard)
      cpu_addr_i     : in  std_logic_vector(15 downto 0);
      cpu_dout_i     : in  std_logic_vector(7 downto 0);
      iorq_i         : in  std_logic;
      wr_i           : in  std_logic;
      mem_rd_i       : in  std_logic;
      mem_wr_i       : in  std_logic;

      unlocked_o     : out std_logic;                       -- al Gate Array (PLUS_UNLOCKED)
      cart_rd_o      : out std_logic;                       -- esta lectura es del cartucho
      cart_page_o    : out std_logic_vector(3 downto 0);    -- hueco de la cache (banco de la BRAM)
      wait_o         : out std_logic;                       -- pagina fuera de la cache: Z80 en WAIT
      pages_i        : in  std_logic_vector(31 downto 0);   -- paginas que trae el cartucho
      cold_i         : in  std_logic;                       -- M9203: cartucho de sistema, cache vacia al empezar
      fill_tgl_o     : out std_logic;                       -- cambia = copiar fill_page_o a fill_slot_o
      fill_page_o    : out std_logic_vector(4 downto 0);
      fill_slot_o    : out std_logic_vector(3 downto 0);
      fill_done_i    : in  std_logic;                       -- pulso: copia terminada
      asic_sel_o     : out std_logic;                       -- el acceso es a la pagina del ASIC
      asic_q_o       : out std_logic_vector(7 downto 0);    -- lo que lee el Z80 de ella

      -- Fases 2 y 3: interrupciones, pantalla partida, scroll, DMA
      m1_i           : in  std_logic;
      crtc_hs_i      : in  std_logic;                       -- HSYNC/VSYNC del CRTC sin filtrar
      crtc_vs_i      : in  std_logic;
      crtc_row_i     : in  std_logic_vector(6 downto 0);    -- VC
      crtc_ra_i      : in  std_logic_vector(4 downto 0);    -- RC
      crtc_in_adj_i  : in  std_logic;
      ga_int_i       : in  std_logic;                       -- interrupcion del contador del GA
      splt_o         : out std_logic_vector(7 downto 0);
      ssa_o          : out std_logic_vector(13 downto 0);
      vscroll_o      : out std_logic_vector(2 downto 0);
      int_o          : out std_logic;                       -- interrupcion del ASIC al Z80
      ga_int_off_o   : out std_logic;                       -- PRI <> 0: la del GA no llega
      ivec_o         : out std_logic_vector(7 downto 0);    -- vector en el reconocimiento (IM 2)
      psg_we_o       : out std_logic;
      psg_reg_o      : out std_logic_vector(3 downto 0);
      psg_data_o     : out std_logic_vector(7 downto 0);
      dma_req_o      : out std_logic;
      dma_addr_o     : out std_logic_vector(15 downto 0);
      dma_ack_i      : in  std_logic;
      dma_data_i     : in  std_logic_vector(15 downto 0);

      -- Video
      ce_pix_i       : in  std_logic;
      pen_i          : in  std_logic_vector(5 downto 0);    -- {blank, codigo} del Gate Array
      disp_i         : in  std_logic;                       -- el pixel de pen_i es de pantalla
      red_o          : out std_logic_vector(7 downto 0);
      green_o        : out std_logic_vector(7 downto 0);
      blue_o         : out std_logic_vector(7 downto 0)
   );
end entity cpc_plus;

architecture synthesis of cpc_plus is

   function to_std_logic(b : boolean) return std_logic is
   begin
      if b then return '1'; end if;
      return '0';
   end function to_std_logic;

   -- {G, R, B}, 4 bits cada uno (asic_regs.v, legacy_colour_gbr)
   type t_pal is array (0 to 31) of std_logic_vector(11 downto 0);
   constant C_LEGACY : t_pal := (
      x"666", x"666", x"F06", x"FF6", x"006", x"0F6", x"606", x"6F6",
      x"0F6", x"FF6", x"FF0", x"FFF", x"0F0", x"0FF", x"6F0", x"6FF",
      x"006", x"F06", x"F00", x"F0F", x"000", x"00F", x"600", x"60F",
      x"066", x"F66", x"F60", x"F6F", x"060", x"06F", x"660", x"66F");

   signal pal          : t_pal := (others => x"000");

   signal io_wr        : std_logic;
   signal io_wr_d      : std_logic := '0';
   signal io_wr_rise   : std_logic;
   signal mem_wr_d     : std_logic := '0';
   signal mem_wr_rise  : std_logic;

   signal unlocked     : std_logic;
   signal crtc_strobe  : std_logic;

   signal rmr2         : std_logic_vector(4 downto 0) := (others => '0');
   signal romsel       : std_logic_vector(7 downto 0) := (others => '0');
   signal lrom_off     : std_logic := '0';
   signal hrom_off     : std_logic := '0';
   signal pensel       : std_logic_vector(4 downto 0) := (others => '0');

   signal low_loc      : std_logic_vector(1 downto 0);
   signal aspage_on    : std_logic;
   signal asic_sel     : std_logic;
   signal high_page    : std_logic_vector(4 downto 0);
   signal pal_idx      : natural range 0 to 31;

   signal rgb          : std_logic_vector(11 downto 0) := (others => '0');

   -- Fases 2 y 3
   signal off          : std_logic_vector(13 downto 0);      -- desplazamiento en la pagina del ASIC
   signal asic_wr      : std_logic;
   signal pri          : std_logic_vector(7 downto 0) := (others => '0');
   signal splt         : std_logic_vector(7 downto 0) := (others => '0');
   signal ssa          : std_logic_vector(13 downto 0) := (others => '0');
   signal sscr         : std_logic_vector(7 downto 0) := (others => '0');
   signal ivr          : std_logic_vector(7 downto 0) := x"01";
   signal r_flag       : std_logic := '0';                   -- interrupcion raster programable
   signal hs_d         : std_logic := '0';
   signal last_raster  : std_logic := '1';                   -- DCSR bit 7: el ultimo INTACK fue raster
   signal intack       : std_logic;
   signal intack_d     : std_logic := '0';
   signal ivec         : std_logic_vector(7 downto 0) := x"FF";
   signal raster_pend  : std_logic;
   signal dma_irq      : std_logic_vector(2 downto 0);
   signal dma_clr      : std_logic_vector(2 downto 0) := (others => '0');
   signal dcsr         : std_logic_vector(6 downto 0);
   signal spr_ram_q    : std_logic_vector(3 downto 0);
   signal spr_ram_we   : std_logic;
   signal spr_reg_we   : std_logic;
   signal dma_we       : std_logic;
   signal spr_reg_q    : std_logic_vector(7 downto 0);
   signal spr_col      : std_logic_vector(3 downto 0);
   signal spr_x        : unsigned(9 downto 0);
   type t_pens is array (0 to 15) of std_logic_vector(4 downto 0);
   signal pen_hist     : t_pens := (others => (others => '0'));

   -- Cache de paginas
   type t_slot_of is array (0 to 31) of unsigned(3 downto 0);
   type t_page_of is array (0 to 15) of unsigned(4 downto 0);
   function init_slot_of return t_slot_of is
      variable r : t_slot_of;
   begin
      for p in 0 to 31 loop r(p) := to_unsigned(p mod 16, 4); end loop;
      return r;
   end function;
   function init_page_of return t_page_of is
      variable r : t_page_of;
   begin
      for k in 0 to 15 loop r(k) := to_unsigned(k, 5); end loop;
      return r;
   end function;
   signal slot_of      : t_slot_of := init_slot_of;   -- pagina n en el hueco n
   signal page_of      : t_page_of := init_page_of;
   signal resident     : std_logic_vector(31 downto 0) := x"0000FFFF";
   signal req_page     : unsigned(4 downto 0);
   signal eff_page     : unsigned(4 downto 0);
   signal low_eff      : unsigned(4 downto 0);
   signal high_eff     : unsigned(4 downto 0);
   signal cart_hit     : std_logic;   -- la lectura es del cartucho (este o no en la cache)
   signal miss         : std_logic;
   signal filling      : std_logic := '0';
   signal fill_tgl     : std_logic := '0';
   signal fill_page    : unsigned(4 downto 0) := (others => '0');
   signal fill_slot    : unsigned(3 downto 0) := (others => '0');
   signal rr           : unsigned(3 downto 0) := (others => '0');

   -- La pagina que de verdad se lee: 16..31 que no estan en el cartucho se reflejan en 0..15
   function mirror(p : unsigned(4 downto 0); pages : std_logic_vector(31 downto 0)) return unsigned is
   begin
      if p(4) = '1' and pages(to_integer(p)) = '0' then
         return '0' & p(3 downto 0);
      end if;
      return p;
   end function mirror;
   signal reset_n_r    : std_logic := '0';

begin

   io_wr       <= iorq_i and wr_i;
   io_wr_rise  <= io_wr and not io_wr_d;
   mem_wr_rise <= mem_wr_i and not mem_wr_d;

   -- Selector de registro del CRTC: &BC00 (A14 = 0, A9 = 0, A8 = 0)
   crtc_strobe <= io_wr_rise and plus_i and not cpu_addr_i(14) and not cpu_addr_i(9) and not cpu_addr_i(8);

   i_asic_unlock : entity work.asic_unlock
      port map (
         clk                  => clk_i,
         RESET_N              => reset_n_r,
         write_strobe         => crtc_strobe,
         write_data           => cpu_dout_i,
         unlocked             => unlocked,
         sna_load             => '0',
         sna_unlock           => '0',
         sna_seq_state        => (others => '0'),
         snap_unlock_progress => open
      ); -- i_asic_unlock

   unlocked_o <= unlocked and plus_i;

   -- asic_unlock.v tiene reset asincrono: se le da registrado, sin glitches
   p_reset : process (clk_i)
   begin
      if rising_edge(clk_i) then
         reset_n_r <= not reset_i;
      end if;
   end process p_reset;

   ----------------------------------------------------------------------------------------------
   -- Registros que el ASIC espia del bus
   ----------------------------------------------------------------------------------------------

   p_regs : process (clk_i)
   begin
      if rising_edge(clk_i) then
         io_wr_d  <= io_wr;
         mem_wr_d <= mem_wr_i;

         if io_wr_rise = '1' then
            -- Gate Array: A15 = 0, A14 = 1
            if cpu_addr_i(15 downto 14) = "01" then
               case cpu_dout_i(7 downto 6) is
                  when "00" =>                                     -- seleccion de pluma
                     pensel <= cpu_dout_i(4 downto 0);
                  when "01" =>                                     -- color de la pluma
                     if pensel(4) = '1' then
                        pal(16) <= C_LEGACY(to_integer(unsigned(cpu_dout_i(4 downto 0))));
                     else
                        pal(to_integer(unsigned(pensel(3 downto 0)))) <=
                           C_LEGACY(to_integer(unsigned(cpu_dout_i(4 downto 0))));
                     end if;
                  when "10" =>
                     if cpu_dout_i(5) = '1' and unlocked = '1' then
                        rmr2 <= cpu_dout_i(4 downto 0);                -- RMR2
                     else
                        lrom_off <= cpu_dout_i(2);                     -- MRER
                        hrom_off <= cpu_dout_i(3);
                        if cpu_dout_i(4) = '1' then
                           r_flag <= '0';                              -- borra la raster del ASIC
                        end if;
                     end if;
                  when others =>
                     null;                                             -- RAM (lo hace la MMU)
               end case;
            end if;

            -- Seleccion de ROM alta: A13 = 0
            if cpu_addr_i(13) = '0' then
               romsel <= cpu_dout_i;
            end if;
         end if;

         -- Paleta en la pagina del ASIC: &6400-&643F
         if mem_wr_rise = '1' and asic_sel = '1' and cpu_addr_i(13 downto 6) = "10010000" then
            if cpu_addr_i(0) = '0' then
               pal(pal_idx)(7 downto 0)  <= cpu_dout_i;                -- {R, B}
            else
               pal(pal_idx)(11 downto 8) <= cpu_dout_i(3 downto 0);    -- G
            end if;
         end if;

         -- Fases 2 y 3: &6800-&6805
         if asic_wr = '1' and off(13 downto 3) = "10100000000" then
            case off(2 downto 0) is
               when "000"  => pri  <= cpu_dout_i;
               when "001"  => splt <= cpu_dout_i;
               when "010"  => ssa(13 downto 8) <= cpu_dout_i(5 downto 0);
               when "011"  => ssa(7 downto 0)  <= cpu_dout_i;
               when "100"  => sscr <= cpu_dout_i;
               when "101"  => ivr  <= cpu_dout_i;
               when others => null;
            end case;
         end if;

         -- Interrupcion raster programable: al empezar el HSYNC de la linea {VC, RC} = PRI
         -- (el core de renaudguerin, verificado en un 6128 Plus real, la dispara al empezar el
         -- HSYNC que ve el Gate Array, un caracter despues del del CRTC).
         hs_d <= crtc_hs_i;
         if hs_d = '0' and crtc_hs_i = '1' and pri /= x"00" and crtc_in_adj_i = '0' and
            std_logic_vector'(crtc_row_i(5 downto 0) & crtc_ra_i(2 downto 0)) = std_logic_vector'('0' & pri) then
            r_flag <= '1';
         end if;

         -- Reconocimiento (M1 + IORQ): se fija el vector al empezar y se borra la fuente
         intack_d <= intack;
         dma_clr  <= (others => '0');
         if intack = '1' and intack_d = '0' then
            -- DCSR bit 7 dice si el ULTIMO reconocimiento fue de la raster (la del ASIC o la
            -- normal del Gate Array) y se mantiene hasta el siguiente. Los manejadores en IM 1
            -- leen &6C0F despues del reconocimiento para saber si es raster o DMA: si aqui se
            -- leyera la peticion en curso (ya borrada) creerian que es DMA. M9201 lo hacia asi.
            last_raster <= raster_pend;
            if raster_pend = '1' then
               ivec <= ivr(7 downto 3) & "110";
               r_flag <= '0';
            elsif dma_irq(2) = '1' then
               ivec <= ivr(7 downto 3) & "000";
               dma_clr(2) <= not ivr(0);
            elsif dma_irq(1) = '1' then
               ivec <= ivr(7 downto 3) & "010";
               dma_clr(1) <= not ivr(0);
            else
               ivec <= ivr(7 downto 3) & "100";
               dma_clr(0) <= not ivr(0);
            end if;
         end if;

         if reset_i = '1' then
            pri      <= (others => '0');
            splt     <= (others => '0');
            ssa      <= (others => '0');
            sscr     <= (others => '0');
            ivr      <= x"01";
            r_flag   <= '0';
            last_raster <= '1';
            rmr2     <= (others => '0');
            romsel   <= (others => '0');
            lrom_off <= '0';
            hrom_off <= '0';
            pensel   <= (others => '0');
            -- Un reset del Gate Array deja las plumas en el color 0 (gris) y el borde en el 16
            for i in 0 to 15 loop
               pal(i) <= C_LEGACY(0);
            end loop;
            pal(16) <= C_LEGACY(16);
         end if;
      end if;
   end process p_regs;

   pal_idx <= to_integer(unsigned(cpu_addr_i(5 downto 1)));

   off     <= cpu_addr_i(13 downto 0);
   asic_wr <= mem_wr_rise and asic_sel;
   intack  <= m1_i and iorq_i;

   -- Con PRI = 0 la raster es la del contador del Gate Array, como en un CPC normal
   raster_pend  <= r_flag when pri /= x"00" else ga_int_i;
   int_o        <= plus_i and ((r_flag and to_std_logic(pri /= x"00")) or dma_irq(0) or dma_irq(1) or dma_irq(2));
   ga_int_off_o <= plus_i and to_std_logic(pri /= x"00");
   ivec_o       <= ivec;
   splt_o       <= splt;
   ssa_o        <= ssa;
   vscroll_o    <= sscr(6 downto 4);

   spr_ram_we <= asic_wr and to_std_logic(off(13 downto 12) = "00");
   spr_reg_we <= asic_wr and to_std_logic(off(13 downto 7) = "1000000");
   dma_we     <= asic_wr and to_std_logic(off(13 downto 4) = "1011000000");

   i_spr : entity work.cpc_plus_spr
      port map (
         clk_i      => clk_i,
         reset_i    => reset_i,
         ram_we_i   => spr_ram_we,
         ram_addr_i => off(11 downto 0),
         ram_d_i    => cpu_dout_i(3 downto 0),
         ram_q_o    => spr_ram_q,
         reg_we_i   => spr_reg_we,
         reg_addr_i => off(6 downto 0),
         reg_d_i    => cpu_dout_i,
         reg_q_o    => spr_reg_q,
         ce_pix_i   => ce_pix_i,
         disp_i     => disp_i,
         vsync_i    => crtc_vs_i,
         col_o      => spr_col,
         x_o        => spr_x
      ); -- i_spr

   i_dma : entity work.cpc_plus_dma
      port map (
         clk_i      => clk_i,
         reset_i    => reset_i,
         run_i      => plus_i,
         hsync_i    => crtc_hs_i,
         we_i       => dma_we,
         addr_i     => off(3 downto 0),
         d_i        => cpu_dout_i,
         dcsr_o     => dcsr,
         irq_o      => dma_irq,
         irq_clr_i  => dma_clr,
         mem_req_o  => dma_req_o,
         mem_addr_o => dma_addr_o,
         mem_ack_i  => dma_ack_i,
         mem_data_i => dma_data_i,
         psg_we_o   => psg_we_o,
         psg_reg_o  => psg_reg_o,
         psg_data_o => psg_data_o
      ); -- i_dma

   ----------------------------------------------------------------------------------------------
   -- Decodificacion de memoria (combinacional, igual que el Gate Array)
   ----------------------------------------------------------------------------------------------

   -- v1.7 (auditoria A2-05): la pagina del ASIC depende solo de RMR2, como en el fork de renaudguerin
   -- (plus_mmu.v: asic_page_on cambia solo al escribir RMR2). RMR2 solo se escribe con el ASIC
   -- desbloqueado, pero volver a bloquearlo ya no cierra la pagina.
   aspage_on <= plus_i when rmr2(4 downto 3) = "11" else '0';
   asic_sel  <= aspage_on and (mem_rd_i or mem_wr_i) when cpu_addr_i(15 downto 14) = "01" else '0';
   asic_sel_o <= asic_sel;

   low_loc   <= "00" when rmr2(4 downto 3) = "11" else rmr2(4 downto 3);

   high_page <= romsel(4 downto 0) when romsel(7) = '1' else
                "00011"            when romsel = x"07" else
                "00001";

   -- Pagina pedida: la de la ROM alta en &C000-&FFFF, la de la ROM baja en el resto (la BRAM
   -- necesita la direccion tambien fuera del ciclo de lectura: su dato sale un ciclo despues).
   req_page <= unsigned(high_page) when cpu_addr_i(15 downto 14) = "11" else "00" & unsigned(rmr2(2 downto 0));
   eff_page <= mirror(req_page, pages_i);
   low_eff  <= mirror("00" & unsigned(rmr2(2 downto 0)), pages_i);
   high_eff <= mirror(unsigned(high_page), pages_i);

   p_decode : process (all)
   begin
      cart_hit <= '0';
      if plus_i = '1' and mem_rd_i = '1' and asic_sel = '0' then
         if cpu_addr_i(15 downto 14) = "11" and hrom_off = '0' then
            cart_hit <= '1';
         elsif cpu_addr_i(15 downto 14) = low_loc and lrom_off = '0' then
            cart_hit <= '1';
         end if;
      end if;
   end process p_decode;

   cart_rd_o   <= cart_hit;
   cart_page_o <= std_logic_vector(slot_of(to_integer(eff_page)));
   miss        <= cart_hit and not resident(to_integer(eff_page));
   wait_o      <= miss;

   ----------------------------------------------------------------------------------------------
   -- Cache: una copia cada vez. El hueco se elige por turnos, saltando los que tienen la pagina
   -- de la ROM baja o de la alta en uso (si no, una rutina que salta entre las dos se pisaria).
   ----------------------------------------------------------------------------------------------

   p_cache : process (clk_i)
      variable v_slot : unsigned(3 downto 0);
      variable v_prot_lo, v_prot_hi : unsigned(3 downto 0);
      variable v_lo_ok, v_hi_ok : boolean;
   begin
      if rising_edge(clk_i) then
         if plus_i = '0' then
            -- Sin cartucho (o mientras se carga): la pagina n en el hueco n
            slot_of  <= init_slot_of;
            page_of  <= init_page_of;
            -- El de juego llega con las paginas 0..15 ya en sus huecos; el de sistema (M9203), no
            if cold_i = '1' then
               resident <= (others => '0');
            else
               resident <= x"0000FFFF";
            end if;
            filling  <= '0';
            rr       <= (others => '0');
         elsif filling = '0' then
            if miss = '1' then
               v_prot_lo := slot_of(to_integer(low_eff));
               v_prot_hi := slot_of(to_integer(high_eff));
               v_lo_ok   := resident(to_integer(low_eff)) = '1';
               v_hi_ok   := resident(to_integer(high_eff)) = '1';
               v_slot    := rr;
               for t in 0 to 2 loop
                  if (v_lo_ok and v_slot = v_prot_lo) or (v_hi_ok and v_slot = v_prot_hi) then
                     v_slot := v_slot + 1;
                  end if;
               end loop;
               resident(to_integer(page_of(to_integer(v_slot)))) <= '0';   -- el que sale
               fill_page <= eff_page;
               fill_slot <= v_slot;
               fill_tgl  <= not fill_tgl;
               filling   <= '1';
            end if;
         elsif fill_done_i = '1' then
            slot_of(to_integer(fill_page)) <= fill_slot;
            page_of(to_integer(fill_slot)) <= fill_page;
            resident(to_integer(fill_page)) <= '1';
            rr      <= fill_slot + 1;
            filling <= '0';
         end if;
      end if;
   end process p_cache;

   fill_tgl_o  <= fill_tgl;
   fill_page_o <= std_logic_vector(fill_page);
   fill_slot_o <= std_logic_vector(fill_slot);

   p_asic_read : process (all)
   begin
      asic_q_o <= x"FF";
      if off(13 downto 12) = "00" then                         -- &4000-&4FFF RAM de sprites
         asic_q_o <= x"0" & spr_ram_q;
      elsif off(13 downto 7) = "1000000" then                  -- &6000-&607F sprites
         asic_q_o <= spr_reg_q;
      elsif off(13 downto 3) = "10100000001" then              -- &6808-&680F analogicas (sin mando)
         if off(2 downto 0) = "101" or off(2 downto 0) = "111" then
            asic_q_o <= x"00";
         else
            asic_q_o <= x"3F";
         end if;
      elsif off(13 downto 4) = "1011000000" then               -- &6C00-&6C0F DCSR
         asic_q_o <= last_raster & dcsr;
      elsif cpu_addr_i(13 downto 6) = "10010000" then
         if cpu_addr_i(0) = '0' then
            asic_q_o <= pal(pal_idx)(7 downto 0);
         else
            asic_q_o <= x"0" & pal(pal_idx)(11 downto 8);
         end if;
      end if;
   end process p_asic_read;

   ----------------------------------------------------------------------------------------------
   -- Video: pluma -> paleta de 12 bits
   ----------------------------------------------------------------------------------------------

   -- Prioridad: borde, sprites (0 delante), pantalla. El scroll fino horizontal (SSCR 3:0) retrasa
   -- la pantalla pero no los sprites; con SSCR bit 7 los 16 primeros pixeles son borde.
   p_video : process (clk_i)
      variable v_pen : std_logic_vector(4 downto 0);
   begin
      if rising_edge(clk_i) then
         if ce_pix_i = '1' then
            pen_hist(0) <= pen_i(4 downto 0);
            for i in 1 to 15 loop
               pen_hist(i) <= pen_hist(i - 1);
            end loop;
            if sscr(3 downto 0) = "0000" then
               v_pen := pen_i(4 downto 0);
            else
               v_pen := pen_hist(to_integer(unsigned(sscr(3 downto 0))) - 1);
            end if;
            if pen_i(5) = '1' then
               rgb <= (others => '0');
            elsif disp_i = '0' or (sscr(7) = '1' and spr_x < 16) then
               rgb <= pal(16);
            elsif spr_col /= "0000" then
               rgb <= pal(16 + to_integer(unsigned(spr_col)));
            elsif v_pen(4) = '1' then
               rgb <= pal(16);
            else
               rgb <= pal(to_integer(unsigned(v_pen(3 downto 0))));
            end if;
         end if;
      end if;
   end process p_video;

   -- 4 bits -> 8 bits: 0..15 -> 0..255
   green_o <= rgb(11 downto 8) & rgb(11 downto 8);
   red_o   <= rgb(7 downto 4)  & rgb(7 downto 4);
   blue_o  <= rgb(3 downto 0)  & rgb(3 downto 0);

end architecture synthesis;
