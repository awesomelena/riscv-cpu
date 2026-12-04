`timescale 1ns/1ps
module tb_tage;
  logic clk=0, rst_n=0; always #5 clk=~clk;
  logic [31:0] pc=32'h8000_0100, upc, upn; logic pred, uv=0, ut=0, il=0, ul=0;
  tage_predictor u_t (.clk(clk),.rst_n(rst_n),.if_pc(pc),.pred_taken(pred),
                      .upd_valid(uv),.upd_pc(upc),.upd_taken(ut),
                      .upd_pc_next(upn),.upd_load(ul),.if_load(il));
  int hits, tot, fails = 0;
  
  localparam real THRESH = 95.0;
  task judge(input string name);
    real pct;
    pct = 100.0 * hits / tot;
    $display("%-13s: %0d/%0d = %0.1f%% %s", name, hits, tot, pct,
             (pct >= THRESH) ? "" : "  <-- BELOW THRESHOLD");
    if (pct < THRESH) fails++;
  endtask
  
  task step(input logic [31:0] a, input logic taken);
    pc = a; upc = a; upn = a; ut = taken;
    il = 1; @(posedge clk); #1; il = 0;          // fetch: lookup -> ID
    tot++; if (pred === taken) hits++;
    ul = 1; @(posedge clk); #1; ul = 0;          // ID -> EX
    ul = 1; @(posedge clk); #1; ul = 0;          // EX -> MEM
    uv = 1; @(posedge clk); #1; uv = 0;          // MEM: update
  endtask
  initial begin
    repeat(4) @(posedge clk); rst_n=1; @(posedge clk);
    // pattern A: a loop branch, taken 7x then not-taken (period 8)
    hits=0; tot=0;
    for (int i=0;i<400;i++) step(32'h8000_0100, (i%8)!=7);
    judge("loop (T7,N)");
    // pattern B: strict alternation - needs history, defeats per-PC
    hits=0; tot=0;
    for (int i=0;i<400;i++) step(32'h8000_0200, i[0]);
    judge("alternate");
    // pattern C: period-5, longer than a 2-bit counter can hold
    hits=0; tot=0;
    for (int i=0;i<400;i++) step(32'h8000_0300, (i%5)<3);
    judge("period-5");
    if (fails == 0) $display("RESULT: PASS");
    else            $display("RESULT: FAIL (%0d pattern(s) below %0.0f%%)", fails, THRESH);
    $finish;
  end
  initial begin #500000; $display("TIMEOUT"); $finish; end
endmodule
