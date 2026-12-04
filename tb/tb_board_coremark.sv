`timescale 1ns/1ps

module tb_board_coremark #(
    parameter HEX = "../sw/coremark/riscv-cpu/coremark_board_2026-10-09.hex",
    parameter int DPOL  = 5,
    parameter int DSETS = 64,
    parameter [8*16-1:0] BOARD_TICKS = "1310202042",  // "" = predict only
    parameter longint MAX_CYCLES = 64'd3_000_000_000,
    parameter int FPU  = 0,
    parameter int MODE = 0
);
  logic clk = 0, rst_n = 0, halted;
  logic [3:0] btn = 4'b0;
  logic [1:0] sw  = 2'b0;
  logic        char_we;
  logic [11:0] char_waddr;
  logic [7:0]  char_wdata;

  soc_top #(.PROGRAM_HEX(HEX), .DCACHE_WB(1), .CACHE_POLICY(DPOL),
            .DCACHE_SETS(DSETS), .DCACHE_WAYS(4), .PREDICTOR(5), .BTB_ENTRIES(256),
            .ICACHE_SETS(16 * 32), .ICACHE_WAYS(1),
            .PREFETCH(2), .FPU(FPU)) u_soc (
    .clk(clk), .rst_n(rst_n),
    .irq_ext(1'b0), .btn(btn), .sw(sw),
    .uart_txd(), .led(),
    .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata),
    .fg_rgb(), .bg_rgb(),
    .halted(halted)
  );

  always #5 clk = ~clk;

  logic [7:0] shadow [0:2399];
  initial for (integer i = 0; i < 2400; i = i + 1) shadow[i] = 8'h20;
  always @(posedge clk) if (char_we) shadow[char_waddr] <= char_wdata;

  longint cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  function automatic bit row_starts(input integer r, input [8*40-1:0] s,
                                    input integer n);
    integer i; bit ok;
    begin
      ok = 1'b1;
      for (i = 0; i < n; i = i + 1)
        if (shadow[r*80 + i] != s[8*(n-1-i) +: 8]) ok = 1'b0;
      row_starts = ok;
    end
  endfunction

  function automatic [8*16-1:0] ticks_field(input integer r);
    integer i; reg [8*16-1:0] s;
    begin
      s = '0;
      for (i = 0; i < 16; i = i + 1) s = {s[8*15-1:0], shadow[r*80 + 19 + i]};
      for (i = 0; i < 16; i = i + 1) if (s[7:0] == 8'h20) s = s >> 8;
      ticks_field = s;
    end
  endfunction

  integer r, i;
  bit valid;
  reg [8*16-1:0] ticks;

  initial begin
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    fork
      wait (u_soc.u_mmio.led == 4'hC);
      begin
        wait (cyc >= MAX_CYCLES);
        for (r = 0; r < 30; r = r + 1) begin
          $write("   |");
          for (i = 0; i < 80; i = i + 1) $write("%c", shadow[r*80 + i]);
          $display("|");
        end
        $display("RESULT: FAIL (TIMEOUT after %0d cycles, LED %h, pc %h)",
                 cyc, u_soc.u_mmio.led, u_soc.u_core.pc);
        $finish;
      end
    join_any
    disable fork;
    repeat (1000) @(posedge clk);
    $display("LD3 at cycle %0d; the screen:", cyc);
    valid = 1'b0;
    ticks = '0;
    for (r = 0; r < 30; r = r + 1) begin
      $write("   |");
      for (i = 0; i < 80; i = i + 1) $write("%c", shadow[r*80 + i]);
      $display("|");
      if (MODE == 0 && row_starts(r, "Correct operation validated.", 28)) valid = 1'b1;
      if (MODE == 1 && row_starts(r, "verify_benchmark: PASS", 22)) valid = 1'b1;
      if (row_starts(r, "Total ticks      : ", 19)) ticks = ticks_field(r);
    end
    $display("RTL  : Total ticks %0s", ticks);
    if (BOARD_TICKS != "") $display("board: Total ticks %0s", BOARD_TICKS);
    if (!valid)                                      $display("RESULT: FAIL (not validated)");
    else if (BOARD_TICKS != "" && ticks != BOARD_TICKS) $display("RESULT: FAIL (ticks differ)");
    else if (BOARD_TICKS != "")                      $display("RESULT: PASS (silicon == RTL)");
    else                                             $display("RESULT: PASS (validated; prediction only)");
    $finish;
  end
endmodule
