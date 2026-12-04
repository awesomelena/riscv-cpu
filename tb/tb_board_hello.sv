`timescale 1ns/1ps

module tb_board_hello #(
    parameter HEX = "../sw/demo/launcher_board_2026-10-09.hex",
    parameter int DPOL  = 5,
    parameter int DSETS = 64,
    parameter [8*16-1:0] BOARD_CPI    = "CPI = 1.15",
    parameter [8*16-1:0] BOARD_CYCLES = "5543",
    parameter [8*16-1:0] BOARD_INSTR  = "4782",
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

  task automatic show_row(input integer r);
    integer i;
    begin
      $write("   row %0d: \"", r);
      for (i = 0; i < 40; i = i + 1) $write("%c", shadow[r*80 + i]);
      $display("\"");
    end
  endtask

  integer errors = 0;
  reg [8*16-1:0] got_cpi, got_cyc, got_ins;
  // iverilog prints a string PARAMETER as empty under %s: copy to regs
  reg [8*16-1:0] b_cpi = BOARD_CPI, b_cyc = BOARD_CYCLES, b_ins = BOARD_INSTR;

  initial begin
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    // the menu: the launcher lights LED2 (MMIO_LED = 0x4) after drawing it
    wait (u_soc.u_mmio.led == 4'h4);
    $display("menu drawn at cycle %0d", u_soc.u_core.u_csr.mcycle);
    repeat (1000) @(posedge clk);
    // BTN2, held well past the debounce window, then released
    btn[2] = 1'b1;
    repeat (300_000) @(posedge clk);
    btn[2] = 1'b0;
    // hello writes MMIO_LED = 0x3 once rows 3 and 4 are on screen
    wait (u_soc.u_mmio.led == 4'h3);
    repeat (100) @(posedge clk);
    show_row(0); show_row(1); show_row(3); show_row(4);
    got_cpi = field(3, 0, 10);
    got_cyc = field(4, 8, 10);
    got_ins = field(4, 27, 10);
    $display("RTL  : %0s   CYCLES %0s   INSTR %0s", got_cpi, got_cyc, got_ins);
    $display("board: %0s   CYCLES %0s   INSTR %0s", b_cpi, b_cyc, b_ins);
    if (got_cpi != b_cpi) errors = errors + 1;
    if (got_cyc != b_cyc) errors = errors + 1;
    if (got_ins != b_ins) errors = errors + 1;
    if (errors == 0) $display("RESULT: PASS (silicon == RTL, cycle for cycle)");
    else             $display("RESULT: FAIL (%0d fields differ)", errors);
    $finish;
  end

  initial begin
    #50_000_000;   // 5 M cycles
    $display("RESULT: FAIL (timeout)");
    $finish;
  end
endmodule
