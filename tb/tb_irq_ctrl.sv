`timescale 1ns/1ps

module tb_irq_ctrl;
  localparam int DEB = 16;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  logic [3:0]  btn = 4'b0;
  logic [1:0]  sw  = 2'b01;          // SW0 ON from before reset
  logic        reg_we = 0;
  logic [31:0] reg_wdata = 0, reg_rdata;
  logic        irq;

  irq_ctrl #(.DEBOUNCE_CYCLES(DEB)) dut (
    .clk(clk), .rst_n(rst_n), .btn(btn), .sw(sw),
    .reg_we(reg_we), .reg_wdata(reg_wdata), .reg_rdata(reg_rdata),
    .irq_ext(irq));

  integer errors = 0;
  wire [5:0] pending = reg_rdata[5:0];
  wire [5:0] levels  = reg_rdata[17:12];

  task automatic expect_pending(input [5:0] want, input string what);
    if (pending !== want) begin
      $display("  FAIL %s: pending=%b expected %b", what, pending, want);
      errors++;
    end else $display("  ok   %s (pending=%b)", what, pending);
  endtask

  task automatic w1c(input [5:0] bits);
    @(posedge clk); reg_we <= 1; reg_wdata <= {26'b0, bits};
    @(posedge clk); reg_we <= 0; reg_wdata <= 0;
    @(posedge clk);
  endtask

  task automatic settle; repeat (DEB * 3) @(posedge clk); endtask

  integer k;
  initial begin
    repeat (3) @(posedge clk);
    rst_n = 1;

    settle; settle;
    expect_pending(6'b0, "T1 switch ON at power-up raises no event");
    if (levels[4] !== 1'b1) begin
      $display("  FAIL T1: SW0 level reads %b, expected 1 once settled", levels[4]); errors++;
    end
    if (irq !== 1'b0) begin $display("  FAIL T1: irq_ext high"); errors++; end

    for (k = 0; k < 6; k++) begin
      btn[0] = 1; repeat (DEB/4) @(posedge clk);
      btn[0] = 0; repeat (DEB/4) @(posedge clk);
    end
    settle;
    expect_pending(6'b0, "T2 sub-window bounce absorbed");

    btn[1] = 1; settle;
    expect_pending(6'b000010, "T3 BTN1 press sets bit 1");
    w1c(6'b000010);
    btn[1] = 0; settle;
    expect_pending(6'b0, "T3 BTN1 release sets nothing");

    sw[0] = 0; settle;
    expect_pending(6'b010000, "T4 SW0 1->0 sets bit 4");
    w1c(6'b010000);
    sw[0] = 1; settle;
    expect_pending(6'b010000, "T4 SW0 0->1 sets bit 4");

    btn[2] = 1; settle;                        // pending = bit4 | bit2
    w1c(6'b000100);
    expect_pending(6'b010000, "T5 W1C cleared only bit 2");
    w1c(6'b010000);
    expect_pending(6'b0, "T5 W1C cleared bit 4");
    btn[2] = 0; settle;

    btn[3] = 1;
    for (k = 0; k < 64; k++) begin
      @(posedge clk); #1;
      if (dut.set_mask[3]) begin
        reg_we = 1; reg_wdata = 32'h8;        // clear bit 3 in the same cycle
        @(posedge clk); #1;
        reg_we = 0; reg_wdata = 0;
        k = 1000;
      end
    end
    expect_pending(6'b001000, "T6 edge coinciding with W1C survives");

    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin #200000; $display("RESULT: FAIL (timeout)"); $finish; end
endmodule
