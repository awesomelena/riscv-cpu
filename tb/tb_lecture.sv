`timescale 1ns/1ps
module tb_lecture;
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;
  logic       touch_valid = 0, alloc_valid = 0;
  logic [1:0] ev_way = 0;
  logic [1:0] v_lru, v_1b, v_fifo, v_nru, v_plru, v_slru;
  policy_lru #(.SETS(2), .WAYS(4)) u_policy_lru (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(1'b0), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(1'b0), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_lru));
  policy_1b #(.SETS(2), .WAYS(4)) u_policy_1b (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(1'b0), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(1'b0), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_1b));
  policy_fifo #(.SETS(2), .WAYS(4)) u_policy_fifo (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(1'b0), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(1'b0), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_fifo));
  policy_nru #(.SETS(2), .WAYS(4)) u_policy_nru (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(1'b0), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(1'b0), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_nru));
  policy_plru #(.SETS(2), .WAYS(4)) u_policy_plru (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(1'b0), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(1'b0), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_plru));
  policy_slru #(.SETS(2), .WAYS(4)) u_policy_slru (.clk(clk), .rst_n(rst_n),
    .touch_valid(touch_valid), .touch_set(1'b0), .touch_way(ev_way),
    .alloc_valid(alloc_valid), .alloc_set(1'b0), .alloc_way(ev_way),
    .query_set(1'b0), .victim_way(v_slru));

  localparam int CONTROL = 15;
  int pol;
  int tags [0:3]; bit vld [0:3];
  int stk [0:3];              // LRU: stk[0] = MRU
  int fifo_c;                 // FIFO counter
  bit half1b; int cnt1b;      // 1b
  bit nb [0:3];               // NRU
  bit I2, I1, I0;             // PLRU
  int prot [0:3]; int prot_n;  // SLRU lists, index 0 = MRU
  int prob [0:3]; int prob_n;

  function automatic int rtl_victim();
    case (pol)
      0: return v_lru;   1: return v_1b;   3: return v_fifo;
      4: return v_nru;   6: return v_slru; default: return v_plru;
    endcase
  endfunction

  function automatic int model_victim();
    int v;
    case (pol)
      0: v = stk[3];
      1: v = (half1b ? 0 : 2) + cnt1b;
      3: v = fifo_c;
      4: begin v = 0; for (int w = 3; w >= 0; w--) if (!nb[w]) v = w; end
      6: v = prob[prob_n-1];
      CONTROL: v = (I2 == 0) ? ((I0 == 0) ? 0 : 1) : ((I1 == 0) ? 2 : 3);
      default: v = (I2 == 0) ? ((I0 == 0) ? 3 : 2) : ((I1 == 0) ? 1 : 0);
    endcase
    return v;
  endfunction

  task automatic model_use(input int w, input bit miss);
    int k, pos, d; bit in_prot;
    pos = 0; for (k = 0; k < 4; k++) if (stk[k] == w) pos = k;      // LRU
    for (k = pos; k > 0; k--) stk[k] = stk[k-1];
    stk[0] = w;
    half1b = (w >= 2);                                              // 1b
    if (miss) cnt1b = (cnt1b + 1) % 2;
    if (miss) fifo_c = (fifo_c + 1) % 4;                            // FIFO
    nb[w] = 1;                                                      // NRU
    if (nb[0] && nb[1] && nb[2] && nb[3]) begin
      for (k = 0; k < 4; k++) nb[k] = 0;
      nb[w] = 1;
    end
    case (w)                                                        // PLRU
      0: begin I2 = 0; I1 = 0; end
      1: begin I2 = 0; I1 = 1; end
      2: begin I2 = 1; I0 = 0; end
      default: begin I2 = 1; I0 = 1; end
    endcase
    // SLRU: in_prot / take out of a list / put at the MRU end
    in_prot = 0;
    for (k = 0; k < prot_n; k++) if (prot[k] == w) in_prot = 1;
    if (in_prot) begin                         // take w out of prot
      pos = 0; for (k = 0; k < prot_n; k++) if (prot[k] == w) pos = k;
      for (k = pos; k < prot_n - 1; k++) prot[k] = prot[k+1];
      prot_n--;
    end else begin                             // take w out of prob
      pos = 0; for (k = 0; k < prob_n; k++) if (prob[k] == w) pos = k;
      for (k = pos; k < prob_n - 1; k++) prob[k] = prob[k+1];
      prob_n--;
    end
    if (miss) begin                            // install: probationary MRU
      for (k = prob_n; k > 0; k--) prob[k] = prob[k-1];
      prob[0] = w; prob_n++;
    end else begin                             // hit: protected MRU
      if (!in_prot && prot_n >= 2) begin       // full: demote its LRU
        d = prot[prot_n-1]; prot_n--;
        for (k = prob_n; k > 0; k--) prob[k] = prob[k-1];
        prob[0] = d; prob_n++;
      end
      for (k = prot_n; k > 0; k--) prot[k] = prot[k-1];
      prot[0] = w; prot_n++;
    end
  endtask

  int errors, repl, failed = 0;
  task automatic run(input int p, input int seed, input string name);
    int a, hw, fw, w, rv, mv, s;
    pol = p; errors = 0; repl = 0; s = seed;
    rst_n = 0; repeat (2) @(posedge clk); #1 rst_n = 1;
    for (int k = 0; k < 4; k++) begin vld[k] = 0; stk[k] = 3 - k; nb[k] = 0; end
    fifo_c = 0; half1b = 0; cnt1b = 0; I2 = 0; I1 = 0; I0 = 0;
    prot_n = 0; prob_n = 4; for (int k = 0; k < 4; k++) prob[k] = k;
    for (int n = 0; n < 20000; n++) begin
      a = $urandom(s) % 8; s = s + 1;
      hw = -1; fw = -1;
      for (int k = 3; k >= 0; k--) begin
        if (vld[k] && tags[k] == a) hw = k;
        if (!vld[k]) fw = k;
      end
      @(negedge clk);
      if (hw >= 0) begin
        w = hw; ev_way = w; touch_valid = 1; model_use(w, 0);
      end else begin
        if (fw >= 0) w = fw;
        else begin
          repl++;
          rv = rtl_victim(); mv = model_victim();
          if (rv != mv) begin
            errors++;
            if (errors <= 3 && p != CONTROL)
              $display("    step %0d: RTL victim %0d, lecture model %0d", n, rv, mv);
          end
          w = rv;
        end
        ev_way = w; alloc_valid = 1; model_use(w, 1);
        tags[w] = a; vld[w] = 1;
      end
      @(negedge clk); touch_valid = 0; alloc_valid = 0;
      repeat (2) @(negedge clk);    // policy_lru applies a promotion a cycle late
    end
    if (p == CONTROL) begin
      $display("  %-28s %5d replacements, %5d differ (must be nearly all)", name, repl, errors);
      if (errors < repl * 9 / 10) failed++;
    end else begin
      $display("  %-28s %5d replacements, %5d differ", name, repl, errors);
      if (errors != 0) failed++;
    end
  endtask

  initial begin
    $display("RTL vs the course's replacement policies (20000 random accesses, 8 tags, 4 ways):");
    run(0, 11, "LRU     (POLICY 0)");
    run(1, 22, "1b      (POLICY 1)");
    run(3, 33, "FIFO    (POLICY 3)");
    run(4, 44, "NRU     (POLICY 4)");
    run(5, 55, "PLRU    (POLICY 5)");
    run(6, 66, "SLRU    (POLICY 6)");
    run(CONTROL, 55, "control: slide 41 as printed");
    if (failed == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL (%0d)", failed);
    $finish;
  end
endmodule
