`timescale 1ns/1ps

module tb_paint;

  localparam logic [31:0] TOHOST_ADDR = 32'h8000_8000;
  localparam int DEB = 20;
  localparam int CANVAS_TOP = 2;
  localparam logic [7:0] BLOCK = 8'd127;

  logic clk = 0, rst_n = 0, halted;
  logic [3:0] btn = 4'b0;
  logic [1:0] sw  = 2'b0;
  logic        char_we;
  logic [11:0] char_waddr;
  logic [7:0]  char_wdata;

  soc_top #(.PROGRAM_HEX(""), .IRQ_DEBOUNCE(DEB)) u_soc (
    .clk(clk), .rst_n(rst_n),
    .irq_ext(1'b0), .btn(btn), .sw(sw),
    .uart_txd(), .led(),
    .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata),
    .fg_rgb(), .bg_rgb(),
    .halted(halted)
  );

  always #5 clk = ~clk;

  logic [7:0] shadow [0:2399];
  initial for (integer i = 0; i < 2400; i = i + 1) shadow[i] = 8'h00;
  always @(posedge clk) if (char_we) shadow[char_waddr] <= char_wdata;

  task automatic press(input integer b);
    begin
      btn[b] = 1'b1;
      repeat (DEB * 3) @(posedge clk);
      btn[b] = 1'b0;
      repeat (DEB * 3) @(posedge clk);
      repeat (30_000) @(posedge clk);
    end
  endtask

  integer c_a, i_a, c_b, i_b, cpi_true, cpi_sw, cpi_errors = 0;

  initial begin
    #1;
    $readmemh("../sw/demo/paint_sim.hex", u_soc.u_mem.mem);
    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    repeat (170_000) @(posedge clk);
    c_a = u_soc.u_core.dbg_cycles;  i_a = u_soc.u_core.dbg_instret;
    repeat (75_000) @(posedge clk); 
    c_b = u_soc.u_core.dbg_cycles;  i_b = u_soc.u_core.dbg_instret;
    cpi_true = ((c_b - c_a) * 100) / (i_b - i_a);
    begin : wait_complete
      integer w;
      for (w = 0; w < 20_000 && !(
             (shadow[3*80+11] == "." && shadow[3*80+10] >= "0" && shadow[3*80+10] <= "9"
              && shadow[3*80+12] >= "0" && shadow[3*80+12] <= "9"
              && shadow[3*80+13] >= "0" && shadow[3*80+13] <= "9") ||
             (shadow[3*80+12] == "." && shadow[3*80+10] >= "0" && shadow[3*80+10] <= "9"
              && shadow[3*80+11] >= "0" && shadow[3*80+11] <= "9"
              && shadow[3*80+13] >= "0" && shadow[3*80+13] <= "9"
              && shadow[3*80+14] >= "0" && shadow[3*80+14] <= "9")); w = w + 1)
        @(posedge clk);
    end
    begin : parse_cpi                  // row 3, col 10: "D.DD" / "DD.DD"
      integer k;
      cpi_sw = 0;
      for (k = 10; k < 16; k = k + 1)
        if (shadow[3*80 + k] >= "0" && shadow[3*80 + k] <= "9")
          cpi_sw = cpi_sw * 10 + (shadow[3*80 + k] - "0");
        else if (shadow[3*80 + k] != ".")
          k = 16;                      // end of the number (no break in iverilog)
    end
    $display("live CPI: screen %0d.%02d, bench-measured %0d.%02d",
             cpi_sw / 100, cpi_sw % 100, cpi_true / 100, cpi_true % 100);
    if (cpi_sw * 100 < cpi_true * 90 || cpi_sw * 100 > cpi_true * 110) begin
      $display("LIVE CPI WRONG: screen differs from truth by more than 10%%");
      cpi_errors = 1;
    end
    repeat (5_000) @(posedge clk);

    sw[1] = 1'b1;                      // -> paint app (trap #1)
    repeat (150_000) @(posedge clk);   // debounce + full canvas repaint

    press(2);                          // brush PAINT, start cell painted
    press(0);                          // right
    press(0);                          // right
    sw[0] = 1'b1;                      // axis vertical (trap #5)
    repeat (60_000) @(posedge clk);
    press(0);                          // down (trap #6 -> program exits)
  end

  // cursor start: cx = 40, cy = 14 (paint.c: COLS/2, CANVAS_ROWS/2)
  function automatic integer cellidx(input integer y, input integer x);
    cellidx = (CANVAS_TOP + y) * 80 + x;
  endfunction

  always @(posedge clk) begin
    if (rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready
              && u_soc.mem_req_we && (u_soc.mem_req_addr == TOHOST_ADDR)) begin : done
      integer errors;
      errors = 0;

      if (u_soc.mem_req_wdata != 32'd1) begin
        $display("RESULT: FAIL (exit code %0d)", u_soc.mem_req_wdata >> 1);
        $finish;
      end

      // painted trail: (40,14) (41,14) (42,14) blocks; cursor at (42,15)
      if (shadow[cellidx(14,40)] !== BLOCK) begin errors=errors+1; $display("cell(14,40)=%02h not BLOCK", shadow[cellidx(14,40)]); end
      if (shadow[cellidx(14,41)] !== BLOCK) begin errors=errors+1; $display("cell(14,41)=%02h not BLOCK", shadow[cellidx(14,41)]); end
      if (shadow[cellidx(14,42)] !== BLOCK) begin errors=errors+1; $display("cell(14,42)=%02h not BLOCK", shadow[cellidx(14,42)]); end
      if (shadow[cellidx(15,42)] !== "+")   begin errors=errors+1; $display("cursor cell(15,42)=%02h not '+'", shadow[cellidx(15,42)]); end
      
      begin : status_check
        reg [8*5-1:0] es;
        integer i;
        es = "PAINT";
        for (i = 0; i < 5; i = i + 1)
          if (shadow[1*80 + 6 + i] !== es[8*(4-i) +: 8]) begin
            errors = errors + 1;
            $display("status[%0d]=%02h", i, shadow[1*80+6+i]);
          end
      end

      errors = errors + cpi_errors;
      if (u_soc.u_core.dbg_traps !== 32'd6) begin
        $display("dbg_traps=%0d, expected 6", u_soc.u_core.dbg_traps);
        errors = errors + 1;
      end
      if (u_soc.u_core.dbg_flushes !==
          (2*u_soc.u_core.dbg_br_mispredicts + u_soc.u_core.dbg_late_mp + 4*u_soc.u_core.dbg_traps)) begin
        $display("BOOKS BROKEN");
        errors = errors + 1;
      end

      if (errors == 0) $display("RESULT: PASS");
      else             $display("RESULT: FAIL (%0d errors)", errors);
      $finish;
    end
  end

  initial begin
    repeat (6_000_000) @(posedge clk);
    $display("RESULT: FAIL (timeout, pc=%08h hw_traps=%0d sw_traps=%0d halted=%b)",
             u_soc.u_core.pc, u_soc.u_core.dbg_traps,
             u_soc.u_mem.mem[14'h2084], halted);
    $display("  cx=%0d cy=%0d brush=%0d app_cur=%0d",
             u_soc.u_mem.mem[14'h2080], u_soc.u_mem.mem[14'h207f],
             u_soc.u_mem.mem[14'h2083], u_soc.u_mem.mem[14'h2081]);
    $finish;
  end
endmodule
