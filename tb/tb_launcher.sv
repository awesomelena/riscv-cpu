`timescale 1ns/1ps

module tb_launcher;

  localparam logic [31:0] TOHOST_ADDR = 32'h8000_8000;
  localparam int DEB = 20;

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

  // screen shadow: like the board's char RAM, it survives the reset
  logic [7:0] shadow [0:2399];
  initial for (integer i = 0; i < 2400; i = i + 1) shadow[i] = 8'h00;
  always @(posedge clk) if (char_we) shadow[char_waddr] <= char_wdata;

  integer errors = 0;
  logic   exited = 1'b0;
  logic [31:0] exit_code;
  always @(posedge clk)
    if (rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready && u_soc.mem_req_we
        && u_soc.mem_req_addr == TOHOST_ADDR) begin
      exited    <= 1'b1;
      exit_code <= u_soc.mem_req_wdata;
    end

  task automatic press(input integer b);
    begin
      btn[b] = 1'b1;
      repeat (DEB * 3) @(posedge clk);
      btn[b] = 1'b0;
      repeat (DEB * 3) @(posedge clk);
    end
  endtask

  // row text must start with s (n characters)
  task automatic expect_row(input integer row, input [8*64-1:0] s,
                            input integer n, input [8*24-1:0] what);
    integer i, bad;
    begin
      bad = 0;
      for (i = 0; i < n; i = i + 1)
        if (shadow[row*80 + i] !== s[8*(n-1-i) +: 8]) bad = 1;
      if (bad) begin
        errors = errors + 1;
        $write("FAIL %0s: row %0d = \"", what, row);
        for (i = 0; i < n; i = i + 1) $write("%c", shadow[row*80 + i]);
        $display("\"");
      end else
        $display("ok   %0s", what);
    end
  endtask

  task automatic board_reset;
    begin
      rst_n = 1'b0;
      repeat (10) @(posedge clk);
      rst_n = 1'b1;
    end
  endtask

  initial begin : play
    integer i, leak;
    #1;
    $readmemh("../sw/demo/launcher_sim.hex", u_soc.u_mem.mem);   // once
    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    // run 1
    repeat (150_000) @(posedge clk);
    expect_row(0, "LENAS CPU  -  RV32IM", 20, "run 1 menu");
    press(0);
    repeat (150_000) @(posedge clk);
    expect_row(0, "LENAS CPU - LIVE COUNTERS   (SW1: PAINT)", 40, "run 1 paint title");

    // run 2: after a reset, with memory as run 1 left it
    board_reset();
    repeat (150_000) @(posedge clk);
    expect_row(0, "LENAS CPU  -  RV32IM", 20, "run 2 menu after reset");
    press(0);
    repeat (150_000) @(posedge clk);
    expect_row(0, "LENAS CPU - LIVE COUNTERS   (SW1: PAINT)", 40, "run 2 paint redraws");

    // run 3: demo_irq, no leaked selection press
    board_reset();
    repeat (150_000) @(posedge clk);
    press(1);
    repeat (150_000) @(posedge clk);
    expect_row(1, "BTN0 COLOR  BTN1 LOG", 20, "run 3 demo_irq title");
    leak = 0;
    begin : leak_scan
      reg [63:0] logline;
      logline = "BUTTON 1";
      for (i = 0; i < 8; i = i + 1)
        if (shadow[10*80 + i] !== logline[8*(7-i) +: 8]) leak = leak + 1;
    end
    if (leak == 0) begin
      errors = errors + 1;
      $display("FAIL run 3: the selection press leaked into demo_irq (row 10 logs BUTTON 1)");
    end else
      $display("ok   run 3 no leaked press");
    if (u_soc.u_core.dbg_traps !== 32'd0) begin
      errors = errors + 1;
      $display("FAIL run 3: %0d traps, expected 0", u_soc.u_core.dbg_traps);
    end

    // run 4: hello returns (SIM)
    board_reset();
    repeat (150_000) @(posedge clk);
    press(2);
    for (i = 0; i < 400_000 && !exited; i = i + 1) @(posedge clk);
    repeat (100) @(posedge clk);
    if (!exited || exit_code !== 32'd1) begin
      errors = errors + 1;
      $display("FAIL run 4: hello did not exit cleanly (exited=%b code=%0d)", exited, exit_code);
    end
    expect_row(0, "HELLO FROM LENAS CPU", 20, "run 4 hello banner");

    if (u_soc.u_core.dbg_flushes !==
        (2*u_soc.u_core.dbg_br_mispredicts + u_soc.u_core.dbg_late_mp + 4*u_soc.u_core.dbg_traps)) begin
      $display("BOOKS BROKEN");
      errors = errors + 1;
    end
    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin
    repeat (3_000_000) @(posedge clk);
    $display("RESULT: FAIL (timeout)");
    $finish;
  end
endmodule
