// CPC4MEGA65 M5100: banco de INTEGRACION de la disquetera fisica: el u765.sv real (parche
// M5100) + cpc_fdd (floppy_phys, fdc_phys, fdd_util) + el modelo de disquetera (drive_model),
// con un Z80 que manda las ordenes como AMSDOS. Es la cadena entera que va en main.vhd, menos
// la placa: comprueba el protocolo ph_* de verdad (ph_q un ciclo despues de ph_addr, los bytes
// a grabar por ph_we...), los tiempos reales de disco, y lo que llega a la superficie.
//
// Reloj de 32 MHz (ce del u765 cada 4: 8 MHz como en la placa). Se ejecuta con xsim:
//   powershell -File E:\CPC4MEGA65\core-m5\CORE\sim\run_xsim.ps1 -Tb tb_fdc_u765
`timescale 1ns/1ps

module tb_fdc_u765;

reg clk = 0;
always #15.625 clk = ~clk;            // 32 MHz
reg [1:0] cediv = 0;
reg ce = 0;
always @(posedge clk) begin cediv <= cediv + 1; ce <= (cediv == 0); end

reg        reset = 1;
reg        motor = 0;
reg        a0 = 0, nRD = 1, nWR = 1;
reg  [7:0] din = 0;
wire [7:0] dout;

wire       ph_req, ph_side, ph_del, ph_ffirst, ph_flast, ph_done, ph_deleted, ph_we;
wire [1:0] ph_op;
wire [7:0] ph_c, ph_h, ph_r, ph_n, ph_fgap, ph_ffill, ph_pcn, ph_q, ph_wd;
wire [15:0] ph_err;
wire [31:0] ph_id;
wire [8:0] ph_addr;
wire       fdd_ready, fdd_wp;

u765 #(.CYCLES(4000)) dut (
	.clk_sys(clk), .ce(ce), .clk_sd(clk), .sd_sel_o(), .sd_sel_sd_i(3'b000),
	.reset(reset), .ready({1'b0, fdd_ready}), .motor({motor, motor}), .available(2'b11), .fast(1'b0),
	.a0(a0), .nRD(nRD), .nWR(nWR), .din(din), .dout(dout),
	.img_mounted(2'b00), .img_wp(1'b0), .img_size(32'd0),
	.tinfo_flush(1'b0), .dbg_state(), .dbg_state2(),
	.sd_lba(), .sd_rd(), .sd_wr(), .sd_ack(1'b0), .sd_ack_sys(1'b0),
	.sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(), .sd_buff_wr(1'b0),
	.ph_en(1'b1), .ph_drv(1'b0), .ph_wp(fdd_wp),
	.ph_req(ph_req), .ph_op(ph_op), .ph_c(ph_c), .ph_h(ph_h), .ph_r(ph_r), .ph_n(ph_n),
	.ph_side(ph_side), .ph_del(ph_del), .ph_ffirst(ph_ffirst), .ph_flast(ph_flast),
	.ph_fgap(ph_fgap), .ph_ffill(ph_ffill), .ph_pcn(ph_pcn),
	.ph_done(ph_done), .ph_err(ph_err), .ph_deleted(ph_deleted), .ph_id(ph_id),
	.ph_addr(ph_addr), .ph_q(ph_q), .ph_we(ph_we), .ph_wd(ph_wd)
);

wire sel_n, motor_n, step_n, dir, side1_n, wdata_n, wgate_n;
wire trk0_n, index_n, chg_n, rdata_n, wprot_n;

cpc_fdd #(.G_CLK_HZ(32000000)) fdd (
	.clk_i(clk), .rst_i(reset), .enable_i(1'b1), .cpc_motor_i(motor),
	.ph_req_i(ph_req), .ph_op_i(ph_op), .ph_c_i(ph_c), .ph_h_i(ph_h), .ph_r_i(ph_r), .ph_n_i(ph_n),
	.ph_side_i(ph_side), .ph_pcn_i(ph_pcn), .ph_done_o(ph_done), .ph_err_o(ph_err),
	.ph_deleted_o(ph_deleted), .ph_id_o(ph_id), .ph_addr_i(ph_addr), .ph_q_o(ph_q),
	.ph_del_i(ph_del), .ph_we_i(ph_we), .ph_wd_i(ph_wd),
	.ph_ffirst_i(ph_ffirst), .ph_flast_i(ph_flast), .ph_fgap_i(ph_fgap), .ph_ffill_i(ph_ffill),
	.ready_o(fdd_ready),
	.util_fmt_i(1'b0), .util_copy_i(1'b0), .util_active_o(), .util_done_o(), .util_refused_o(),
	.util_nodisk_o(), .util_bad_o(), .util_wrote_o(), .buf_addr_o(), .buf_q_i(8'd0),
	.wp_o(fdd_wp), .spin_o(), .busy_o(), .error_o(), .stat_o(),
	.f_density_o(), .f_motora_o(motor_n), .f_motorb_o(), .f_selecta_o(sel_n), .f_selectb_o(),
	.f_side1_o(side1_n), .f_stepdir_o(dir), .f_step_o(step_n), .f_wdata_o(wdata_n),
	.f_wgate_o(wgate_n), .f_index_i(index_n), .f_track0_i(trk0_n),
	.f_writeprotect_i(wprot_n), .f_diskchanged_i(chg_n), .f_rdata_i(rdata_n)
);

reg        disk_in = 1, wprot = 0, sim_done = 0;
wire [7:0] head;
wire [15:0] wr_ok, wr_bad, fmt_ok, fmt_bad;
wire [7:0] fmt_nsec, fmt_gap3, fmt_fill;
wire       wr_del;

drive_model_w drv (
	.sel_n(sel_n), .motor_n(motor_n), .step_n(step_n), .dir(dir), .side1_n(side1_n),
	.wdata_n(wdata_n), .wgate_n(wgate_n), .trk0_n(trk0_n), .index_n(index_n), .chg_n(chg_n),
	.rdata_n(rdata_n), .wprot_n(wprot_n),
	.disk_in_l(disk_in), .wprot_l(wprot), .done_l(sim_done),
	.head_o(head), .wr_ok_o(wr_ok), .wr_bad_o(wr_bad), .fmt_ok_o(fmt_ok), .fmt_bad_o(fmt_bad),
	.fmt_nsec_o(fmt_nsec), .fmt_gap3_o(fmt_gap3), .fmt_fill_o(fmt_fill), .wr_del_o(wr_del)
);

// los registros del u765 que su reset no pone a cero (en la FPGA arrancan a 0)
initial begin
	for (int i = 0; i < 2; i++) begin
		dut.fdc.image_ready[i] = 0;           dut.fdc.image_scan_state[i] = 0;
		dut.fdc.image_trackinfo_dirty[i] = 0; dut.fdc.seek_state[i] = 0;
		dut.fdc.i_seek_start[i] = 0;          dut.fdc.int_state[i] = 0;
		dut.fdc.disk_changed[i] = 0;          dut.fdc.image_sides[i] = 0;
		dut.fdc.image_tracks[i] = 0;          dut.fdc.ncn[i] = 0;
		dut.fdc.pcn[i] = 0;                   dut.fdc.i_step_state[i] = 0;
		dut.fdc.i_steptimer[i] = 0;           dut.fdc.next_weak_sector[i] = 0;
		dut.fdc.image_edsk[i] = 0;            dut.fdc.image_size[i] = 0;
		for (int j = 0; j < 2; j++) begin
			dut.fdc.i_secinfo_valid[i][j] = 0;  dut.fdc.i_current_track_sectors[i][j] = 0;
			dut.fdc.i_rpm_timer[i][j] = 0;      dut.fdc.sector_byte_pos[i][j] = 0;
			dut.fdc.i_current_sector_pos[i][j] = 0; dut.fdc.i_next_sector_pos[i][j] = 0;
			dut.fdc.sector_end_pos[i][j] = 0;   dut.fdc.gap3[i][j] = 0;
		end
	end
	dut.fdc.image_wp = 0;           dut.fdc.old_mounted = 0;
	dut.fdc.sector_search_state = 0; dut.fdc.i_current_drive = 0;
	dut.fdc.i_byte_clk_cnt = 0;     dut.fdc.i_byte_clk_en = 0;
	dut.fdc.old_wr = 0;             dut.fdc.old_rd = 0;
	dut.fdc.i_scan_lock = 0;        dut.fdc.tinfo_flush_pend = 0;
	dut.sd_busy_mount = 0;          dut.sd_busy_tinfo = 0;
	dut.sd_busy_sector = 0;         dut.ack = 0;
	dut.sd_rd_tinfo = 0;            dut.sd_rd_sector = 0;
	dut.sd_wr_sector = 0;           dut.sd_rd_mount = 0;
	dut.buff_wr = 0;
end

integer errors = 0;
task check(input bit ok, input string what);
	if (ok) $display("ok   %s", what);
	else begin $display("FAIL %s", what); errors = errors + 1; end
endtask

// el contenido del disquete del modelo (variante 0)
function automatic [7:0] pat(input int c, h, r, i);
	pat = (7 * c + 13 * h + 17 * r + i) % 256;
endfunction

//------------------------------------------------------------------------------------------
// el Z80 (accesos de E/S de ~0,75 us, como en el CPC)
//------------------------------------------------------------------------------------------
task automatic io_rd(input bit addr, output [7:0] d);
	@(posedge clk); a0 = addr; nRD = 0;
	repeat (12) @(posedge clk);
	d = dout;
	nRD = 1;
	repeat (12) @(posedge clk);
endtask

task automatic io_wr(input bit addr, input [7:0] d);
	@(posedge clk); a0 = addr; din = d; nWR = 0;
	repeat (12) @(posedge clk);
	nWR = 1;
	repeat (12) @(posedge clk);
endtask

task automatic wait_rqm(input bit dio, output [7:0] st);
	int t;
	t = 0;
	forever begin
		io_rd(0, st);
		if (st[7] && st[6] == dio) break;
		t = t + 1;
		if (t > 8000000) begin $display("FAIL tiempo agotado esperando RQM"); errors++; break; end
	end
endtask

task automatic cmd(input [7:0] b[]);
	reg [7:0] st;
	foreach (b[k]) begin
		wait_rqm(0, st);
		io_wr(1, b[k]);
	end
endtask

reg [7:0] res [0:6];
task automatic results(input int n = 7);
	reg [7:0] st;
	for (int k = 0; k < n; k++) begin
		wait_rqm(1, st);
		io_rd(1, res[k]);
	end
endtask

reg [7:0] got [0:8191];
integer   ngot;
task automatic exec_read();
	reg [7:0] st;
	ngot = 0;
	forever begin
		wait_rqm(1, st);
		if (!st[5]) break;
		io_rd(1, got[ngot]);
		ngot = ngot + 1;
	end
endtask

task automatic exec_write(input int n, input int seed);
	reg [7:0] st;
	for (int k = 0; k < n; k++) begin
		wait_rqm(0, st);
		if (!st[5]) begin $display("FAIL EXM bajo a mitad de escritura (%0d)", k); errors++; break; end
		io_wr(1, (k + seed) ^ 8'hA5);
	end
endtask

task automatic sense_int(output [7:0] st0, output [7:0] pcn);
	reg [7:0] st;
	cmd('{8'h08});
	wait_rqm(1, st);
	io_rd(1, st0);
	if (st0 != 8'h80) begin
		wait_rqm(1, st);
		io_rd(1, pcn);
	end
endtask

task automatic seek_wait(input [7:0] c, output [7:0] st0, output [7:0] pcn);
	if (c == 0) cmd('{8'h07, 8'h00}); else cmd('{8'h0F, 8'h00, c});
	forever begin
		sense_int(st0, pcn);
		if (st0 != 8'h80) break;
	end
endtask

initial begin : z80
	reg [7:0] st0, pcn, st;
	integer bad, i;
	repeat (100) @(posedge clk);
	reset = 0;
	repeat (100) @(posedge clk);

	// AMSDOS: motor, 1 s de espera, SPECIFY, RECALIBRATE
	motor = 1;
	#1000ms;
	cmd('{8'h03, 8'hA1, 8'h03});
	seek_wait(0, st0, pcn);
	check(st0 == 8'h20 && pcn == 0, $sformatf("RECALIBRATE: ST0 %02h PCN %0d", st0, pcn));
	seek_wait(2, st0, pcn);
	check(st0 == 8'h20 && pcn == 2, $sformatf("SEEK 2: ST0 %02h PCN %0d", st0, pcn));

	// lectura de dos sectores hasta EOT: los datos que hay en la superficie
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'hC1, 8'h02, 8'hC2, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 1024; i++) if (got[i] != pat(2, 0, i < 512 ? 8'hC1 : 8'hC2, i % 512)) bad++;
	check(ngot == 1024 && bad == 0 && res[0] == 8'h40 && res[1] == 8'h80 && res[5] == 8'hC2,
	      $sformatf("READ 2/0/C1-C2: %0d bytes, %0d mal, %02h %02h %02h R%02h", ngot, bad, res[0], res[1], res[2], res[5]));
	check(head == 2, $sformatf("la cabeza en el cilindro 2 (%0d)", head));

	// los nueve de la pista, como un CAT (C1..C9), salen en poco mas de una vuelta
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'hC1, 8'h02, 8'hC9, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 9 * 512; i++) if (got[i] != pat(2, 0, 8'hC1 + i / 512, i % 512)) bad++;
	check(ngot == 9 * 512 && res[1] == 8'h80, $sformatf("READ 2/0/C1-C9: %0d bytes, %02h %02h", ngot, res[0], res[1]));

	// escritura de un sector: llega a la superficie y se relee
	cmd('{8'h45, 8'h00, 8'h02, 8'h00, 8'hC4, 8'h02, 8'hC4, 8'h2A, 8'hFF});
	exec_write(512, 7);
	results();
	check(res[0] == 8'h40 && res[1] == 8'h80 && wr_ok == 1 && wr_bad == 0,
	      $sformatf("WRITE 2/0/C4: %02h %02h, grabados en el disco %0d bien %0d mal", res[0], res[1], wr_ok, wr_bad));
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'hC4, 8'h02, 8'hC4, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 512; i++) if (got[i] != 8'((i + 7) ^ 8'hA5)) bad++;
	check(ngot == 512 && bad == 0 && res[1] == 8'h80, $sformatf("relectura 2/0/C4: %0d mal", bad));

	// dos sectores seguidos (C6, C7: en el orden fisico C6 va antes que C2..)
	cmd('{8'h45, 8'h00, 8'h02, 8'h00, 8'hC6, 8'h02, 8'hC7, 8'h2A, 8'hFF});
	exec_write(1024, 3);
	results();
	check(res[0] == 8'h40 && res[1] == 8'h80 && wr_ok == 3 && wr_bad == 0,
	      $sformatf("WRITE 2/0/C6-C7: %02h %02h, %0d grabados", res[0], res[1], wr_ok));

	// WRITE DELETED
	cmd('{8'h49, 8'h00, 8'h02, 8'h00, 8'hC8, 8'h02, 8'hC8, 8'h2A, 8'hFF});
	exec_write(512, 1);
	results();
	check(res[0] == 8'h40 && res[1] == 8'h80 && wr_ok == 4 && wr_del,
	      $sformatf("WRITE DELETED 2/0/C8: %02h %02h, marca F8 %0d", res[0], res[1], wr_del));

	// READ ID
	cmd('{8'h4A, 8'h00});
	results();
	check(res[0] == 8'h00 && res[3] == 2 && res[6] == 2,
	      $sformatf("READ ID: %02h C%0d H%0d R%02h N%0d", res[0], res[3], res[4], res[5], res[6]));

	// errores de la superficie: CRC (5/0/C3), borrado (6/0/C4), no esta
	seek_wait(5, st0, pcn);
	cmd('{8'h46, 8'h00, 8'h05, 8'h00, 8'hC3, 8'h02, 8'hC3, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 512 && res[0] == 8'h40 && res[1] == 8'h20 && res[2] == 8'h20,
	      $sformatf("READ 5/0/C3 con CRC mal: %0d bytes, %02h %02h %02h", ngot, res[0], res[1], res[2]));
	seek_wait(6, st0, pcn);
	cmd('{8'h46, 8'h00, 8'h06, 8'h00, 8'hC4, 8'h02, 8'hC4, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 512 && res[2] == 8'h40, $sformatf("READ 6/0/C4 borrado: %0d bytes, %02h %02h %02h", ngot, res[0], res[1], res[2]));
	cmd('{8'h46, 8'h00, 8'h06, 8'h00, 8'h55, 8'h02, 8'h55, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 0 && res[0] == 8'h40 && res[1] == 8'h04, $sformatf("READ R=55: ND (%02h %02h)", res[0], res[1]));

	// FORMAT de la pista 10 desde el CPC: 9 x 512, C1..C9, GPL 52, E5
	seek_wait(10, st0, pcn);
	cmd('{8'h4D, 8'h00, 8'h02, 8'h09, 8'h52, 8'hE5});
	for (i = 0; i < 9; i++) begin
		wait_rqm(0, st); io_wr(1, 8'd10);
		wait_rqm(0, st); io_wr(1, 8'h00);
		wait_rqm(0, st); io_wr(1, 8'hC1 + i);
		wait_rqm(0, st); io_wr(1, 8'h02);
	end
	results();
	check(res[0] == 8'h00 && fmt_ok == 1 && fmt_bad == 0 && fmt_nsec == 9 && fmt_gap3 == 8'h52 && fmt_fill == 8'hE5,
	      $sformatf("FORMAT 10/0: ST0 %02h, pista grabada %0d (%0d sectores, gap %02h, relleno %02h)",
	                res[0], fmt_ok, fmt_nsec, fmt_gap3, fmt_fill));
	cmd('{8'h46, 8'h00, 8'h0A, 8'h00, 8'hC5, 8'h02, 8'hC5, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 512; i++) if (got[i] != 8'hE5) bad++;
	check(ngot == 512 && bad == 0 && res[1] == 8'h80, $sformatf("READ 10/0/C5 formateado: %0d mal", bad));

	// protegido
	wprot = 1;
	#2ms;
	cmd('{8'h45, 8'h00, 8'h0A, 8'h00, 8'hC1, 8'h02, 8'hC1, 8'h2A, 8'hFF});
	results();
	check(res[0] == 8'h40 && res[1] == 8'h02, $sformatf("WRITE protegido: NW (%02h %02h)", res[0], res[1]));
	cmd('{8'h04, 8'h00});
	wait_rqm(1, st); io_rd(1, st0);
	check(st0[6] == 1 && st0[5] == 1, $sformatf("SENSE DRIVE STATUS: WP y READY (%02h)", st0));
	wprot = 0;

	// motor parado: la unidad no esta lista
	motor = 0;
	#10ms;
	cmd('{8'h46, 8'h00, 8'h0A, 8'h00, 8'hC1, 8'h02, 8'hC1, 8'h2A, 8'hFF});
	results();
	check(res[0] == 8'h48, $sformatf("READ con el motor parado: NR (%02h)", res[0]));

	if (errors == 0) $display("PASS"); else $display("FAILED: %0d", errors);
	sim_done = 1;
	$finish;
end

initial begin
	#30s;
	$display("FAIL tiempo total agotado");
	$display("FAILED");
	$finish;
end

endmodule
