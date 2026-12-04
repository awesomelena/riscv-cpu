`timescale 1ns/1ps

module tb_board_irqdemo #(
    parameter HEX = "../sw/demo/launcher_board_2026-10-09.hex",
    parameter int DPOL  = 5,
    parameter int DSETS = 64,
    parameter int FPU   = 0  
);
  logic clk = 0, rst_n = 0, halted;
  logic [3:0] btn = 4'b0;
  logic [1:0] sw  = 2'b10;        // SW1 up, SW0 down: CPI view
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

  reg [8*16-1:0] got [0:3];
  reg [8*16-1:0] want [0:3];
  integer i, nbad;

  task automatic press(input integer b);
    btn[b] = 1'b1; repeat (300_000) @(posedge clk);
    btn[b] = 1'b0; repeat (300_000) @(posedge clk);
  endtask

  task automatic show_rows;
    $write("   row 3: \"");
    for (i = 0; i < 40; i = i + 1) $write("%c", shadow[3*80 + i]);
    $display("\"");
    $write("   row 5: \"");
    for (i = 0; i < 40; i = i + 1) $write("%c", shadow[5*80 + i]);
    $display("\"");
  endtask

  initial begin
    want[0] = "1.41"; want[1] = "1.41"; want[2] = "1.41"; want[3] = "1.41";
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    wait (u_soc.u_mmio.led == 4'h4);           // menu drawn
    repeat (300_000) @(posedge clk);           // switch levels debounced
    press(1);                                  // BTN1: demo_irq.c
    repeat (25_000_000) @(posedge clk);        // two full 10 M-cycle windows
    show_rows; got[0] = field(3, 18, 10);
    press(0);                                  // BTN0: colour, PRESSES 1/0/0
    repeat (25_000_000) @(posedge clk);
    show_rows; got[1] = field(3, 18, 10);
    press(1);                                  // BTN1: log line, 1/1/0
    repeat (25_000_000) @(posedge clk);
    show_rows; got[2] = field(3, 18, 10);
    press(2);                                  // BTN2: zero counters, 1/1/1
    repeat (25_000_000) @(posedge clk);
    show_rows; got[3] = field(3, 18, 10);
    nbad = 0;
    for (i = 0; i < 4; i = i + 1) begin
      $display("step %0d  RTL: CPI %0s   board: CPI %0s", i, got[i], want[i]);
      if (got[i] != want[i]) nbad = nbad + 1;
    end
    if (nbad == 0) $display("RESULT: PASS (silicon == RTL)");
    else           $display("RESULT: FAIL (%0d of 4 differ)", nbad);
    $finish;
  end
endmodule
