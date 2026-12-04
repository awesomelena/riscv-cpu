`timescale 1ns/1ps

module tb_tmds;
  logic clk=0, rst_n=0; always #5 clk=~clk;
  logic [7:0] din=0; logic [1:0] ctrl=0; logic de=0; logic [9:0] dout;
  tmds_encoder u (.clk(clk),.rst_n(rst_n),.din(din),.ctrl(ctrl),.de(de),.dout(dout));

  function automatic int transitions(input logic [9:0] w);
    transitions = 0;
    for (int i=1;i<10;i++) if (w[i] !== w[i-1]) transitions++;
  endfunction

  int errors=0, worst_tr=0, min_cnt=0, max_cnt=0;
  initial begin
    repeat(4) @(posedge clk); rst_n=1; @(posedge clk);
    
    de=0;
    for (int c=0;c<4;c++) begin
      ctrl=c[1:0]; @(posedge clk); @(posedge clk);
      if (transitions(dout) < 6) begin
        $display("   !! ctrl %0d: only %0d transitions (want >=6 for lock)",
                 c, transitions(dout)); errors++;
      end
    end
    // all 256 data bytes, twice over so the disparity state is exercised
    de=1;
    for (int pass=0; pass<2; pass++)
      for (int b=0;b<256;b++) begin
        din = b[7:0]; @(posedge clk); #1;
        if (transitions(dout) > 5) begin
          $display("   !! byte %02h -> %b has %0d transitions (max 5)",
                   b, dout, transitions(dout)); errors++;
        end
        if (transitions(dout) > worst_tr) worst_tr = transitions(dout);
        if (u.cnt < min_cnt) min_cnt = u.cnt;
        if (u.cnt > max_cnt) max_cnt = u.cnt;
      end
    $display("tmds: 512 data symbols + 4 control symbols");
    $display("      worst transitions = %0d (spec max 5)", worst_tr);
    $display("      disparity range   = %0d .. %0d", min_cnt, max_cnt);
    $display("      errors = %0d", errors);
    $finish;
  end
  initial begin #200000; $display("TIMEOUT"); $finish; end
endmodule
