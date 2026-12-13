-- CPC4MEGA65 v1.4: modelos de comportamiento, SOLO PARA SIMULACION CON GHDL, de las primitivas
-- XPM de Xilinx que usan cpc_roms/cpc_sna/cpc_tape (xpm_cdc_*), y de axi_fifo (avm_fifo). Se
-- analizan en la libreria xpm (las xpm_cdc_*) y en work (axi_fifo). No son las primitivas de
-- verdad: un sincronizador de dos etapas y un FIFO de dos relojes sin metaestabilidad. Ojo con
-- xpm_cdc_handshake: dest_out ya es valido en el primer ciclo con dest_req alto, como en la
-- primitiva real (una version anterior de este modelo lo daba un ciclo tarde y parecia un fallo
-- de cpc_sna).

library ieee; use ieee.std_logic_1164.all;
package vcomponents is
component xpm_cdc_handshake generic (DEST_EXT_HSK:integer:=1; DEST_SYNC_FF:integer:=4; INIT_SYNC_FF:integer:=0; SIM_ASSERT_CHK:integer:=0; SRC_SYNC_FF:integer:=4; WIDTH:integer:=1);
 port (dest_out: out std_logic_vector(WIDTH-1 downto 0); dest_req: out std_logic; src_rcv: out std_logic; dest_ack: in std_logic:='0'; dest_clk: in std_logic; src_clk: in std_logic; src_in: in std_logic_vector(WIDTH-1 downto 0); src_send: in std_logic); end component;
component xpm_cdc_array_single generic (DEST_SYNC_FF:integer:=4; INIT_SYNC_FF:integer:=0; SIM_ASSERT_CHK:integer:=0; SRC_INPUT_REG:integer:=1; WIDTH:integer:=2);
 port (dest_out: out std_logic_vector(WIDTH-1 downto 0); dest_clk: in std_logic; src_clk: in std_logic; src_in: in std_logic_vector(WIDTH-1 downto 0)); end component;
component xpm_cdc_single generic (DEST_SYNC_FF:integer:=4; INIT_SYNC_FF:integer:=0; SIM_ASSERT_CHK:integer:=0; SRC_INPUT_REG:integer:=1);
 port (dest_out: out std_logic; dest_clk: in std_logic; src_clk: in std_logic; src_in: in std_logic); end component;
end package;

library ieee; use ieee.std_logic_1164.all;
entity xpm_cdc_array_single is generic (DEST_SYNC_FF:integer:=4; INIT_SYNC_FF:integer:=0; SIM_ASSERT_CHK:integer:=0; SRC_INPUT_REG:integer:=1; WIDTH:integer:=2);
 port (dest_out: out std_logic_vector(WIDTH-1 downto 0); dest_clk: in std_logic; src_clk: in std_logic; src_in: in std_logic_vector(WIDTH-1 downto 0)); end;
architecture sim of xpm_cdc_array_single is signal s,a,b: std_logic_vector(WIDTH-1 downto 0) := (others=>'0'); begin
 process(src_clk) begin if rising_edge(src_clk) then s<=src_in; end if; end process;
 process(dest_clk) begin if rising_edge(dest_clk) then a<=s; b<=a; end if; end process; dest_out<=b; end;

library ieee; use ieee.std_logic_1164.all;
entity xpm_cdc_single is generic (DEST_SYNC_FF:integer:=4; INIT_SYNC_FF:integer:=0; SIM_ASSERT_CHK:integer:=0; SRC_INPUT_REG:integer:=1);
 port (dest_out: out std_logic; dest_clk: in std_logic; src_clk: in std_logic; src_in: in std_logic); end;
architecture sim of xpm_cdc_single is signal s,a,b: std_logic:='0'; begin
 process(src_clk) begin if rising_edge(src_clk) then s<=src_in; end if; end process;
 process(dest_clk) begin if rising_edge(dest_clk) then a<=s; b<=a; end if; end process; dest_out<=b; end;

