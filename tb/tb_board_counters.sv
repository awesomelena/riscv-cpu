`timescale 1ns/1ps

module tb_board_counters #(
    parameter HEX = "../sw/demo/launcher_board_2026-10-09.hex",
    parameter int DPOL  = 5,
    parameter int DSETS = 64,
    parameter [8*16-1:0] BOARD_CPI = "1.44",
    parameter int PRESSES = 120,
    parameter int FPU = 0        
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

  function automatic [8*16-1:0] field(input integer r, input integer c,
                                      input integer n);
    integer i; reg [8*16-1:0] s;
    begin
      s = '0;
      for (i = 0; i < n; i = i + 1) s = {s[8*15-1:0], shadow[r*80 + c + i]};
      for (i = 0; i < n; i = i + 1) if (s[7:0] == 8'h20) s = s >> 8;
      field = s;
    end
  endfunction

  reg [8*16-1:0] got, want = BOARD_CPI;
  integer i;

  initial begin
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    wait (u_soc.u_mmio.led == 4'h4);           // menu drawn
    repeat (1000) @(posedge clk);
    btn[0] = 1'b1;                             // BTN0: paint.c, counters app
    repeat (300_000) @(posedge clk);
    btn[0] = 1'b0;
    repeat (300_000) @(posedge clk);
    for (i = 0; i < PRESSES; i = i + 1) begin  // TRAPS -> PRESSES
      btn[0] = 1'b1; repeat (150_000) @(posedge clk);
      btn[0] = 1'b0; repeat (150_000) @(posedge clk);
    end
    // two full 10 M-cycle windows after the last press
    repeat (25_000_000) @(posedge clk);
    $write("   row 5: \"");
    for (i = 0; i < 20; i = i + 1) $write("%c", shadow[5*80 + i]);
    $display("\"");
    $write("   row 0: \"");
    for (i = 0; i < 40; i = i + 1) $write("%c", shadow[i]);
    $display("\"");
    $write("   row 3: \"");
    for (i = 0; i < 40; i = i + 1) $write("%c", shadow[3*80 + i]);
    $display("\"");
    got = field(3, 10, 10);
    $display("RTL  : CPI %0s", got);
    $display("board: CPI %0s", want);
    if (got == want) $display("RESULT: PASS (silicon == RTL)");
    else             $display("RESULT: FAIL");
    $finish;
  end
endmodule
