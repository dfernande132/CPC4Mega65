// CPC4MEGA65 (v1.7, A2-17): T80pa con los nombres de puerto que usa Amstrad_motherboard.v.
// GHDL --synth saca el T80pa (VHDL) en mayusculas y sin valores por defecto; este envoltorio
// lo renombra a T80pa_ghdl (build.sh) y pone a 0 las entradas que el motherboard no conecta.
module T80pa
(
	input         reset_n,
	input         clk,
	input         cen_p,
	input         cen_n,
	output [15:0] a,
	output  [7:0] do,
	input   [7:0] di,
	output        rd_n,
	output        wr_n,
	output        iorq_n,
	output        mreq_n,
	output        m1_n,
	output        rfsh_n,
	input         busrq_n,
	input         int_n,
	input         nmi_n,
	input         wait_n,
	input         DIRSet,
	input [211:0] DIR
);
	wire halt_n, busak_n;
	wire [211:0] reg_o;
	T80pa_ghdl cpu (
		.RESET_n(reset_n), .CLK(clk), .CEN_p(cen_p), .CEN_n(cen_n),
		.WAIT_n(wait_n), .INT_n(int_n), .NMI_n(nmi_n), .BUSRQ_n(busrq_n),
		.OUT0(1'b0), .DI(di), .R800_mode(1'b0), .DIRSet(DIRSet), .DIR(DIR),
		.M1_n(m1_n), .MREQ_n(mreq_n), .IORQ_n(iorq_n), .RD_n(rd_n), .WR_n(wr_n),
		.RFSH_n(rfsh_n), .HALT_n(halt_n), .BUSAK_n(busak_n), .A(a), .DO(do), .REG(reg_o)
	);
endmodule