-- handshake: modelo de comportamiento del protocolo de cuatro fases de UG974
library ieee; use ieee.std_logic_1164.all;
entity xpm_cdc_handshake is generic (DEST_EXT_HSK:integer:=1; DEST_SYNC_FF:integer:=4; INIT_SYNC_FF:integer:=0; SIM_ASSERT_CHK:integer:=0; SRC_SYNC_FF:integer:=4; WIDTH:integer:=1);
 port (dest_out: out std_logic_vector(WIDTH-1 downto 0); dest_req: out std_logic; src_rcv: out std_logic; dest_ack: in std_logic:='0'; dest_clk: in std_logic; src_clk: in std_logic; src_in: in std_logic_vector(WIDTH-1 downto 0); src_send: in std_logic); end;
architecture sim of xpm_cdc_handshake is
 signal src_hold: std_logic_vector(WIDTH-1 downto 0) := (others=>'0'); signal send_r, req_s1, req_s2, req_d, ack_int, ack_s1, ack_s2: std_logic := '0';
 signal dreq: std_logic := '0';
begin
 process(src_clk) begin if rising_edge(src_clk) then send_r <= src_send; if src_send='1' and send_r='0' then src_hold <= src_in; end if; ack_s1<=ack_int; ack_s2<=ack_s1; end if; end process;
 src_rcv <= ack_s2;
 process(dest_clk) begin if rising_edge(dest_clk) then req_s1<=send_r; req_s2<=req_s1; req_d<=req_s2;
   if req_s1='1' and req_s2='0' then dest_out<=src_hold; end if;
   end if; end process;
 g0: if DEST_EXT_HSK=0 generate dest_req <= req_s2 and not req_d when rising_edge(dest_clk) ; ack_int <= req_s2 when rising_edge(dest_clk); end generate;
 g1: if DEST_EXT_HSK=1 generate dest_req <= req_s2; ack_int <= dest_ack; end generate;
end;

-- axi_fifo: FIFO de comportamiento de dos relojes
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity axi_fifo is generic (G_DEPTH:natural; G_FILL_SIZE:natural; G_DATA_SIZE:natural; G_USER_SIZE:natural);
 port (s_aclk_i: in std_logic; s_aresetn_i: in std_logic; s_axis_tready_o: out std_logic; s_axis_tvalid_i: in std_logic;
 s_axis_tdata_i: in std_logic_vector(G_DATA_SIZE-1 downto 0); s_axis_tkeep_i: in std_logic_vector(G_DATA_SIZE/8-1 downto 0); s_axis_tlast_i: in std_logic;
 s_axis_tuser_i: in std_logic_vector(G_USER_SIZE-1 downto 0); s_fill_o: out std_logic_vector(G_FILL_SIZE-1 downto 0);
 m_aclk_i: in std_logic; m_axis_tready_i: in std_logic; m_axis_tvalid_o: out std_logic; m_axis_tdata_o: out std_logic_vector(G_DATA_SIZE-1 downto 0);
 m_axis_tkeep_o: out std_logic_vector(G_DATA_SIZE/8-1 downto 0); m_axis_tlast_o: out std_logic; m_axis_tuser_o: out std_logic_vector(G_USER_SIZE-1 downto 0);
 m_fill_o: out std_logic_vector(G_FILL_SIZE-1 downto 0)); end;
architecture sim of axi_fifo is
 type mem_t is array(0 to 255) of std_logic_vector(G_DATA_SIZE+G_USER_SIZE-1 downto 0); signal mem: mem_t;
 signal wp, rp: natural := 0;
begin
 s_axis_tready_o <= '1' when wp - rp < G_DEPTH else '0';
 process(s_aclk_i) begin if rising_edge(s_aclk_i) then if s_axis_tvalid_i='1' and wp-rp < G_DEPTH then mem(wp mod 256) <= s_axis_tdata_i & s_axis_tuser_i; wp<=wp+1; end if; end if; end process;
 m_axis_tvalid_o <= '1' when wp /= rp else '0';
 m_axis_tdata_o <= mem(rp mod 256)(G_DATA_SIZE+G_USER_SIZE-1 downto G_USER_SIZE);
 m_axis_tuser_o <= mem(rp mod 256)(G_USER_SIZE-1 downto 0);
 m_axis_tkeep_o <= (others=>'1'); m_axis_tlast_o <= '1'; s_fill_o <= (others=>'0'); m_fill_o <= (others=>'0');
 process(m_aclk_i) begin if rising_edge(m_aclk_i) then if m_axis_tready_i='1' and wp /= rp then rp<=rp+1; end if; end if; end process;
end;
