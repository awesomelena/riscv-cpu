`timescale 1ns/1ps
module tb_video_timing;
  logic clk=0, rst_n=0; always #5 clk=~clk;   // 100 MHz for speed; ratios only
  logic [9:0] x,y; logic de,hsync,vsync,fs;
  video_timing u (.clk(clk),.rst_n(rst_n),.x(x),.y(y),.de(de),
                  .hsync(hsync),.vsync(vsync),.frame_start(fs));
  int errors=0, de_cnt=0, hs_len=0, vs_lines=0, frames=0, lines=0;
  logic hs_d=1, vs_d=1; int done=0;
  initial begin
    repeat(4) @(posedge clk); rst_n=1;
    @(posedge fs); #1;
    // count one full frame
    de_cnt=0; hs_len=0; vs_lines=0; lines=0;
    // iverilog 12 has no `break`, so a done flag drives the loop
    done = 0;
    while (!done) begin
      @(posedge clk); #1;   
      if (de) de_cnt++;
      if (!hsync) hs_len++;
      if (hsync && !hs_d) lines++;          // count hsync pulses = lines
      if (!vsync && vs_d) vs_lines = lines; // vsync start, in lines
      hs_d = hsync; vs_d = vsync;
      if (fs && lines > 0) done = 1;   
    end
    $display("video_timing, one frame:");
    $display("   de pixels   = %0d  (expect 307200 = 640x480)", de_cnt);
    $display("   lines       = %0d  (expect 525)", lines);
    $display("   hsync total = %0d  (expect 96*525 = 50400)", hs_len);
    if (de_cnt != 640*480) begin $display("   !! de count wrong"); errors++; end
    if (lines   != 525)    begin $display("   !! line count wrong"); errors++; end
    if (hs_len  != 96*525) begin $display("   !! hsync width wrong"); errors++; end
    // polarity: both must be high during the visible area
    @(posedge fs); @(posedge clk); @(posedge clk);
    if (!de || !hsync || !vsync) begin
      $display("   !! at top-left pixel: de=%b hsync=%b vsync=%b (want 1,1,1)",
               de,hsync,vsync); errors++; end
    $display("   errors = %0d", errors);
    $finish;
  end
  initial begin #20000000; $display("TIMEOUT"); $finish; end
endmodule
