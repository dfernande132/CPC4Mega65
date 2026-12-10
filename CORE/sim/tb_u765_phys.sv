// CPC4MEGA65 M5100: banco de pruebas del u765 con la UNIDAD FISICA (paso 2 del Milestone 5).
//
// El u765.sv real (con el parche M5100) contra:
//   - un Z80 que manda ordenes al FDC como AMSDOS: espera RQM/DIO en el registro de estado,
//     escribe la orden, transfiere los datos en la fase de ejecucion y lee los 7 resultados;
//   - un modelo de fdc_phys que responde por sector: un disco de 42 cilindros x 2 caras con 9
//     sectores C1..C9 de 512 bytes, dato = (7c + 13h + 17r + i) mod 256. El sector 2/0/C3 tiene
//     un error de CRC de datos (DE, DD) y el 3/0/C5 lleva marca de borrado (F8).
// Comprueba lectura multisector, errores, escritura (los bytes llegan al modelo), READ ID,
// FORMAT (los ID llegan uno a uno), WP, NR, y que la unidad de IMAGEN sigue como antes.
//
// Se ejecuta con xsim (Vivado): ver sim/run_xsim.ps1.
`timescale 1ns/1ps

module tb_u765_phys;

reg clk = 0;
always #7.8125 clk = ~clk;            // 64 MHz
reg [2:0] cediv = 0;
reg ce = 0;
always @(posedge clk) begin cediv <= cediv + 1; ce <= (cediv == 0); end

reg        reset = 1;
reg  [1:0] ready = 2'b11;
reg  [1:0] motor = 2'b11;
reg        a0 = 0, nRD = 1, nWR = 1;
reg  [7:0] din = 0;
wire [7:0] dout;

reg        ph_en = 1, ph_drv = 0, ph_wp = 0;
wire       ph_req;
wire [1:0] ph_op;
wire [7:0] ph_c, ph_h, ph_r, ph_n, ph_fgap, ph_ffill, ph_pcn;
wire       ph_side, ph_del, ph_ffirst, ph_flast;
reg        ph_done = 0;
reg [15:0] ph_err = 0;
reg        ph_deleted = 0;
reg [31:0] ph_id = 0;
wire [8:0] ph_addr;
reg  [7:0] ph_q = 0;
wire       ph_we;
wire [7:0] ph_wd;

u765 #(.CYCLES(4000)) dut (
	.clk_sys(clk), .ce(ce), .clk_sd(clk), .sd_sel_o(), .sd_sel_sd_i(3'b000),
	.reset(reset), .ready(ready), .motor(motor), .available(2'b11), .fast(1'b0),
	.a0(a0), .nRD(nRD), .nWR(nWR), .din(din), .dout(dout),
	.img_mounted(2'b00), .img_wp(1'b0), .img_size(32'd0),
	.tinfo_flush(1'b0), .dbg_state(), .dbg_state2(),
	.sd_lba(), .sd_rd(), .sd_wr(), .sd_ack(1'b0), .sd_ack_sys(1'b0),
	.sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(), .sd_buff_wr(1'b0),
	.ph_en(ph_en), .ph_drv(ph_drv), .ph_wp(ph_wp),
	.ph_req(ph_req), .ph_op(ph_op), .ph_c(ph_c), .ph_h(ph_h), .ph_r(ph_r), .ph_n(ph_n),
	.ph_side(ph_side), .ph_del(ph_del), .ph_ffirst(ph_ffirst), .ph_flast(ph_flast),
	.ph_fgap(ph_fgap), .ph_ffill(ph_ffill), .ph_pcn(ph_pcn),
	.ph_done(ph_done), .ph_err(ph_err), .ph_deleted(ph_deleted), .ph_id(ph_id),
	.ph_addr(ph_addr), .ph_q(ph_q), .ph_we(ph_we), .ph_wd(ph_wd)
);

// En la FPGA todos los registros arrancan a 0; en simulacion a X, y el u765 no pone a cero en
// su reset varios que necesita (image_scan_state, seek_state, sector_search_state...). Se
// inicializan aqui como lo hace el bitstream.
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

//------------------------------------------------------------------------------------------
// el modelo de la unidad fisica
//------------------------------------------------------------------------------------------
function automatic [7:0] pat(input int c, h, r, i);
	pat = (7 * c + 13 * h + 17 * r + i) % 256;
endfunction

// escrituras y formateos que ha recibido el modelo
reg  [7:0] wsec [0:511];              // el ultimo sector escrito
reg  [7:0] w_c, w_h, w_r, w_n;
reg        w_del, w_side;
integer    n_writes = 0;
reg  [7:0] rbuf [0:511];              // el sector que se entrega
reg  [7:0] wbuf [0:511];              // lo que el u765 va dejando
// la pista formateada (una sola, en el modelo)
reg        fmt_valid = 0;
reg  [7:0] fmt_c, fmt_fill, fmt_gap;
reg        fmt_side;
reg  [7:0] fmt_r [0:31];
integer    fmt_n = 0, fmt_ids = 0, fmt_firsts = 0;
// un sector escrito se recuerda (uno), para releerlo
reg        ovr_valid = 0;
reg  [7:0] ovr_c, ovr_h, ovr_r;
reg  [7:0] ovr_d [0:511];
integer    n_req = 0;

always @(posedge clk) begin
	ph_q <= rbuf[ph_addr];
	if (ph_we) wbuf[ph_addr] <= ph_wd;
end

initial begin : model
	reg prev;
	integer i, k;
	bit found;
	prev = 0;
	forever begin
		@(posedge clk);
		if (ph_req != prev) begin
			prev = ph_req;
			n_req = n_req + 1;
			repeat (2000) @(posedge clk);           // la "vuelta de disco", abreviada
			ph_err     = 0;
			ph_deleted = 0;
			case (ph_op)
			0: begin // leer
				found = 0;
				if (fmt_valid && ph_c == fmt_c && ph_side == fmt_side) begin
					for (k = 0; k < fmt_n; k++) if (fmt_r[k] == ph_r && ph_n == 2) found = 1;
					for (i = 0; i < 512; i++) rbuf[i] = fmt_fill;
				end else if (ph_r >= 8'hC1 && ph_r <= 8'hC9 && ph_n == 2 && ph_c == ph_pcn &&
				             ph_h == {7'd0, ph_side}) begin
					found = 1;
					for (i = 0; i < 512; i++) rbuf[i] = pat(ph_c, ph_side, ph_r, i);
				end
				if (found && ovr_valid && ovr_c == ph_c && ovr_h == ph_side && ovr_r == ph_r)
					for (i = 0; i < 512; i++) rbuf[i] = ovr_d[i];
				if (!found)                                       ph_err = 16'h0004;   // ND
				else if (ph_c == 2 && !ph_side && ph_r == 8'hC3) ph_err = 16'h2020;   // DE DD
				if (found && ph_c == 3 && !ph_side && ph_r == 8'hC5) ph_deleted = 1;
			end
			1: begin // escribir
				w_c = ph_c; w_h = ph_h; w_r = ph_r; w_n = ph_n; w_del = ph_del; w_side = ph_side;
				for (i = 0; i < 512; i++) wsec[i] = wbuf[i];
				n_writes = n_writes + 1;
				if (ph_r >= 8'hC1 && ph_r <= 8'hC9) begin
					ovr_valid = 1; ovr_c = ph_c; ovr_h = ph_side; ovr_r = ph_r;
					for (i = 0; i < 512; i++) ovr_d[i] = wbuf[i];
				end else
					ph_err = 16'h0004;
			end
			2: begin // READ ID
				ph_id = { ph_pcn, 7'd0, ph_side, 8'hC1, 8'h02 };
			end
			3: begin // un ID de FORMAT
				if (ph_ffirst) begin fmt_ids = 0; fmt_firsts = fmt_firsts + 1; end
				fmt_r[fmt_ids % 32] = ph_r;
				fmt_ids = fmt_ids + 1;
				if (ph_flast) begin
					fmt_valid = 1; fmt_c = ph_c; fmt_side = ph_side; fmt_fill = ph_ffill;
					fmt_gap = ph_fgap; fmt_n = fmt_ids;
				end
			end
			endcase
			ph_done = ph_req;
		end
	end
end

//------------------------------------------------------------------------------------------
// el Z80
//------------------------------------------------------------------------------------------
task automatic io_rd(input bit addr, output [7:0] d);
	@(posedge clk); a0 = addr; nRD = 0;
	repeat (24) @(posedge clk);
	d = dout;
	nRD = 1;
	repeat (24) @(posedge clk);
endtask

task automatic io_wr(input bit addr, input [7:0] d);
	@(posedge clk); a0 = addr; din = d; nWR = 0;
	repeat (24) @(posedge clk);
	nWR = 1;
	repeat (24) @(posedge clk);
endtask

// espera RQM con el sentido pedido; devuelve el registro de estado
task automatic wait_rqm(input bit dio, output [7:0] st, input int tmo_us = 200000);
	int t;
	t = 0;
	forever begin
		io_rd(0, st);
		if (st[7] && st[6] == dio) break;
		t = t + 1;
		if (t > tmo_us) begin $display("FAIL tiempo agotado esperando RQM"); errors++; break; end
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

// fase de ejecucion de una lectura: los bytes mientras EXM este alto
reg [7:0] got [0:2047];
integer   ngot;
task automatic exec_read();
	reg [7:0] st;
	ngot = 0;
	forever begin
		wait_rqm(1, st);
		if (!st[5]) break;                    // EXM bajo: ya son los resultados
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

	cmd('{8'h03, 8'hA1, 8'h03});                                   // SPECIFY
	seek_wait(0, st0, pcn);
	check(st0 == 8'h20 && pcn == 0, $sformatf("RECALIBRATE: ST0 %02h PCN %0d", st0, pcn));
	seek_wait(2, st0, pcn);
	check(st0 == 8'h20 && pcn == 2, $sformatf("SEEK 2: ST0 %02h PCN %0d", st0, pcn));
	check(ph_pcn == 2, $sformatf("la unidad fisica ve el cilindro 2 (%0d)", ph_pcn));

	// lectura de dos sectores (C1, C2) hasta EOT
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'hC1, 8'h02, 8'hC2, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 1024; i++) if (got[i] != pat(2, 0, i < 512 ? 8'hC1 : 8'hC2, i % 512)) bad++;
	check(ngot == 1024 && bad == 0, $sformatf("READ 2/0/C1-C2: %0d bytes, %0d mal", ngot, bad));
	check(res[0] == 8'h40 && res[1] == 8'h80 && res[2] == 0 && res[3] == 2 && res[5] == 8'hC2,
	      $sformatf("READ hasta EOT: %02h %02h %02h C%0d H%0d R%02h N%0d", res[0], res[1], res[2], res[3], res[4], res[5], res[6]));

	// error de CRC de datos: los datos llegan y el error sale al final
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'hC3, 8'h02, 8'hC9, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 512 && res[0] == 8'h40 && res[1] == 8'h20 && res[2] == 8'h20,
	      $sformatf("READ 2/0/C3 CRC: %0d bytes, %02h %02h %02h", ngot, res[0], res[1], res[2]));

	// sector que no esta
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'h55, 8'h02, 8'h55, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 0 && res[0] == 8'h40 && res[1] == 8'h04,
	      $sformatf("READ R=55: ND (%0d bytes, %02h %02h %02h)", ngot, res[0], res[1], res[2]));

	// escritura de un sector
	cmd('{8'h45, 8'h00, 8'h02, 8'h00, 8'hC4, 8'h02, 8'hC4, 8'h2A, 8'hFF});
	exec_write(512, 7);
	results();
	bad = 0;
	for (i = 0; i < 512; i++) if (wsec[i] != 8'((i + 7) ^ 8'hA5)) bad++;
	check(res[0] == 8'h40 && res[1] == 8'h80 && n_writes == 1 && bad == 0 && w_r == 8'hC4 && !w_del,
	      $sformatf("WRITE 2/0/C4: %02h %02h, %0d grabaciones, %0d bytes mal", res[0], res[1], n_writes, bad));
	cmd('{8'h46, 8'h00, 8'h02, 8'h00, 8'hC4, 8'h02, 8'hC4, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 512; i++) if (got[i] != 8'((i + 7) ^ 8'hA5)) bad++;
	check(ngot == 512 && bad == 0, $sformatf("relectura 2/0/C4: %0d mal", bad));

	// dos sectores seguidos escritos: dos grabaciones
	cmd('{8'h45, 8'h00, 8'h02, 8'h00, 8'hC6, 8'h02, 8'hC7, 8'h2A, 8'hFF});
	exec_write(1024, 3);
	results();
	check(res[0] == 8'h40 && res[1] == 8'h80 && n_writes == 3 && w_r == 8'hC7,
	      $sformatf("WRITE C6-C7: %02h %02h, %0d grabaciones, ultima R=%02h", res[0], res[1], n_writes, w_r));

	// WRITE DELETED: la marca llega al modelo
	cmd('{8'h49, 8'h00, 8'h02, 8'h00, 8'hC8, 8'h02, 8'hC8, 8'h2A, 8'hFF});
	exec_write(512, 1);
	results();
	check(res[0] == 8'h40 && res[1] == 8'h80 && res[2] == 0 && w_del,
	      $sformatf("WRITE DELETED: %02h %02h %02h, marca %0d", res[0], res[1], res[2], w_del));

	// READ ID
	cmd('{8'h4A, 8'h00});
	results();
	check(res[0] == 8'h00 && res[3] == 2 && res[5] == 8'hC1 && res[6] == 2,
	      $sformatf("READ ID: %02h C%0d H%0d R%02h N%0d", res[0], res[3], res[4], res[5], res[6]));

	// datos borrados: READ DATA lo entrega con CM; READ DELETED DATA normal
	seek_wait(3, st0, pcn);
	cmd('{8'h46, 8'h00, 8'h03, 8'h00, 8'hC5, 8'h02, 8'hC9, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 512 && res[0] == 8'h40 && res[2] == 8'h40,
	      $sformatf("READ de un sector borrado: %0d bytes, %02h %02h %02h", ngot, res[0], res[1], res[2]));
	cmd('{8'h4C, 8'h00, 8'h03, 8'h00, 8'hC5, 8'h02, 8'hC5, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 512 && res[0] == 8'h40 && res[1] == 8'h80 && res[2] == 8'h00,
	      $sformatf("READ DELETED de un sector borrado: %0d bytes, %02h %02h %02h", ngot, res[0], res[1], res[2]));

	// multipista tal como lo hace el u765: C9 de la cara 0, C9 de la cara 1, y CA no existe
	cmd('{8'hC6, 8'h00, 8'h03, 8'h00, 8'hC9, 8'h02, 8'hCA, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 512; i++) if (got[i] != pat(3, 0, 8'hC9, i)) bad++;
	for (i = 0; i < 512; i++) if (got[512 + i] != pat(3, 1, 8'hC9, i)) bad++;
	check(ngot == 1024 && bad == 0 && res[1] == 8'h04,
	      $sformatf("READ MT 3/0/C9 + 3/1/C9: %0d bytes, %0d mal, %02h %02h", ngot, bad, res[0], res[1]));

	// FORMAT de la pista 3, cara 0: 9 sectores C1..C9, GPL 52, relleno E5
	cmd('{8'h4D, 8'h00, 8'h02, 8'h09, 8'h52, 8'hE5});
	for (i = 0; i < 9; i++) begin
		wait_rqm(0, st); io_wr(1, 8'h03);
		wait_rqm(0, st); io_wr(1, 8'h00);
		wait_rqm(0, st); io_wr(1, 8'hC1 + i);
		wait_rqm(0, st); io_wr(1, 8'h02);
	end
	results();
	check(res[0] == 8'h00 && fmt_valid && fmt_n == 9 && fmt_firsts == 1 && fmt_r[0] == 8'hC1 &&
	      fmt_r[8] == 8'hC9 && fmt_gap == 8'h52 && fmt_fill == 8'hE5 && fmt_c == 3,
	      $sformatf("FORMAT 3/0: ST0 %02h, %0d ID, R %02h..%02h, GPL %02h, D %02h", res[0], fmt_n,
	                fmt_r[0], fmt_r[8], fmt_gap, fmt_fill));
	cmd('{8'h46, 8'h00, 8'h03, 8'h00, 8'hC7, 8'h02, 8'hC7, 8'h2A, 8'hFF});
	exec_read();
	results();
	bad = 0;
	for (i = 0; i < 512; i++) if (got[i] != 8'hE5) bad++;
	check(ngot == 512 && bad == 0 && res[1] == 8'h80, $sformatf("READ del sector formateado: %0d mal", bad));

	// la pestana de proteccion
	ph_wp = 1;
	cmd('{8'h45, 8'h00, 8'h03, 8'h00, 8'hC1, 8'h02, 8'hC1, 8'h2A, 8'hFF});
	results();
	check(res[0] == 8'h40 && res[1] == 8'h02, $sformatf("WRITE protegido: NW (%02h %02h)", res[0], res[1]));
	cmd('{8'h04, 8'h00});
	wait_rqm(1, st); io_rd(1, st0);
	check(st0[6] == 1, $sformatf("SENSE DRIVE STATUS: WP (%02h)", st0));
	cmd('{8'h4D, 8'h00, 8'h02, 8'h09, 8'h52, 8'hE5});
	results();
	check(res[0] == 8'h40 && res[1] == 8'h02, $sformatf("FORMAT protegido: NW (%02h %02h)", res[0], res[1]));
	ph_wp = 0;

	// sin disquete
	ready[0] = 0;
	cmd('{8'h46, 8'h00, 8'h03, 8'h00, 8'hC1, 8'h02, 8'hC1, 8'h2A, 8'hFF});
	results();
	check(res[0] == 8'h48, $sformatf("READ sin disquete: NR (%02h)", res[0]));
	ready[0] = 1;

	// la unidad de IMAGEN (B:, nada montado) sigue como antes: no hay imagen
	cmd('{8'h46, 8'h01, 8'h00, 8'h00, 8'hC1, 8'h02, 8'hC1, 8'h2A, 8'hFF});
	results();
	check(res[0] == 8'h41 && res[1] == 8'h05, $sformatf("B: sin imagen como siempre (%02h %02h)", res[0], res[1]));

	// la fisica en B: ahora; A: es la de imagen
	ph_drv = 1;
	cmd('{8'h46, 8'h01, 8'h00, 8'h00, 8'hC1, 8'h02, 8'hC1, 8'h2A, 8'hFF});
	exec_read();
	results();
	check(ngot == 512 && res[0] == 8'h41 && res[1] == 8'h80, $sformatf("la fisica como B: %0d bytes, %02h %02h", ngot, res[0], res[1]));

	check(n_req > 0, $sformatf("%0d peticiones a la unidad fisica", n_req));
	if (errors == 0) $display("PASS"); else $display("FAILED: %0d", errors);
	$finish;
end

initial begin
	#2s;
	$display("FAIL tiempo total agotado");
	$display("FAILED");
	$finish;
end

endmodule
