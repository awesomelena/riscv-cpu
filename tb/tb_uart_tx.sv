`timescale 1ns/1ps

module tb_uart_tx;
  localparam int CLK_HZ=100_000_000, BAUD=115_200, DIV=CLK_HZ/BAUD;
  logic clk=0, rst_n=0; always #5 clk=~clk;
  logic [7:0] data=0; logic valid=0, ready, tx;
  uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u (.clk(clk),.rst_n(rst_n),
      .data(data),.valid(valid),.ready(ready),.tx(tx));

  int errors=0;
  logic [7:0] got;
  
  task automatic recv(output logic [7:0] b);
    @(negedge tx);                       // start bit edge
    repeat (DIV + DIV/2) @(posedge clk); // skip start, land mid-bit0
    for (int i=0;i<8;i++) begin
      b[i] = tx;
      repeat (DIV) @(posedge clk);
    end
    if (tx !== 1'b1) begin $display("   !! stop bit not high"); errors++; end
  endtask

  task automatic send(input logic [7:0] c);
    wait (ready); data=c; valid=1; @(posedge clk); valid=0;
  endtask

  logic [7:0] expect_q [$];
  initial begin
    repeat(4) @(posedge clk); rst_n=1; @(posedge clk);
    if (tx !== 1'b1) begin $display("!! idle line not high"); errors++; end

    foreach (expect_q[i]) begin
      fork
        send(expect_q[i]);
        recv(got);
      join
      if (got !== expect_q[i]) begin
        $display("   !! byte %0d: got %02h want %02h", i, got, expect_q[i]);
        errors++;
      end
      wait (ready);
      repeat (DIV) @(posedge clk);      // full idle bit between characters
    end

    $display("uart: sent/received %0d bytes, errors=%0d", expect_q.size(), errors);
    $display("      DIVISOR=%0d (%0.2f cycles/bit ideal)", DIV, 1.0*CLK_HZ/BAUD);
    $finish;
  end
  initial begin
    expect_q = '{8'h48,8'h45,8'h4C,8'h4C,8'h4F,8'h00,8'hFF,8'hA5,8'h5A};
    #3000000; $display("TIMEOUT"); $finish;
  end
endmodule
