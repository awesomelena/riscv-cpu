`timescale 1ns/1ps
module tb_equiv;

  logic [31:0] result_m, result_w, rs1_d_x, imm_x, pc_x, pred_target_x;
  logic        br_fwd1_m, br_fwd1_w, is_jalr_x;
  logic [1:0]  cur2b;
  logic        taken, valid_old, valid_new;

  logic [31:0] br_fwd_rs1;
  assign br_fwd_rs1 = br_fwd1_m ? result_m : (br_fwd1_w ? result_w : rs1_d_x);

  // old form
  logic [31:0] o_base, o_sum, o_target;
  logic        o_mm;
  assign o_base   = is_jalr_x ? br_fwd_rs1 : pc_x;
  assign o_sum    = o_base + imm_x;
  assign o_target = is_jalr_x ? {o_sum[31:1], 1'b0} : o_sum;
  assign o_mm     = (pred_target_x != o_target);

  // new form (verbatim structure from core_pl.sv)
  logic [31:0] tsum_m, tsum_w, tsum_r, tsum_pc, jalr_sum, n_target;
  logic tmm_m, tmm_w, tmm_r, tmm_pc, n_mm;
  assign tsum_m   = result_m + imm_x;
  assign tsum_w   = result_w + imm_x;
  assign tsum_r   = rs1_d_x  + imm_x;
  assign tsum_pc  = pc_x     + imm_x;
  assign jalr_sum = br_fwd1_m ? tsum_m : (br_fwd1_w ? tsum_w : tsum_r);
  assign n_target = is_jalr_x ? {jalr_sum[31:1], 1'b0} : tsum_pc;
  assign tmm_m  = (pred_target_x != {tsum_m[31:1], 1'b0});
  assign tmm_w  = (pred_target_x != {tsum_w[31:1], 1'b0});
  assign tmm_r  = (pred_target_x != {tsum_r[31:1], 1'b0});
  assign tmm_pc = (pred_target_x != tsum_pc);
  assign n_mm   = is_jalr_x ? (br_fwd1_m ? tmm_m : (br_fwd1_w ? tmm_w : tmm_r)) : tmm_pc;

  // BHT 2-bit: old write semantics vs new next-state
  logic [1:0] old_after, bht_next;
  always_comb begin
    // old: write only when it changes; no-write == keep
    if (taken)  old_after = (cur2b == 2'b11) ? cur2b : (cur2b + 2'b01);
    else        old_after = (cur2b == 2'b00) ? cur2b : (cur2b - 2'b01);
  end
  assign bht_next = taken ? ((cur2b == 2'b11) ? 2'b11 : cur2b + 2'b01)
                          : ((cur2b == 2'b00) ? 2'b00 : cur2b - 2'b01);

  // btb_valid: old vs new next-state
  assign valid_new = valid_old | taken;   // new OR write-back
  logic valid_after_old;
  assign valid_after_old = taken ? 1'b1 : valid_old;

  integer i;
  integer seed;
  initial begin
    seed = 42;
    for (i = 0; i < 2000000; i = i + 1) begin
      result_m      = $random(seed); result_w  = $random(seed);
      rs1_d_x       = $random(seed); imm_x     = $random(seed);
      pc_x          = $random(seed); pred_target_x = $random(seed);
      br_fwd1_m = $random(seed); br_fwd1_w = $random(seed);
      is_jalr_x = $random(seed);
      cur2b     = $random(seed); taken = $random(seed);
      valid_old = $random(seed);
      #1; 
      
      if (i % 4 == 0) pred_target_x = o_target;         // exact match
      if (i % 4 == 1) pred_target_x = o_target ^ 32'h1; // LSB-only diff
      #1;
      if (n_target !== o_target)
        $fatal(1, "TARGET DIVERGE @%0d: old=%h new=%h (jalr=%b m=%b w=%b)",
               i, o_target, n_target, is_jalr_x, br_fwd1_m, br_fwd1_w);
      if (n_mm !== o_mm)
        $fatal(1, "MISMATCH-BIT DIVERGE @%0d: old=%b new=%b", i, o_mm, n_mm);
      if (bht_next !== old_after)
        $fatal(1, "BHT DIVERGE @%0d: cur=%b taken=%b old=%b new=%b",
               i, cur2b, taken, old_after, bht_next);
      if (valid_new !== valid_after_old)
        $fatal(1, "VALID DIVERGE @%0d", i);
    end
    $display("EQUIVALENCE: 2,000,000 vectors, zero divergences (targets, mismatch bit, BHT next-state, btb_valid).");
    $finish;
  end
endmodule
