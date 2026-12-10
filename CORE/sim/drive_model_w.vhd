----------------------------------------------------------------------------------
-- CPC4MEGA65 M5100: drive_model con puertos std_logic solamente, para instanciarlo desde un
-- banco en SystemVerilog (xsim no pasa bien boolean/integer por la frontera de lenguajes).
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity drive_model_w is
port (
   sel_n, motor_n, step_n, dir, side1_n, wdata_n, wgate_n : in std_logic;
   trk0_n, index_n, chg_n, rdata_n, wprot_n : out std_logic;
   disk_in_l : in  std_logic;
   wprot_l   : in  std_logic;
   done_l    : in  std_logic;
   head_o    : out std_logic_vector(7 downto 0);
   wr_ok_o   : out std_logic_vector(15 downto 0);
   wr_bad_o  : out std_logic_vector(15 downto 0);
   fmt_ok_o  : out std_logic_vector(15 downto 0);
   fmt_bad_o : out std_logic_vector(15 downto 0);
   fmt_nsec_o : out std_logic_vector(7 downto 0);
   fmt_gap3_o : out std_logic_vector(7 downto 0);
   fmt_fill_o : out std_logic_vector(7 downto 0);
   wr_del_o  : out std_logic
);
end entity drive_model_w;

architecture sim of drive_model_w is
   signal disk_in, wprot, done_sim, wr_last_del : boolean;
   signal head : integer;
   signal wr_ok, wr_bad, fmt_ok, fmt_bad, fmt_gap3, fmt_nsec, fmt_fill, steps : natural;
begin
   disk_in  <= disk_in_l = '1';
   wprot    <= wprot_l = '1';
   done_sim <= done_l = '1';
   head_o     <= std_logic_vector(to_unsigned(head, 8));
   wr_ok_o    <= std_logic_vector(to_unsigned(wr_ok, 16));
   wr_bad_o   <= std_logic_vector(to_unsigned(wr_bad, 16));
   fmt_ok_o   <= std_logic_vector(to_unsigned(fmt_ok, 16));
   fmt_bad_o  <= std_logic_vector(to_unsigned(fmt_bad, 16));
   fmt_nsec_o <= std_logic_vector(to_unsigned(fmt_nsec mod 256, 8));
   fmt_gap3_o <= std_logic_vector(to_unsigned(fmt_gap3 mod 256, 8));
   fmt_fill_o <= std_logic_vector(to_unsigned(fmt_fill mod 256, 8));
   wr_del_o   <= '1' when wr_last_del else '0';

   i_m : entity work.drive_model
      port map (
         sel_n => sel_n, motor_n => motor_n, step_n => step_n, dir => dir, side1_n => side1_n,
         wdata_n => wdata_n, wgate_n => wgate_n, trk0_n => trk0_n, index_n => index_n,
         chg_n => chg_n, rdata_n => rdata_n, wprot_n => wprot_n,
         disk_in => disk_in, wprot => wprot, done_sim => done_sim, head_o => head,
         wr_ok => wr_ok, wr_bad => wr_bad, fmt_ok => fmt_ok, fmt_bad => fmt_bad,
         fmt_gap3 => fmt_gap3, fmt_nsec => fmt_nsec, fmt_fill => fmt_fill,
         wr_last_del => wr_last_del, steps => steps
      );
end architecture sim;
