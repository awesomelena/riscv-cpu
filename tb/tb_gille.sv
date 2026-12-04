`timescale 1ns/1ps
module tb_gille;
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  logic       touch_valid = 0, alloc_valid = 0;
  logic [1:0] ev_way = 0;
  logic [0:0] ev_set = 0;
  logic [1:0] v_lru, v_fifo, v_nru, v_plru, v_slru, v_1b;

  policy_lru  #(.SETS(2), .WAYS(4)) u_lru  (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(ev_set), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(ev_set), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_lru));
  policy_fifo #(.SETS(2), .WAYS(4)) u_fifo (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(ev_set), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(ev_set), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_fifo));
  policy_nru  #(.SETS(2), .WAYS(4)) u_nru  (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(ev_set), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(ev_set), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_nru));
  policy_plru #(.SETS(2), .WAYS(4)) u_plru (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(ev_set), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(ev_set), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_plru));
  policy_slru #(.SETS(2), .WAYS(4)) u_slru (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(ev_set), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(ev_set), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_slru));
  policy_1b   #(.SETS(2), .WAYS(4)) u_1b   (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(ev_set), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(ev_set), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_1b));

  // the set as the cache sees it
  logic [31:0] tags [0:3];
  logic        vld  [0:3];
  int          pol;        // 0 LRU 1 1b 3 FIFO 4 NRU 5 PLRU 6 SLRU
  int          errors = 0, checks = 0;
  logic [1:0]  last_evict;
  logic        last_hit;

  function automatic logic [1:0] victim();
    case (pol)
      0: victim = v_lru;   1: victim = v_1b;   3: victim = v_fifo;
      4: victim = v_nru;   5: victim = v_plru; default: victim = v_slru;
    endcase
  endfunction

  task automatic start(input int p);
    pol = p;
    rst_n = 0; repeat (2) @(posedge clk); #1 rst_n = 1;
    for (int w = 0; w < 4; w++) vld[w] = 0;
    access(32'h300); access(32'h4300); access(32'h8300); access(32'hc300);
  endtask

  // one access: hit -> touch; miss -> first invalid way, else the policy
  task automatic access(input logic [31:0] a);
    int hw, fw;
    hw = -1; fw = -1;
    for (int w = 3; w >= 0; w--) begin
      if (vld[w] && tags[w] == a) hw = w;
      if (!vld[w]) fw = w;
    end
    @(negedge clk);
    if (hw >= 0) begin
      last_hit = 1; last_evict = 'x;
      ev_way = hw[1:0]; touch_valid = 1;
    end else begin
      last_hit = 0;
      ev_way = (fw >= 0) ? fw[1:0] : victim();
      last_evict = ev_way;
      tags[ev_way] = a; vld[ev_way] = 1;
      alloc_valid = 1;
    end
    @(negedge clk); touch_valid = 0; alloc_valid = 0;
    repeat (2) @(negedge clk); 
  endtask

  task automatic check(input string what, input string got, input string want);
    checks++;
    if (got != want) begin
      errors++;
      $display("  MISMATCH %-28s got %-8s thesis %s", what, got, want);
    end else
      $display("  ok       %-28s %s", what, got);
  endtask

  function automatic string hm();
    string s;
    if (last_hit) s = "Hit";
    else          s = $sformatf("Miss/%0d", last_evict);
    return s;
  endfunction
  function automatic string bits4(input logic [3:0] b); return $sformatf("%b", b); endfunction
  function automatic string bits3(input logic [2:0] b); return $sformatf("%b", b); endfunction

  // MRU -> LRU order from policy_lru's matrix (row popcount = rank)
  function automatic string lru_order();
    string s; int rank [0:3];
    for (int i = 0; i < 4; i++) rank[i] = $countones(u_lru.g_assoc.order[0][i]);
    s = "";
    for (int r = 3; r >= 0; r--)
      for (int i = 0; i < 4; i++)
        if (rank[i] == r) begin
          s = {s, $sformatf("%0d", i)};
          if (r > 0) s = {s, ","};
        end
    return s;
  endfunction

  task automatic step_m(input logic [31:0] a, input string want_hm, input string want_bits);
    access(a);
    check($sformatf("PLRUm   %h", a), hm(), want_hm);
    check($sformatf("PLRUm   %h status", a), bits4(u_nru.g_assoc.ref_bits[0]), want_bits);
  endtask
  task automatic step_t(input logic [31:0] a, input string want_hm, input string want_bits);
    access(a);
    check($sformatf("PLRUt   %h", a), hm(), want_hm);
    check($sformatf("PLRUt   %h status", a), bits3(u_plru.g_assoc.tree[0]), want_bits);
  endtask
  task automatic step_l(input logic [31:0] a, input string want_hm, input string want_ord);
    access(a);
    check($sformatf("LRU     %h", a), hm(), want_hm);
    check($sformatf("LRU     %h MRU->LRU", a), lru_order(), want_ord);
  endtask
  task automatic one_bit_check(input string what);
    string got, want;
    got = $sformatf("%0d", victim());
    if (victim() >= 2) want = got;
    else               want = "2 or 3";
    check(what, got, want);
  endtask
  task automatic step_r(input logic [31:0] a, input string want_hm);
    access(a);
    check($sformatf("RR/FIFO %h", a), hm(), want_hm);
  endtask

  initial begin
    
    $display("Table 22 - PLRUm  (policy_nru, POLICY 4)");
    start(4);
    check("PLRUm   after the fill", bits4(u_nru.g_assoc.ref_bits[0]), "1000");
    step_m(32'h8300,  "Hit",    "1100");
    step_m(32'h10300, "Miss/0", "1101");
    step_m(32'h14300, "Miss/1", "0010");
    step_m(32'hc300,  "Hit",    "1010");
    step_m(32'h10300, "Hit",    "1011");
    step_m(32'h1c300, "Miss/2", "0100");
    step_m(32'h10300, "Hit",    "0101");
    step_m(32'h20300, "Miss/1", "0111");
    step_m(32'h1c300, "Hit",    "0111");

    $display("B.3.g - PLRUt  (policy_plru, POLICY 5)");
    start(5);
    step_t(32'h10300, "Miss/0", "011");
    step_t(32'h300,   "Miss/2", "110");
    step_t(32'hc300,  "Hit",    "010");
    step_t(32'h18300, "Miss/1", "001");

    $display("Table 24 - LRU  (policy_lru, POLICY 0)");
    start(0);
    step_l(32'h10300, "Miss/0", "0,3,2,1");
    step_l(32'h300,   "Miss/1", "1,0,3,2");
    step_l(32'h10300, "Hit",    "0,1,3,2");
    step_l(32'h14300, "Miss/2", "2,0,1,3");
    step_l(32'h18300, "Miss/3", "3,2,0,1");
    step_l(32'h300,   "Hit",    "1,3,2,0");
    step_l(32'hc300,  "Miss/0", "0,1,3,2");
    step_l(32'h300,   "Hit",    "1,0,3,2");
    step_l(32'h4300,  "Miss/2", "2,1,0,3");
    step_l(32'h18300, "Hit",    "3,2,1,0");

    $display("B.3.d - Round Robin  (policy_fifo, POLICY 3)");
    start(3);
    step_r(32'h10300, "Miss/0");
    step_r(32'h4300,  "Hit");
    step_r(32'h1c300, "Miss/1");
    step_r(32'h8300,  "Hit");
    step_r(32'h14300, "Miss/2");
    step_r(32'h18300, "Miss/3");

    $display("1-bit rule (thesis 3.4.1) on POLICY 1 (1b)");
    start(1);
    access(32'h4300);   // hit way 1: MRU half = {0,1} -> victim must be 2 or 3
    one_bit_check("1-bit   victim after hit way 1");
    access(32'h300);    // hit way 0
    one_bit_check("1-bit   victim after hit way 0");

    $display("TB_GILLE: %0d checks, %0d mismatches", checks, errors);
    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL");
    $finish;
  end
endmodule
