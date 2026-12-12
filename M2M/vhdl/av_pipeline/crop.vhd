----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Optional crop/zoom feature used by the digital pipeline.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2022 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity crop is
   port (
      video_crop_mode_i : in  std_logic;

      -- Input video stream
      video_clk_i       : in  std_logic;
      video_rst_i       : in  std_logic;
      video_ce_i        : in  std_logic;
      video_red_i       : in  std_logic_vector(7 downto 0);
      video_green_i     : in  std_logic_vector(7 downto 0);
      video_blue_i      : in  std_logic_vector(7 downto 0);
      video_hs_i        : in  std_logic;
      video_vs_i        : in  std_logic;
      video_hblank_i    : in  std_logic;
      video_vblank_i    : in  std_logic;

      -- Output video stream
      video_ce_o        : out std_logic;
      video_red_o       : out std_logic_vector(7 downto 0);
      video_green_o     : out std_logic_vector(7 downto 0);
      video_blue_o      : out std_logic_vector(7 downto 0);
      video_hs_o        : out std_logic;
      video_vs_o        : out std_logic;
      video_hblank_o    : out std_logic;
      video_vblank_o    : out std_logic
   );
end entity crop;

architecture synthesis of crop is

   -- CPC4MEGA65 (v1.2, M5105): the constants below were the C64's (320x200 with its borders, as
   -- the framework ships them). On the CPC they cropped the top-left corner of the screen and
   -- "HDMI: Zoom-in" showed about a quarter of the picture, stretched. See doc/m2m/exceptions.md.
   --
   -- The CPC's input stream (CORE/vhdl/main.vhd, video_ce_o = 16 MHz), with the CRTC as the
   -- 6128 firmware programs it (R4=38, R6=25, R7=30) and the visible window that blankgen in
   -- rtl/crt_filter.v cuts: 768 pixels (48 us) x 273 lines. The paper (640x200) starts 60 pixels
   -- (3.75 us) after the left edge and 40 lines below the top edge; the right border is 68
   -- pixels and the bottom one 33 lines.
   --
   -- Zoom keeps the full width and leaves 4 lines of border above and below the paper:
   -- 768x208. The whole 768x273 window is shown as 4:3, so 768x208 is 4/3*273/208 = 1.75,
   -- and 720p at full width (16:9 = 1.78) stretches it by under 2%. A program that moves the
   -- screen outside the standard paper area loses what falls outside those lines.
   constant LEFT_BORDER_IN    : natural := 60;
   constant TOP_BORDER_IN     : natural := 40;
   constant IMAGE_SIZE_X      : natural := 640;
   constant IMAGE_SIZE_Y      : natural := 200;

   -- These are the new desired borders
   constant LEFT_BORDER_NEW   : natural := 60;    -- CPC4MEGA65: full width (was 14)
   constant RIGHT_BORDER_NEW  : natural := 68;    -- CPC4MEGA65: full width (was 14)
   constant TOP_BORDER_NEW    : natural := 4;
   constant BOTTOM_BORDER_NEW : natural := 4;

   constant X_MIN : natural := LEFT_BORDER_IN-LEFT_BORDER_NEW;
   constant X_MAX : natural := LEFT_BORDER_IN+IMAGE_SIZE_X+RIGHT_BORDER_NEW-1;
   constant Y_MIN : natural := TOP_BORDER_IN-TOP_BORDER_NEW;
   constant Y_MAX : natural := TOP_BORDER_IN+IMAGE_SIZE_Y+BOTTOM_BORDER_NEW-1;

   signal video_hblank_d : std_logic;
   signal video_vblank_d : std_logic;
   signal x_count : natural range 0 to 2047;
   signal y_count : natural range 0 to 1023;

   signal crop_active : std_logic;

begin

   p_count : process (video_clk_i)
   begin
      if rising_edge(video_clk_i) then
         if video_ce_i = '1' then
            video_hblank_d <= video_hblank_i;
            video_vblank_d <= video_vblank_i;

            x_count <= x_count + 1;
            if video_hblank_d = '1' and video_hblank_i = '0' then
               x_count <= 0;
               y_count <= y_count + 1;
            end if;

            if video_vblank_d = '1' and video_vblank_i = '0' then
               y_count <= 0;
            end if;
         end if;

         video_ce_o    <= video_ce_i;
         video_red_o   <= video_red_i;
         video_green_o <= video_green_i;
         video_blue_o  <= video_blue_i;
         video_hs_o    <= video_hs_i;
         video_vs_o    <= video_vs_i;
      end if;
   end process p_count;

   crop_active <= video_crop_mode_i when x_count < X_MIN or x_count > X_MAX or
                                         y_count < Y_MIN or y_count > Y_MAX else '0';

   video_hblank_o <= video_hblank_d or crop_active;
   video_vblank_o <= video_vblank_d or crop_active;

end architecture synthesis;

