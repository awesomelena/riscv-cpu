module core_pl
  import riscv_pkg::*;
#(
  parameter logic [31:0] RESET_PC = 32'h8000_0000,
  parameter int PREDICTOR = 0,
  parameter int BTB_ENTRIES = 64,
  parameter int FPU = 0
)(
  input  logic        clk,
  input  logic        rst_n,

  output logic        i_mem_req_valid,
  input  logic        i_mem_req_ready,
  input  logic        i_mem_ready_if_req,
  output logic [31:0] i_mem_req_addr,
  output logic        i_mem_req_we,
  output logic [31:0] i_mem_req_wdata,
  output logic [3:0]  i_mem_req_wstrb,
  input  logic        i_mem_resp_valid,
  input  logic [31:0] i_mem_resp_rdata,
  input  logic [31:0] i_mem_resp_mirror,

  output logic        d_mem_req_valid,
  input  logic        d_mem_req_ready,
  output logic [31:0] d_mem_req_addr,
  output logic        d_mem_req_we,
  output logic [31:0] d_mem_req_wdata,
  output logic [3:0]  d_mem_req_wstrb,
  input  logic        d_mem_resp_valid,
  input  logic [31:0] d_mem_resp_rdata,
  input  logic [31:0] d_mem_resp_bram,
  input  logic [31:0] d_mem_resp_uc,
  input  logic        d_mem_resp_from_bram,
  output logic [11:0] d_mem_pre_addr,
  output logic        d_mem_pre_load,

  output logic        i_cache_inval,
  input  logic        i_busy,

  output logic        halted,
  output logic [31:0] dbg_cycles,
  output logic [31:0] dbg_instret,
  output logic [31:0] dbg_stall_cache,
  output logic [31:0] dbg_stall_hazard,
  output logic [31:0] dbg_stall_muldiv,
  output logic [31:0] dbg_flushes,

  output logic [31:0] dbg_br_lookups,
  output logic [31:0] dbg_br_predict_taken,
  output logic [31:0] dbg_br_mispredicts,
  output logic [31:0] dbg_btb_target_misses,
  input  logic        irq_ext,
  output logic [31:0] dbg_traps
);

  localparam logic [31:0] NOP = 32'h0000_0013;

  (* max_fanout = 30 *) logic        stall;            
  (* max_fanout = 30 *) logic        redirect;         
  logic [31:0] redirect_target;
  logic [31:0] repair_target;
  logic [31:0] pc_id;
  logic        is_mul_m;
  logic [4:0]  rd_a_m;
  logic        mem_read_m;
  logic        mem_write_m;

  logic md_hold;   
  (* max_fanout = 30 *) logic miss_hold;
  (* max_fanout = 30 *) logic i_miss;
  (* max_fanout = 30 *) logic d_miss;
  (* max_fanout = 30 *) logic fe_hold;

  logic [31:0] pc_x;
  logic        valid_x;
  logic        is_fence_i_x;
  logic        pred_taken_x;
  logic [31:0] pred_target_x;
  logic        is_csr_x, csr_imm_x, is_mret_x, illegal_x, is_ecall_x;
  logic        is_fp_x, fp_rm_used_x;
  logic        fp_ill_x;
  logic [2:0]  frm_eff;
  logic        fs_off;
  logic        is_fpi_x, is_fpi_m, is_fpld_x, is_fpld_m, is_fpld_w;
  logic        fp_wait_x;
  logic        crack_lo, crack_q, uop_lo_m, uop_lo_w;
  fp_unit_e    fp_unit_x;
  logic [3:0]  fp_op_x;
  logic        fp_fmt_x, fp_rs1_x, fp_rs2_x, fp_rs3_x, fp_rd_x, fp_c_rs2_x;
  logic [1:0]  csr_op_x;
  logic [11:0] csr_addr_x;
  logic        mispredict;
  logic        ex_is_control_flow;
  logic        trap_taken, irq_take;
  logic        trap_taken_pc, sync_trap_nh, irq_nh;
  logic [31:0] csr_rdata, mtvec_out, mepc_out;
  logic        csr_illegal, irq_ready, trap_enabled;
  logic        csr_bad;
  logic        late_x, late_m;
  logic        lr_nh;
  logic        lr;
  logic [31:0] late_target;
  logic        upd_valid_m, upd_taken_m, upd_is_jump_m;
  logic [31:0] upd_target_m, pc_m;

  logic i_req_sent, d_req_sent;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) i_req_sent <= 1'b0;
    else if (!fe_hold) i_req_sent <= 1'b0;
    else if (redirect) i_req_sent <= 1'b0;
    else if (i_mem_req_valid && i_mem_req_ready) i_req_sent <= 1'b1;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) d_req_sent <= 1'b0;
    else if (!miss_hold) d_req_sent <= 1'b0;
    else if (d_mem_req_valid && d_mem_req_ready) d_req_sent <= 1'b1;
  end

  logic i_miss_raw;

  assign i_miss_raw = !halted && !i_req_sent && !is_fence_i_x && !i_mem_ready_if_req;
  assign i_miss     = i_miss_raw;

  assign d_miss    = d_mem_req_valid && !d_mem_req_ready;
  assign miss_hold = d_miss;
  assign fe_hold   = stall || md_hold || miss_hold || i_miss;
  logic ex_hold;
  assign ex_hold = miss_hold || md_hold;

`ifndef SYNTHESIS
  logic sc_i_miss, sc_redirect, sc_upd_valid, sc_inval;
  assign sc_i_miss    = i_mem_req_valid && !i_mem_req_ready;
  assign sc_redirect  = !halted && !ex_hold
                        && (mispredict | is_fence_i_x | trap_taken | is_mret_x | lr_nh);
  assign sc_upd_valid = valid_x && ex_is_control_flow && !ex_hold;
  assign sc_inval     = is_fence_i_x && valid_x && !ex_hold;
  always_ff @(posedge clk) if (rst_n) begin
    if (sc_i_miss !== i_miss)
      $fatal(1, "SHADOW: i_miss identity broken (old=%b new=%b)", sc_i_miss, i_miss);
    if (sc_redirect !== redirect)
      $fatal(1, "SHADOW: redirect identity broken (old=%b new=%b)", sc_redirect, redirect);
    if (sc_upd_valid !== (valid_x && ex_is_control_flow && !ex_hold))
      $fatal(1, "SHADOW: upd_valid identity broken");
    if (sc_inval !== i_cache_inval)
      $fatal(1, "SHADOW: i_cache_inval identity broken");
    if (redirect && (redirect_target !== (lr_nh        ? late_target
                                        : trap_taken   ? mtvec_out
                                        : is_mret_x    ? mepc_out
                                        : is_fence_i_x ? (pc_x + 32'd4)
                                        :                repair_target)))
      $fatal(1, "SHADOW: redirect_target re-association diverged");
  end
`endif

  (* max_fanout = 40 *) logic [31:0] pc;

  logic        if_pred_taken;
  logic [31:0] if_pred_target;
  logic        if_slow_taken, if_pred_cond;
  logic        override_id;
  logic [31:0] override_target;

  logic        ex_actual_taken;
  logic [31:0] ex_actual_target;
  logic        ex_is_jump;

  branch_predictor #(
      .PREDICTOR(PREDICTOR),
      .BTB_ENTRIES(BTB_ENTRIES)
  ) u_bp (
      .clk(clk),
      .rst_n(rst_n),
      .if_pc(pc),
      .pred_taken(if_pred_taken),
      .pred_target(if_pred_target),
      .pred_slow_taken(if_slow_taken),
      .pred_cond(if_pred_cond),
      .upd_valid(upd_valid_m),
      .upd_pc(pc_m),
      .upd_target(upd_target_m),
      .upd_taken(upd_taken_m),
      .upd_is_jump(upd_is_jump_m),
      .upd_pc_next(pc_id),
      .upd_load(!(miss_hold || md_hold)),
      .if_load(!(d_miss || i_miss_raw) && !(stall || md_hold))
  );

  logic redirect_pending;
  logic redirect_pending_pc;
  logic redirect_nh;
  assign i_mem_req_valid  = !halted && !i_req_sent && !is_fence_i_x;
  assign i_mem_req_addr  = pc;
  assign i_mem_req_we    = 1'b0;
  assign i_mem_req_wdata = '0;
  assign i_mem_req_wstrb = '0;

  logic        pc_ce;
  logic [31:0] pc_next;
  logic        hold_f;
  assign hold_f  = stall || (i_miss_raw && !override_id);
  assign pc_ce   = !halted && !d_miss && !md_hold;
  assign pc_next = redirect_pending_pc ? redirect_target
                 : hold_f           ? pc
                 : override_id      ? override_target
                 :                    (if_pred_taken ? if_pred_target : (pc + 32'd4));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)     pc <= RESET_PC;
    else if (pc_ce) pc <= pc_next;
  end

`ifndef SYNTHESIS
  logic [31:0] pc_shadow;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)             pc_shadow <= RESET_PC;
    else if (halted)        pc_shadow <= pc_shadow;
    else if (miss_hold)     pc_shadow <= pc_shadow;
    else if (redirect)      pc_shadow <= redirect_target;
    else if (!fe_hold)      pc_shadow <= override_id ? override_target
                                       : (if_pred_taken ? if_pred_target : (pc_shadow + 32'd4));
    else if (!(stall || md_hold) && override_id)
                            pc_shadow <= override_target;
  end
  always_ff @(posedge clk) if (rst_n && pc !== pc_shadow)
    $fatal(1, "SHADOW: pc Shannon expansion diverged (pc=%h shadow=%h)", pc, pc_shadow);
`endif

  logic        flush_d;

  logic        pred_taken_id;
  logic [31:0] pred_target_id;
  logic        tage_taken_id, pred_cond_id;

  logic        fbub;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      flush_d <= 1'b1;
      fbub    <= 1'b0;
    end else if (redirect_pending_pc) begin
      if (!d_miss) begin
        if (!halted && !md_hold) begin
          flush_d <= 1'b1;         fbub <= 1'b0;
        end else if (!(stall || md_hold)) begin
          flush_d <= override_id;  fbub <= 1'b0;
        end
      end
    end else begin
      if (!d_miss && !(stall || md_hold)) begin
        flush_d <= i_miss_raw || override_id;
        fbub    <= i_miss_raw && !override_id;
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc_id          <= RESET_PC;
      pred_taken_id  <= 1'b0;
      pred_target_id <= 32'h0;
      tage_taken_id  <= 1'b0;
      pred_cond_id   <= 1'b0;
    end else if (!(d_miss || i_miss_raw) && !(stall || md_hold)) begin
      pc_id          <= pc;
      pred_taken_id  <= if_pred_taken;
      pred_target_id <= if_pred_target;
      tage_taken_id  <= if_slow_taken;
      pred_cond_id   <= if_pred_cond;
    end
  end

  assign override_id     = (PREDICTOR == 6) && !flush_d && pred_cond_id
                           && (tage_taken_id != pred_taken_id);
  assign override_target = tage_taken_id ? pred_target_id : (pc_id + 32'd4);
  logic pred_final_id;
  assign pred_final_id = (PREDICTOR == 6 && pred_cond_id) ? tage_taken_id : pred_taken_id;

`ifndef SYNTHESIS
  logic [31:0] pc_id_sh, pred_target_id_sh;
  logic        flush_d_sh, pred_taken_id_sh;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc_id_sh <= RESET_PC; flush_d_sh <= 1'b1;
      pred_taken_id_sh <= 1'b0; pred_target_id_sh <= 32'h0;
    end else if (miss_hold) begin
    end else if (redirect) begin
      flush_d_sh <= 1'b1; pred_taken_id_sh <= 1'b0; pred_target_id_sh <= 32'h0;
    end else if (!fe_hold) begin
      pc_id_sh <= pc; flush_d_sh <= override_id;
      pred_taken_id_sh <= if_pred_taken; pred_target_id_sh <= if_pred_target;
    end else if (!(stall || md_hold)) begin
      flush_d_sh <= 1'b1;
    end
  end
  always_ff @(posedge clk) if (rst_n &&
      (flush_d !== flush_d_sh ||
       (!flush_d && (pc_id !== pc_id_sh || pred_taken_id !== pred_taken_id_sh
                     || pred_target_id !== pred_target_id_sh))))
    $fatal(1, "SHADOW: IF/ID Shannon expansion diverged");
`endif

  logic        i_fresh_q;
  logic [31:0] instr_id_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      i_fresh_q  <= 1'b0;
      instr_id_q <= 32'h0;
    end else begin
      i_fresh_q <= !fe_hold && ((i_mem_req_valid && i_mem_req_ready) || i_req_sent);
      if (i_fresh_q) instr_id_q <= i_mem_resp_rdata;
    end
  end
  logic [31:0] instr_id;
  assign instr_id = flush_d ? NOP : (i_fresh_q ? i_mem_resp_rdata : instr_id_q); 

  logic [4:0] rs1_a_id, rs2_a_id, rd_a_id;
  logic [2:0] funct3_id;
  assign rs1_a_id  = instr_id[19:15];
  assign rs2_a_id  = instr_id[24:20];
  assign rd_a_id   = instr_id[11:7];
  assign funct3_id = instr_id[14:12];

  imm_sel_e imm_sel_id;
  alu_op_e  alu_op_id;
  logic     alu_a_pc_id, alu_b_imm_id;
  logic     reg_write_id, mem_read_id, mem_write_id;
  wb_sel_e  wb_sel_id;
  logic     is_branch_id, is_jal_id, is_jalr_id;
  logic     is_ebreak_id, is_ecall_id, illegal_id;
  logic     uses_rs1_id, uses_rs2_id;
  logic     is_muldiv_id;
  logic     is_csr_id, csr_imm_id, is_mret_id;
  logic     is_zb_id;
  zb_op_e   zb_op_id;
  logic     zalu_id, zalu_sh_id, zbm_id;
  assign zalu_id    = HAS_ZB && ((alu_op_id == ALU_SEXTB)  || (alu_op_id == ALU_SEXTH) ||
                                 (alu_op_id == ALU_SH1ADD) || (alu_op_id == ALU_SH2ADD) ||
                                 (alu_op_id == ALU_SH3ADD));
  assign zalu_sh_id = (alu_op_id == ALU_SH1ADD) || (alu_op_id == ALU_SH2ADD) || (alu_op_id == ALU_SH3ADD);
  logic [1:0] csr_op_id;
  logic       is_fp_id, fp_fmt_id, fp_rm_used_id;
  fp_unit_e   fp_unit_id;
  logic [3:0] fp_op_id;
  logic       fp_rs1_id, fp_rs2_id, fp_rs3_id, fp_c_rs2_id, fp_rd_id;

  control #(.FPU(FPU)) u_ctrl (
    .instr     (instr_id),
    .imm_sel   (imm_sel_id),
    .alu_op    (alu_op_id),
    .alu_a_pc  (alu_a_pc_id),
    .alu_b_imm (alu_b_imm_id),
    .reg_write (reg_write_id),
    .mem_read  (mem_read_id),
    .mem_write (mem_write_id),
    .wb_sel    (wb_sel_id),
    .is_branch (is_branch_id),
    .is_jal    (is_jal_id),
    .is_jalr   (is_jalr_id),
    .is_ebreak (is_ebreak_id),
    .is_ecall  (is_ecall_id),
    .illegal   (illegal_id),
    .uses_rs1  (uses_rs1_id),
    .uses_rs2  (uses_rs2_id),
    .is_muldiv (is_muldiv_id),
    .is_csr    (is_csr_id),
    .csr_op    (csr_op_id),
    .csr_imm   (csr_imm_id),
    .is_mret   (is_mret_id),
    .is_zb     (is_zb_id),
    .zb_op     (zb_op_id),
    .is_fp     (is_fp_id),
    .fp_unit   (fp_unit_id),
    .fp_op     (fp_op_id),
    .fp_fmt    (fp_fmt_id),
    .fp_rm_used(fp_rm_used_id),
    .fp_rs1    (fp_rs1_id),
    .fp_rs2    (fp_rs2_id),
    .fp_rs3    (fp_rs3_id),
    .fp_c_rs2  (fp_c_rs2_id),
    .fp_rd     (fp_rd_id)
  );

  logic [31:0] imm_id;
  imm_gen u_imm (
    .instr (instr_id),
    .sel   (imm_sel_id),
    .imm   (imm_id)
  );

  logic [31:0] wb_value;
  logic [31:0] load_data;
  logic [31:0] ld_fast, ld_alt;
  logic        ld_bsel;
  (* dont_touch = "true" *) logic [1:0] ld_lane_w, ld_hi_w, ld_up_w;
`ifndef SYNTHESIS
  logic [31:0] load_data_ref, wb_value_ref;
`endif
  logic [4:0]  rd_a_w;
  logic        reg_write_w;
  logic [31:0] rs1_d_id, rs2_d_id;

  regfile u_rf (
    .clk      (clk),
    .rs1_addr (rs1_a_id),
    .rs2_addr (rs2_a_id),
    .rd_addr  (rd_a_w),
    .rd_we    (reg_write_w && !halted),
    .rd_wdata (wb_value),
    .rs1_data (rs1_d_id),
    .rs2_data (rs2_d_id)
  );

  logic       mem_read_x;
  logic [4:0] rd_a_x;
  logic stall_load_use, stall_late, stall_ld_jalr;
  logic       is_mul_x, is_div_x;
  logic       is_zb_x;
  zb_op_e     zb_op_x;
  logic       zalu_x;
  logic       ex_alu_x;
  logic       stall_mul_use;

  assign stall_load_use = mem_read_x && !is_fpld_x && (rd_a_x != 5'd0) &&
                          ((uses_rs1_id && (rd_a_x == rs1_a_id)) ||
                          (uses_rs2_id && (rd_a_x == rs2_a_id)));

  assign stall_mul_use = (is_mul_x || is_zb_x || is_fpi_x) && (rd_a_x != 5'd0) &&
                         ((uses_rs1_id && (rd_a_x == rs1_a_id)) ||
                         (uses_rs2_id && (rd_a_x == rs2_a_id)));

  logic late_id, ldm_id;
  assign ldm_id  = ((mem_read_m && !is_fpld_m) || is_mul_m || is_fpi_m) && (rd_a_m != 5'd0);
  assign late_id = ldm_id && is_branch_id &&
                   ((uses_rs1_id && (rd_a_m == rs1_a_id)) ||
                    (uses_rs2_id && (rd_a_m == rs2_a_id)));
  assign stall_ld_jalr = ldm_id && is_jalr_id &&
                         uses_rs1_id && (rd_a_m == rs1_a_id);
  logic serial_id;
  assign serial_id = (instr_id[6:0] == OPC_SYSTEM) || (instr_id[6:0] == OPC_FENCE)
                   || illegal_id || (is_muldiv_id && funct3_id[2]) || is_fp_id;
  assign stall_late = late_x && serial_id;

  logic uses_rs1_f, uses_rs2_f, serial_f, jalr_f;
  logic uses_rs1_q, uses_rs2_q, serial_q, is_jalr_q;
  logic illegal_q, is_muldiv_q, is_fp_q;
  assign uses_rs1_f = i_mem_resp_mirror[0];
  assign uses_rs2_f = i_mem_resp_mirror[1];
  assign jalr_f     = i_mem_resp_mirror[2];
  assign serial_f   = i_mem_resp_mirror[3];
  control #(.FPU(FPU)) u_ctrl_hz_q (
    .instr(instr_id_q), .imm_sel(), .alu_op(), .alu_a_pc(), .alu_b_imm(),
    .reg_write(), .mem_read(), .mem_write(), .wb_sel(),
    .is_branch(), .is_jal(), .is_jalr(is_jalr_q),
    .is_ebreak(), .is_ecall(), .illegal(illegal_q),
    .uses_rs1(uses_rs1_q), .uses_rs2(uses_rs2_q), .is_muldiv(is_muldiv_q),
    .is_csr(), .csr_op(), .csr_imm(), .is_mret(), .is_zb(), .zb_op(),
    .is_fp(is_fp_q), .fp_unit(), .fp_op(), .fp_fmt(), .fp_rm_used(),
    .fp_rs1(), .fp_rs2(), .fp_rs3(), .fp_c_rs2(), .fp_rd()
  );
  assign serial_q = (instr_id_q[6:0] == OPC_SYSTEM) || (instr_id_q[6:0] == OPC_FENCE)
                  || illegal_q || (is_muldiv_q && instr_id_q[14]) || is_fp_q;
  logic ld_x_nz, ld_m_nz;
  assign ld_x_nz = ((mem_read_x && !is_fpld_x) || is_mul_x || is_zb_x || is_fpi_x) && (rd_a_x != 5'd0);
  assign ld_m_nz = ((mem_read_m && !is_fpld_m) || is_mul_m || is_fpi_m) && (rd_a_m != 5'd0);
  logic hz_f, hz_q;
  assign hz_f = (ld_x_nz && ((uses_rs1_f && (rd_a_x == i_mem_resp_mirror[19:15])) ||
                             (uses_rs2_f && (rd_a_x == i_mem_resp_mirror[24:20]))))
             || (ld_m_nz && jalr_f && uses_rs1_f && (rd_a_m == i_mem_resp_mirror[19:15]))
             || (late_x && serial_f);
  assign hz_q = (ld_x_nz && ((uses_rs1_q && (rd_a_x == instr_id_q[19:15])) ||
                             (uses_rs2_q && (rd_a_x == instr_id_q[24:20]))))
             || (ld_m_nz && is_jalr_q && uses_rs1_q && (rd_a_m == instr_id_q[19:15]))
             || (late_x && serial_q);
  assign stall = !flush_d && (i_fresh_q ? hz_f : hz_q);

`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n && (stall !== (stall_load_use || stall_mul_use || stall_late || stall_ld_jalr)))
    $fatal(1, "SHADOW: precomputed stall (lever 5) = %b, original = %b at pc_id=%08h",
           stall, stall_load_use || stall_mul_use || stall_late || stall_ld_jalr, pc_id);
`endif

  logic is_fence_i_id;
  assign is_fence_i_id = (instr_id[6:0] == OPC_FENCE) && (funct3_id == 3'b001);

  logic [31:0] rs1_d_x, rs2_d_x, imm_x;
  logic [31:0] instr_x;   
  logic [4:0]  rs1_a_x, rs2_a_x;
  logic [2:0]  funct3_x;
  alu_op_e     alu_op_x;
  logic        alu_a_pc_x, alu_b_imm_x;
  logic        reg_write_x, mem_write_x;
  wb_sel_e     wb_sel_x;
  logic        is_branch_x, is_jal_x, is_jalr_x;
  logic        halt_req_x;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      reg_write_x  <= 1'b0;
      mem_read_x   <= 1'b0;
      mem_write_x  <= 1'b0;
      is_branch_x  <= 1'b0;
      is_jal_x     <= 1'b0;
      is_jalr_x    <= 1'b0;
      halt_req_x   <= 1'b0;
      valid_x      <= 1'b0;
      is_mul_x     <= 1'b0;
      is_zb_x      <= 1'b0;
      is_div_x     <= 1'b0;
      is_fence_i_x <= 1'b0;
      rd_a_x       <= 5'd0;
      is_csr_x     <= 1'b0;
      is_mret_x    <= 1'b0;
      illegal_x    <= 1'b0;
      is_ecall_x   <= 1'b0;
      late_x       <= 1'b0;
      is_fp_x      <= 1'b0;
      is_fpi_x     <= 1'b0;
      is_fpld_x    <= 1'b0;
    end else if (miss_hold || md_hold) begin
    end else if (stall || redirect_nh) begin
      late_x       <= 1'b0;
      reg_write_x  <= 1'b0;
      mem_read_x   <= 1'b0;
      mem_write_x  <= 1'b0;
      is_branch_x  <= 1'b0;
      is_jal_x     <= 1'b0;
      is_jalr_x    <= 1'b0;
      halt_req_x   <= 1'b0;
      valid_x      <= 1'b0;
      is_mul_x     <= 1'b0;
      is_zb_x      <= 1'b0;
      is_div_x     <= 1'b0;
      is_fence_i_x <= 1'b0;
      rd_a_x       <= 5'd0;
      is_csr_x     <= 1'b0;
      is_mret_x    <= 1'b0;
      illegal_x    <= 1'b0;
      is_ecall_x   <= 1'b0;
      is_fp_x      <= 1'b0;
      is_fpi_x     <= 1'b0;
      is_fpld_x    <= 1'b0;
    end else begin
      rd_a_x       <= rd_a_id;
      reg_write_x  <= reg_write_id;
      mem_read_x   <= mem_read_id;
      mem_write_x  <= mem_write_id;
      is_branch_x  <= is_branch_id;
      is_jal_x     <= is_jal_id;
      is_jalr_x    <= is_jalr_id;
      halt_req_x   <= is_ebreak_id | ((is_ecall_id | illegal_id) & ~trap_enabled);
      valid_x      <= !flush_d;
      is_mul_x     <= is_muldiv_id && !funct3_id[2];
      is_zb_x      <= zbm_id;
      is_div_x     <= is_muldiv_id &&  funct3_id[2];
      is_fence_i_x <= is_fence_i_id;
      is_csr_x     <= is_csr_id;
      is_mret_x    <= is_mret_id;
      illegal_x    <= illegal_id;
      is_ecall_x   <= is_ecall_id;
      late_x       <= late_id;
      is_fp_x      <= is_fp_id;
      is_fpi_x     <= is_fp_id && reg_write_id;
      is_fpld_x    <= is_fp_id && (fp_unit_id == FPU_LOAD);
    end
  end

  logic [31:0] fwd_rs1, fwd_rs2;
  always_ff @(posedge clk) begin
    if (!(miss_hold || md_hold)) begin
      fp_rm_used_x  <= fp_rm_used_id;
      fp_unit_x     <= fp_unit_id;
      fp_op_x       <= fp_op_id;
      fp_fmt_x      <= fp_fmt_id;
      fp_rs1_x      <= fp_rs1_id;
      fp_rs2_x      <= fp_rs2_id;
      fp_rs3_x      <= fp_rs3_id;
      fp_rd_x       <= fp_rd_id;
      fp_c_rs2_x    <= fp_c_rs2_id;
      pred_taken_x  <= pred_final_id;
      pred_target_x <= pred_target_id;
      csr_op_x      <= csr_op_id;
      csr_imm_x     <= csr_imm_id;
      csr_addr_x    <= instr_id[31:20];
      pc_x        <= pc_id;
      instr_x     <= instr_id;
      rs1_d_x     <= rs1_d_id;
      rs2_d_x     <= rs2_d_id;
      imm_x       <= imm_id;
      rs1_a_x     <= rs1_a_id;
      rs2_a_x     <= rs2_a_id;
      funct3_x    <= funct3_id;
      alu_op_x    <= alu_op_id;
      alu_a_pc_x  <= alu_a_pc_id;
      alu_b_imm_x <= alu_b_imm_id;
      wb_sel_x    <= wb_sel_id;
      zb_op_x     <= zb_op_id;
      zalu_x      <= zalu_id;
      ex_alu_x    <= !((is_muldiv_id && funct3_id[2]) || (wb_sel_id == WB_CSR) ||
                       (wb_sel_id == WB_PC4) || zalu_id);
    end else if (!miss_hold) begin
      rs1_d_x     <= fwd_rs1;
      rs2_d_x     <= fwd_rs2;
      if (crack_lo) imm_x <= imm_x + 32'd4;
    end
  end

`ifndef SYNTHESIS
  logic        pred_taken_x_sh;
  logic [31:0] pred_target_x_sh;
  logic [1:0]  csr_op_x_sh;
  logic        csr_imm_x_sh;
  logic [11:0] csr_addr_x_sh;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pred_taken_x_sh <= 1'b0; pred_target_x_sh <= 32'h0;
      csr_op_x_sh <= 2'd0; csr_imm_x_sh <= 1'b0; csr_addr_x_sh <= 12'h0;
    end else if (miss_hold || md_hold) begin
    end else if (stall || redirect) begin
      pred_taken_x_sh <= 1'b0; pred_target_x_sh <= 32'h0;
      csr_op_x_sh <= 2'd0; csr_imm_x_sh <= 1'b0; csr_addr_x_sh <= 12'h0;
    end else begin
      pred_taken_x_sh <= pred_final_id; pred_target_x_sh <= pred_target_id;
      csr_op_x_sh <= csr_op_id; csr_imm_x_sh <= csr_imm_id;
      csr_addr_x_sh <= instr_id[31:20];
    end
  end
  always_ff @(posedge clk) if (rst_n && valid_x &&
      ({pred_taken_x, pred_target_x} !== {pred_taken_x_sh, pred_target_x_sh}
       || (is_csr_x && {csr_op_x, csr_imm_x, csr_addr_x} !== {csr_op_x_sh, csr_imm_x_sh, csr_addr_x_sh})))
    $fatal(1, "SHADOW: ID/EX payload (lever 4) diverged at pc=%08h", pc_x);
`endif

  (* dont_touch = "true" *) logic [31:0] result_m;
  (* dont_touch = "true" *) logic [31:0] result_w;
  logic [31:0] result_w_br;
  logic        reg_write_m;
  wb_sel_e     wb_sel_m;
  wb_sel_e     wb_sel_w;

  logic pre1_m, pre1_w, pre2_m, pre2_w;
  assign pre1_m = reg_write_x && (rd_a_x != 5'd0) && (rd_a_x == rs1_a_id) && (wb_sel_x != WB_MEM);
  assign pre1_w = reg_write_m && (rd_a_m != 5'd0) && (rd_a_m == rs1_a_id);
  assign pre2_m = reg_write_x && (rd_a_x != 5'd0) && (rd_a_x == rs2_a_id) && (wb_sel_x != WB_MEM);
  assign pre2_w = reg_write_m && (rd_a_m != 5'd0) && (rd_a_m == rs2_a_id);

  logic pre1_wl, pre1_wa, pre2_wl, pre2_wa;
  assign pre1_wl = pre1_w && (wb_sel_m == WB_MEM) && !pre1_m;
  assign pre1_wa = pre1_w && (wb_sel_m != WB_MEM);
  assign pre2_wl = pre2_w && (wb_sel_m == WB_MEM) && !pre2_m;
  assign pre2_wa = pre2_w && (wb_sel_m != WB_MEM);

  assign zbm_id = is_zb_id || (zalu_id && (pre1_wl || (zalu_sh_id && pre2_wl)));

  (* dont_touch = "true" *) logic fwd1_m_main, fwd1_wl_main, fwd1_wa_main;
  (* dont_touch = "true" *) logic fwd2_m_main, fwd2_wl_main, fwd2_wa_main;

  logic [31:0] fwd1_early, fwd2_early;
  assign fwd1_early = fwd1_m_main ? result_m : (fwd1_wa_main ? result_w : rs1_d_x);
  assign fwd2_early = fwd2_m_main ? result_m : (fwd2_wa_main ? result_w : rs2_d_x);
  assign fwd_rs1 = fwd1_wl_main ? load_data : fwd1_early;
  assign fwd_rs2 = fwd2_wl_main ? load_data : fwd2_early;

  logic [31:0] alu_a, alu_b, alu_y;
  logic [31:0] alu_a_other, alu_b_other;
  logic        op1_fast, op2_fast;
  assign op1_fast    = fwd1_wl_main && ld_bsel && !alu_a_pc_x;
  assign op2_fast    = fwd2_wl_main && ld_bsel && !alu_b_imm_x;
  assign alu_a_other = alu_a_pc_x  ? pc_x  : (fwd1_wl_main ? ld_alt : fwd1_early);
  assign alu_b_other = alu_b_imm_x ? imm_x : (fwd2_wl_main ? ld_alt : fwd2_early);
  assign alu_a = op1_fast ? ld_fast : alu_a_other;
  assign alu_b = op2_fast ? ld_fast : alu_b_other;
`ifndef SYNTHESIS
  always_ff @(posedge clk)
    if (rst_n && (alu_a !== (alu_a_pc_x ? pc_x : fwd_rs1) || alu_b !== (alu_b_imm_x ? imm_x : fwd_rs2)))
      $fatal(1, "SHADOW: lever 24 ALU operands diverged at pc=%08h", pc_x);
`endif

  alu u_alu (.op(alu_op_x), .a(alu_a), .b(alu_b), .y(alu_y));

  logic [31:0] zalu_a, zalu_sum, zalu_y;
  always_comb begin
    case (alu_op_x)
      ALU_SH1ADD: zalu_a = {fwd1_early[30:0], 1'b0};
      ALU_SH2ADD: zalu_a = {fwd1_early[29:0], 2'b0};
      default:    zalu_a = {fwd1_early[28:0], 3'b0};
    endcase
  end
  assign zalu_sum = zalu_a + fwd2_early;
  assign zalu_y   = (alu_op_x == ALU_SEXTB) ? {{24{fwd1_early[7]}},  fwd1_early[7:0]}
                  : (alu_op_x == ALU_SEXTH) ? {{16{fwd1_early[15]}}, fwd1_early[15:0]}
                  :                           zalu_sum;

  logic cmp_le, cmp_el, cmp_ee, cmp_same, x_cmp;
  branch_unit u_bu_le (.funct3(funct3_x), .rs1(load_data), .rs2(fwd2_early), .taken(cmp_le));
  branch_unit u_bu_el (.funct3(funct3_x), .rs1(fwd1_early), .rs2(load_data), .taken(cmp_el));
  branch_unit u_bu_ee (.funct3(funct3_x), .rs1(fwd1_early), .rs2(fwd2_early), .taken(cmp_ee));
  assign cmp_same = (funct3_x == 3'b000) || (funct3_x == 3'b101) || (funct3_x == 3'b111);
  assign x_cmp = fwd1_wl_main ? (fwd2_wl_main ? cmp_same : cmp_le)
                              : (fwd2_wl_main ? cmp_el : cmp_ee);

  (* dont_touch = "true" *) logic br_fwd1_m, br_fwd1_w;
  (* dont_touch = "true" *) logic br_fwd2_m, br_fwd2_w;
  (* dont_touch = "true" *) logic br_tgt1_m, br_tgt1_w;
  (* dont_touch = "true" *) logic agu_m, agu_wl, agu_wa;

  logic r1_hw, r2_hw;
  assign r1_hw = reg_write_m && (rd_a_m != 5'd0) && (rd_a_m == rs1_a_x);
  assign r2_hw = reg_write_m && (rd_a_m != 5'd0) && (rd_a_m == rs2_a_x);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fwd1_m_main <= 1'b0;  fwd1_wl_main <= 1'b0;  fwd1_wa_main <= 1'b0;
      fwd2_m_main <= 1'b0;  fwd2_wl_main <= 1'b0;  fwd2_wa_main <= 1'b0;
      br_fwd1_m   <= 1'b0;  br_fwd1_w   <= 1'b0;
      br_fwd2_m   <= 1'b0;  br_fwd2_w   <= 1'b0;
      br_tgt1_m   <= 1'b0;  br_tgt1_w   <= 1'b0;
      agu_m       <= 1'b0;  agu_wl      <= 1'b0;  agu_wa <= 1'b0;
    end else if (!(miss_hold || md_hold)) begin
      fwd1_m_main <= pre1_m;  fwd1_wl_main <= pre1_wl;  fwd1_wa_main <= pre1_wa;
      fwd2_m_main <= pre2_m;  fwd2_wl_main <= pre2_wl;  fwd2_wa_main <= pre2_wa;
      br_fwd1_m   <= pre1_m;  br_fwd1_w   <= pre1_w;
      br_fwd2_m   <= pre2_m;  br_fwd2_w   <= pre2_w;
      br_tgt1_m   <= pre1_m;  br_tgt1_w   <= pre1_w;
      agu_m       <= pre1_m;  agu_wl      <= pre1_wl;  agu_wa <= pre1_wa;
    end else if (!miss_hold) begin
      fwd1_m_main <= 1'b0;  fwd1_wl_main <= r1_hw && (wb_sel_m == WB_MEM);
                            fwd1_wa_main <= r1_hw && (wb_sel_m != WB_MEM);
      fwd2_m_main <= 1'b0;  fwd2_wl_main <= r2_hw && (wb_sel_m == WB_MEM);
                            fwd2_wa_main <= r2_hw && (wb_sel_m != WB_MEM);
      br_fwd1_m   <= 1'b0;  br_fwd1_w   <= r1_hw;
      br_fwd2_m   <= 1'b0;  br_fwd2_w   <= r2_hw;
      br_tgt1_m   <= 1'b0;  br_tgt1_w   <= r1_hw;
      agu_m       <= 1'b0;  agu_wl      <= r1_hw && (wb_sel_m == WB_MEM);
                            agu_wa      <= r1_hw && (wb_sel_m != WB_MEM);
    end
  end

  logic [31:0] br_fwd_rs1, br_fwd_rs2;
  assign br_fwd_rs1 = br_fwd1_m ? result_m : (br_fwd1_w ? result_w_br : rs1_d_x);
  assign br_fwd_rs2 = br_fwd2_m ? result_m : (br_fwd2_w ? result_w_br : rs2_d_x);
`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n && valid_x && !late_x && !halted && (
        (is_branch_x && ((!br_fwd1_m && br_fwd1_w) || (!br_fwd2_m && br_fwd2_w))) ||
        (is_jalr_x && !br_tgt1_m && br_tgt1_w)) && (result_w_br !== result_w))
    $fatal(1, "SHADOW: lever 23 - control instruction at pc=%08h reads a multiply result from WB", pc_x);
`endif

  logic br_taken;
  branch_unit u_bu (
    .funct3 (funct3_x),
    .rs1    (br_fwd_rs1),  
    .rs2    (br_fwd_rs2),
    .taken  (br_taken)
  );

  logic        md_busy, md_done, md_start;
  logic [31:0] md_result;
  logic        md_finished;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) md_finished <= 1'b0;
    else if (!(miss_hold || md_hold)) md_finished <= 1'b0; 
    else if (md_done) md_finished <= 1'b1;
  end

  assign md_start = is_div_x && !md_busy && !md_finished;
  logic fi_wait;
  assign fi_wait  = is_fence_i_x && valid_x && i_busy;
  assign md_hold  = (is_div_x && !(md_done || md_finished)) || fi_wait || fp_wait_x || crack_lo;

`ifndef SYNTHESIS
  function [31:0] div_golden(input [2:0] f, input [31:0] x, input [31:0] y);
    reg signed [31:0] sx, sy;
    begin
      sx = x;  sy = y;
      case (f[1:0])
        2'b00:   div_golden = (y == 0) ? 32'hFFFF_FFFF
                            : (x == 32'h8000_0000 && y == 32'hFFFF_FFFF) ? 32'h8000_0000
                            : $unsigned(sx / sy);
        2'b01:   div_golden = (y == 0) ? 32'hFFFF_FFFF : x / y;
        2'b10:   div_golden = (y == 0) ? x
                            : (x == 32'h8000_0000 && y == 32'hFFFF_FFFF) ? 32'h0
                            : $unsigned(sx % sy);
        default: div_golden = (y == 0) ? x : x % y;
      endcase
    end
  endfunction
  logic [31:0] dv_a, dv_b;
  logic [2:0]  dv_f;
  logic        dv_live;
  always_ff @(posedge clk) begin
    if (!rst_n) dv_live <= 1'b0;
    else begin
      if (md_start) begin
        dv_a <= fwd_rs1;  dv_b <= fwd_rs2;  dv_f <= funct3_x;  dv_live <= 1'b1;
      end
      if (md_done) begin
        if (!dv_live)
          $fatal(1, "SHADOW: divider done without a started divide at pc=%08h", pc_x);
        if (md_result !== div_golden(dv_f, dv_a, dv_b))
          $fatal(1, "SHADOW: divide = %08h, golden %08h (f3 %b, %08h, %08h) at pc=%08h",
                 md_result, div_golden(dv_f, dv_a, dv_b), dv_f, dv_a, dv_b, pc_x);
        dv_live <= 1'b0;
      end
    end
  end
`endif

`ifndef SYNTHESIS
  logic sh1_m, sh1_w, sh2_m, sh2_w;
  assign sh1_m = reg_write_m && (rd_a_m != 5'd0) && (rd_a_m == rs1_a_x) && (wb_sel_m != WB_MEM);
  assign sh1_w = reg_write_w && (rd_a_w != 5'd0) && (rd_a_w == rs1_a_x);
  assign sh2_m = reg_write_m && (rd_a_m != 5'd0) && (rd_a_m == rs2_a_x) && (wb_sel_m != WB_MEM);
  assign sh2_w = reg_write_w && (rd_a_w != 5'd0) && (rd_a_w == rs2_a_x);
  always_ff @(posedge clk) begin
    if (rst_n && valid_x && !halted && (!is_div_x || md_start)) begin
      if ({fwd1_m_main, fwd2_m_main} !== {sh1_m, sh2_m}
       || {fwd1_wl_main, fwd1_wa_main} !== {sh1_w && (wb_sel_w == WB_MEM) && !sh1_m, sh1_w && (wb_sel_w != WB_MEM)}
       || {fwd2_wl_main, fwd2_wa_main} !== {sh2_w && (wb_sel_w == WB_MEM) && !sh2_m, sh2_w && (wb_sel_w != WB_MEM)}
       || {br_fwd1_m, br_fwd1_w, br_fwd2_m, br_fwd2_w} !== {sh1_m, sh1_w, sh2_m, sh2_w}
       || {br_tgt1_m, br_tgt1_w} !== {sh1_m, sh1_w})
        $fatal(1, "SHADOW: pre-decoded forwarding select diverged at pc=%08h (m/wl/wa %b%b%b %b%b%b, EX-compare m/w %b%b %b%b)",
               pc_x, fwd1_m_main, fwd1_wl_main, fwd1_wa_main, fwd2_m_main, fwd2_wl_main, fwd2_wa_main,
               sh1_m, sh1_w, sh2_m, sh2_w);
      if (fwd_rs1 !== (sh1_m ? result_m : (sh1_w ? wb_value_ref : rs1_d_x))
       || fwd_rs2 !== (sh2_m ? result_m : (sh2_w ? wb_value_ref : rs2_d_x)))
        $fatal(1, "SHADOW: forwarded operand value diverged at pc=%08h", pc_x);
    end
  end
`endif

  muldiv #(.HAS_MUL(0)) u_md (
    .clk    (clk),
    .rst_n  (rst_n),
    .start  (md_start),
    .a      (fwd_rs1),
    .b      (fwd_rs2),
    .funct3 ({1'b1, funct3_x[1:0]}),
    .busy   (md_busy),
    .done   (md_done),
    .result (md_result)
  );

  logic [31:0] mul_result_m;
  logic [31:0] mul_prod_lo_m, mul_prod_hi_m, mul_zb_m;
  logic        mul_hi_m, mul_zbsel_m;
  mul_pipe u_mul (
    .clk    (clk),
    .load   ((is_mul_x || is_zb_x) && !(miss_hold || md_hold)),
    .funct3 (funct3_x),
    .zb     (is_zb_x),
    .zb_op  (zb_op_x),
    .a      (fwd_rs1),
    .b      (alu_b),
    .result (mul_result_m),
    .prod_lo(mul_prod_lo_m),
    .prod_hi(mul_prod_hi_m),
    .zb_res (mul_zb_m),
    .is_hi  (mul_hi_m),
    .is_zb  (mul_zbsel_m)
  );

  localparam int FLEN = (FPU > 1) ? 64 : 32;
  logic [FLEN-1:0] fp_a_x, fp_b_x, fp_c_x;
`ifndef SYNTHESIS
  logic        fpw_a_ev, fpw_b_ev;
  logic [4:0]  fpw_a_rd, fpw_b_rd;
  logic [63:0] fpw_a_val, fpw_b_val;
`endif
  logic [31:0]     fpu_int_res;
  logic [4:0]      fpu_flags;
  logic            fpu_dirty, fp_st_x;
  assign fp_st_x = is_fp_x && (fp_unit_x == FPU_STORE);

  generate if (FPU > 0) begin : g_fpu
    logic [FLEN-1:0] rf1, rf2, rf3;
    logic [4:0]      ra3_id;
    assign ra3_id = instr_id[31:27];
    logic            pa_we, pb_we, pb_box, pb_hi;
    logic [4:0]      pa_rd;
    logic [FLEN-1:0] pa_data;
    assign pb_we  = valid_w && is_fpld_w && !miss_hold && !halted;
    assign pb_box = (funct3_w == 3'b010);
    assign pb_hi  = (FLEN == 64) && (funct3_w == 3'b011) && !uop_lo_w;
    fp_regfile #(.FLEN(FLEN)) u_frf (
        .clk(clk), .rst_n(rst_n),
        .ra1(rs1_a_id), .ra2(rs2_a_id), .ra3(ra3_id),
        .rd1(rf1), .rd2(rf2), .rd3(rf3),
        .a_we(pa_we), .a_addr(pa_rd), .a_data(pa_data),
        .b_we(pb_we), .b_addr(rd_a_w), .b_hi(pb_hi), .b_box(pb_box), .b_data(load_data));

    function automatic logic [FLEN-1:0] cap(input logic [FLEN-1:0] v, input logic [4:0] n);
      logic [63:0] w;
      w = {{(64-FLEN){1'b1}}, v};
      if (pa_we && (pa_rd == n)) w[FLEN-1:0] = pa_data;
      if (pb_we && (rd_a_w == n)) begin
        if (pb_hi) w[63:32] = load_data;
        else begin
          w[31:0] = load_data;
          if (FLEN == 64 && pb_box) w[63:32] = 32'hFFFF_FFFF;
        end
      end
      return w[FLEN-1:0];
    endfunction
    logic pb_we_nm;
    assign pb_we_nm = valid_w && is_fpld_w && !halted;
    function automatic logic [FLEN-1:0] capx(input logic [FLEN-1:0] v, input logic [4:0] n,
                                             input logic use_b);
      logic [63:0] w;
      w = {{(64-FLEN){1'b1}}, v};
      if (pa_we && (pa_rd == n)) w[FLEN-1:0] = pa_data;
      if (use_b && pb_we_nm && (rd_a_w == n)) begin
        if (pb_hi) w[63:32] = load_data;
        else begin
          w[31:0] = load_data;
          if (FLEN == 64 && pb_box) w[63:32] = 32'hFFFF_FFFF;
        end
      end
      return w[FLEN-1:0];
    endfunction

`ifndef SYNTHESIS
    logic [FLEN-1:0] fsh [0:31];
    initial for (int i = 0; i < 32; i++) fsh[i] = '0;
    always_ff @(posedge clk) begin
      if (pa_we) fsh[pa_rd]  <= pa_data;
      if (pb_we) fsh[rd_a_w] <= cap(fsh[rd_a_w], rd_a_w);
    end
    always_ff @(posedge clk) if (rst_n) begin
      if (rf1 !== fsh[rs1_a_id] || rf2 !== fsh[rs2_a_id] || rf3 !== fsh[ra3_id])
        $fatal(1, "SHADOW: FP register file read differs from its shadow (f%0d/f%0d/f%0d)",
               rs1_a_id, rs2_a_id, ra3_id);
    end
    assign fpw_a_ev  = pa_we;
    assign fpw_a_rd  = pa_rd;
    assign fpw_a_val = 64'(pa_data);
    assign fpw_b_ev  = pb_we && !uop_lo_w;
    assign fpw_b_rd  = rd_a_w;
    assign fpw_b_val = 64'(cap(fsh[rd_a_w], rd_a_w));
`endif

    logic is_fpd_x;
    assign is_fpd_x = (FLEN == 64) && is_fp_x && fp_fmt_x && (is_fpld_x || fp_st_x);
    assign crack_lo = valid_x && is_fpd_x && !crack_q && !fp_ill_x && !fp_wait_x;
    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) crack_q <= 1'b0;
      else if (!miss_hold) begin
        if (crack_lo)      crack_q <= 1'b1;
        else if (!md_hold) crack_q <= 1'b0;
      end
    end
    logic [4:0] rs3_a_x, c_a_x;
    assign rs3_a_x = instr_x[31:27];
    assign c_a_x   = fp_c_rs2_x ? rs2_a_x : rs3_a_x;
    logic [FLEN-1:0] adv_b;
    (* keep = "true" *) logic [FLEN-1:0] nx_a, nx_b, nx_c;
    always_comb begin
      adv_b = capx(rf2, rs2_a_id, 1'b1);
      nx_a  = md_hold ? capx(fp_a_x, rs1_a_x, 1'b1) : capx(rf1, rs1_a_id, 1'b1);
      nx_b  = md_hold ? capx(fp_b_x, rs2_a_x, 1'b1) : adv_b;
      nx_c  = md_hold ? capx(fp_c_x, c_a_x, 1'b1)
                      : (fp_c_rs2_id ? adv_b : capx(rf3, ra3_id, 1'b1));
    end
    always_ff @(posedge clk) begin
      fp_a_x <= miss_hold ? capx(fp_a_x, rs1_a_x, 1'b0) : nx_a;
      fp_b_x <= miss_hold ? capx(fp_b_x, rs2_a_x, 1'b0) : nx_b;
      fp_c_x <= miss_hold ? capx(fp_c_x, c_a_x, 1'b0)   : nx_c;
    end
`ifndef SYNTHESIS
    logic [FLEN-1:0] ref_a, ref_b, ref_c;
    always_ff @(posedge clk) begin
      if (miss_hold || md_hold) begin
        ref_a <= cap(fp_a_x, rs1_a_x);
        ref_b <= cap(fp_b_x, rs2_a_x);
        ref_c <= cap(fp_c_x, c_a_x);
      end else begin
        ref_a <= cap(rf1, rs1_a_id);
        ref_b <= cap(rf2, rs2_a_id);
        ref_c <= fp_c_rs2_id ? cap(rf2, rs2_a_id) : cap(rf3, ra3_id);
      end
    end
    logic ref_v = 1'b0;
    always_ff @(posedge clk) ref_v <= rst_n;
    always_ff @(posedge clk) if (rst_n && ref_v && ({fp_a_x, fp_b_x, fp_c_x} !== {ref_a, ref_b, ref_c}))
      $fatal(1, "SHADOW: levers 29/30 FP operand capture differs from the original formula");
`endif

    logic [31:0] busy;
    logic        slot_busy, fpu_empty, fpu_iss_nm, ld_iss_nm;
    logic [2:0]  rm_x;
    assign rm_x    = (funct3_x == 3'b111) ? frm_eff : funct3_x;
    logic trap_fp;
    assign trap_fp = sync_trap_nh | (irq_nh & !(valid_x && !late_x && pred_taken_x));
    assign fpu_iss_nm = valid_x && is_fp_x && !is_fpld_x && !fp_st_x
                        && !md_hold && !trap_fp && !lr && !halted;
    assign ld_iss_nm  = valid_x && is_fpld_x
                        && !md_hold && !trap_fp && !lr && !halted;
`ifndef SYNTHESIS
    always_ff @(posedge clk) if (rst_n && (
          ((fpu_iss_nm && !miss_hold) !== (valid_x && is_fp_x && !is_fpld_x && !fp_st_x
                                           && !(miss_hold || md_hold) && !trap_taken && !lr && !halted))
       || ((ld_iss_nm && !miss_hold)  !== (valid_x && is_fpld_x
                                           && !(miss_hold || md_hold) && !trap_taken && !lr && !halted))))
      $fatal(1, "SHADOW: lever 29 FP issue differs from the original formula at pc=%08h", pc_x);
`endif
    fpu_top #(.FLEN(FLEN)) u_fpu (
        .clk(clk), .rst_n(rst_n), .hold(miss_hold),
        .issue(fpu_iss_nm), .unit(fp_unit_x), .op(fp_op_x), .fmt(fp_fmt_x), .rm(rm_x),
        .a(fp_a_x), .b(fp_b_x), .c(fp_c_x), .x(fwd_rs1), .rd(rd_a_x), .rd_fp(fp_rd_x),
        .chk_unit(fp_unit_x), .chk_fmt(fp_fmt_x), .chk_rd_fp(fp_rd_x),
        .slot_busy(slot_busy), .busy(busy), .empty(fpu_empty),
        .ld_issue(ld_iss_nm), .ld_rd(rd_a_x), .ld_done(pb_we_nm && !uop_lo_w), .ld_done_rd(rd_a_w),
        .wb_we(pa_we), .wb_rd(pa_rd), .wb_data(pa_data),
        .int_res(fpu_int_res), .flags(fpu_flags), .dirty(fpu_dirty));

    assign fp_wait_x = valid_x && (
                         (is_fp_x && ((fp_rs1_x && busy[rs1_a_x]) || (fp_rs2_x && busy[rs2_a_x]) ||
                                      (fp_rs3_x && busy[c_a_x])   || (fp_rd_x  && busy[rd_a_x])  ||
                                      slot_busy))
                      || (is_csr_x && !fpu_empty));
  end else begin : g_no_fpu
    assign fp_a_x      = '0;
    assign fp_b_x      = '0;
    assign fp_c_x      = '0;
    assign fpu_int_res = 32'h0;
    assign fpu_flags   = 5'd0;
    assign fpu_dirty   = 1'b0;
    assign fp_wait_x   = 1'b0;
    assign crack_lo    = 1'b0;
    assign crack_q     = 1'b0;
`ifndef SYNTHESIS
    assign fpw_a_ev  = 1'b0;  assign fpw_a_rd = 5'd0;  assign fpw_a_val = 64'h0;
    assign fpw_b_ev  = 1'b0;  assign fpw_b_rd = 5'd0;  assign fpw_b_val = 64'h0;
`endif
  end endgenerate

  logic [31:0] ex_result, ex_other;
  assign ex_other  = is_div_x             ? md_result
                   : (wb_sel_x == WB_CSR) ? csr_rdata
                   : (wb_sel_x == WB_PC4) ? (pc_x + 32'd4)
                   :                        zalu_y;
  assign ex_result = ex_alu_x ? alu_y : ex_other;

`ifndef SYNTHESIS
  logic dv_started;
  always_ff @(posedge clk) begin
    if (!rst_n) dv_started <= 1'b0;
    else begin
      if (md_start) dv_started <= 1'b1;
      if (is_div_x && !(miss_hold || md_hold)) begin
        if (valid_x && !halted && !trap_taken
            && (!dv_started || ex_result !== div_golden(dv_f, dv_a, dv_b)))
          $fatal(1, "SHADOW: divide left EX %s at pc=%08h (result %08h)",
                 dv_started ? "with a wrong value" : "unstarted", pc_x, ex_result);
        dv_started <= 1'b0;
      end
    end
  end
`endif

  logic [31:0] tsum_m, tsum_w, tsum_r, tsum_pc;
  assign tsum_m  = result_m + imm_x;
  assign tsum_w  = result_w_br + imm_x;
  assign tsum_r  = rs1_d_x  + imm_x;
  assign tsum_pc = pc_x     + imm_x;

  logic [31:0] jalr_sum;
  assign jalr_sum = br_tgt1_m ? tsum_m : (br_tgt1_w ? tsum_w : tsum_r);

  logic [11:0] pa_fast, pa_alt;
  assign pa_fast = ld_fast[11:0] + imm_x[11:0];
  assign pa_alt  = ld_alt[11:0]  + imm_x[11:0];
  assign d_mem_pre_addr = (agu_wl && ld_bsel) ? pa_fast
                        : agu_wl ? pa_alt
                        : agu_m  ? tsum_m[11:0]
                        : agu_wa ? tsum_w[11:0]
                        :          tsum_r[11:0];
  assign d_mem_pre_load = !miss_hold && (!md_hold || crack_lo);

  assign ex_is_control_flow = is_branch_x | is_jal_x | is_jalr_x;
  assign ex_actual_taken    = (is_branch_x && br_taken) | is_jal_x | is_jalr_x;
  assign ex_actual_target   = is_jalr_x ? {jalr_sum[31:1], 1'b0} : tsum_pc;
  assign ex_is_jump         = is_jal_x | is_jalr_x;

  logic tmm_m, tmm_w, tmm_r, tmm_pc, target_mismatch;
  logic eq_m, eq_w, eq_r, eq_pc;
  sum_eq #(.IGNORE_LSB(1)) u_seq_m  (.a(result_m), .b(imm_x), .p(pred_target_x), .eq(eq_m));
  sum_eq #(.IGNORE_LSB(1)) u_seq_w  (.a(result_w_br), .b(imm_x), .p(pred_target_x), .eq(eq_w));
  sum_eq #(.IGNORE_LSB(1)) u_seq_r  (.a(rs1_d_x),  .b(imm_x), .p(pred_target_x), .eq(eq_r));
  sum_eq #(.IGNORE_LSB(0)) u_seq_pc (.a(pc_x),     .b(imm_x), .p(pred_target_x), .eq(eq_pc));
  assign tmm_m  = !eq_m;
  assign tmm_w  = !eq_w;
  assign tmm_r  = !eq_r;
  assign tmm_pc = !eq_pc;
`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n && valid_x &&
      ({tmm_m, tmm_w, tmm_r, tmm_pc} !==
       {(pred_target_x != {tsum_m[31:1], 1'b0}), (pred_target_x != {tsum_w[31:1], 1'b0}),
        (pred_target_x != {tsum_r[31:1], 1'b0}), (pred_target_x != tsum_pc)}))
    $fatal(1, "SHADOW: sum-addressed target compare (lever 10b) diverged at pc=%08h", pc_x);
`endif
  assign target_mismatch = is_jalr_x ? (br_tgt1_m ? tmm_m : (br_tgt1_w ? tmm_w : tmm_r))
                                     : tmm_pc;

  always_comb begin
      mispredict = 1'b0;
      if (valid_x && !late_x) begin
          if (ex_is_control_flow) begin
              if (ex_actual_taken) begin
                  if (!pred_taken_x || target_mismatch)
                      mispredict = 1'b1;
              end else begin
                  if (pred_taken_x)
                      mispredict = 1'b1;
              end
          end else if (pred_taken_x) begin
              mispredict = 1'b1;
          end
      end
  end

  assign irq_take = irq_ready && valid_x && !ex_hold && !mispredict
                    && trap_enabled && !late_m;

  assign fp_ill_x = is_fp_x && (fs_off || (fp_rm_used_x && (funct3_x == 3'b111) && (frm_eff > 3'd4)));

  logic sync_trap;
  assign sync_trap = trap_enabled && valid_x && !ex_hold
                     && (illegal_x || fp_ill_x || csr_illegal || is_ecall_x);

  assign trap_taken = !halted && (sync_trap || irq_take);

  logic mp_t, mp_n;
  always_comb begin
    mp_t = 1'b0;
    mp_n = 1'b0;
    if (valid_x && !late_x) begin
      if (ex_is_control_flow) begin
        mp_t = !pred_taken_x || target_mismatch;
        mp_n = (is_jal_x || is_jalr_x) ? (!pred_taken_x || target_mismatch)
                                       : pred_taken_x;
      end else begin
        mp_t = pred_taken_x;
        mp_n = pred_taken_x;
      end
    end
  end
  logic rp_rest;
  assign rp_rest = is_fence_i_x | is_mret_x | lr_nh
                 | (!halted && (sync_trap || (irq_ready && valid_x && !ex_hold && trap_enabled && !late_m)));
  (* keep = "true" *) logic rp_t, rp_n;
  assign rp_t = mp_t | rp_rest;
  assign rp_n = mp_n | rp_rest;
  assign redirect_pending = br_taken ? rp_t : rp_n;

`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n) begin
    if (redirect_pending !== (mispredict | is_fence_i_x | trap_taken | is_mret_x | lr_nh))
      $fatal(1, "SHADOW: redirect_pending (lever 10) diverged at pc=%08h", pc_x);
  end
`endif

  logic rp_rest_pc;
  assign sync_trap_nh = trap_enabled && valid_x
                        && (illegal_x || fp_ill_x || is_ecall_x || (is_csr_x && csr_bad));
  assign irq_nh       = irq_ready && valid_x && trap_enabled && !late_m;
  assign rp_rest_pc   = is_fence_i_x | is_mret_x | sync_trap_nh | irq_nh | lr_nh;
  (* keep = "true" *) logic rp_t_pc, rp_n_pc;
  assign rp_t_pc = mp_t | rp_rest_pc;
  assign rp_n_pc = mp_n | rp_rest_pc;
  assign redirect_pending_pc = br_taken ? rp_t_pc : rp_n_pc;
  assign trap_taken_pc = sync_trap_nh | (irq_nh & !mispredict);

  assign redirect_nh = !halted && redirect_pending_pc;
`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n && !ex_hold && (redirect_nh !== redirect))
    $fatal(1, "SHADOW: redirect_nh (lever 22) diverged at pc=%08h", pc_x);
`endif

`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n && pc_ce) begin
    if (redirect_pending_pc !== redirect_pending)
      $fatal(1, "SHADOW: pc redirect select (lever 19) diverged at pc=%08h", pc_x);
    if (trap_taken_pc !== trap_taken)
      $fatal(1, "SHADOW: pc trap select (lever 19) diverged at pc=%08h", pc_x);
  end
`endif

  logic [31:0] trap_cause;
  always_comb begin
    if (irq_take)                        trap_cause = CAUSE_IRQ_EXT_M;
    else if (illegal_x || fp_ill_x || csr_illegal) trap_cause = CAUSE_ILLEGAL;
    else                                 trap_cause = CAUSE_ECALL_M;
  end

  csr_unit #(.FPU(FPU)) u_csr (
    .clk(clk), .rst_n(rst_n),
    .fp_flags    (fpu_flags),
    .fp_dirty    (fpu_dirty),
    .frm_eff     (frm_eff),
    .fs_off      (fs_off),
    .csr_valid   (valid_x && is_csr_x && !ex_hold && !irq_take),
    .csr_addr    (csr_addr_x),
    .csr_addr_next(instr_id[31:20]),
    .csr_addr_load(!(miss_hold || md_hold)),
    .csr_op      (csr_op_x),
    .csr_writes  (csr_op_x == 2'd1 || rs1_a_x != 5'd0),
    .csr_wdata   (csr_imm_x ? {27'b0, rs1_a_x} : fwd_rs1),
    .csr_rdata   (csr_rdata),
    .csr_illegal (csr_illegal),
    .csr_bad     (csr_bad),
    .trap_req    (trap_taken),
    .trap_pc     (pc_x),
    .trap_cause  (trap_cause),
    .trap_instr  (instr_x),
    .mret_req    (!halted && valid_x && is_mret_x && !ex_hold && !irq_take),
    .mtvec_out   (mtvec_out),
    .mepc_out    (mepc_out),
    .irq_ext     (irq_ext),
    .irq_ready   (irq_ready),
    .trap_enabled(trap_enabled),
    .instret_inc (valid_x && !ex_hold && !halted && !trap_taken && !lr),
    .cycle_inc   (!halted)
  );

  assign repair_target = ex_actual_taken ? ex_actual_target : (pc_x + 32'd4);

  assign redirect        = !halted && !ex_hold && redirect_pending;
  logic [31:0] early_target;
  logic        use_early;
  assign early_target = lr_nh         ? late_target
                      : trap_taken_pc ? mtvec_out
                      : is_mret_x  ? mepc_out
                      :              (pc_x + 32'd4);
  assign use_early    = lr_nh | trap_taken_pc | is_mret_x | is_fence_i_x;
  assign redirect_target = use_early ? early_target : repair_target;

  assign i_cache_inval = is_fence_i_x && valid_x && !(d_miss || md_hold);

  logic [31:0] rs2_d_m;
  logic [31:0] instr_m;
  logic [2:0]  funct3_m;
  logic        halt_req_m, valid_m;
  logic [31:0] m_tgt_q, pred_target_m;
  logic        m_cmp_q, pred_taken_m, is_branch_m, is_jal_m, is_jalr_m;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      reg_write_m <= 1'b0;
      mem_read_m  <= 1'b0;
      mem_write_m <= 1'b0;
      halt_req_m  <= 1'b0;
      valid_m     <= 1'b0;
      is_mul_m    <= 1'b0;
      rd_a_m      <= 5'd0;
      late_m      <= 1'b0;
      is_fpi_m    <= 1'b0;
      is_fpld_m   <= 1'b0;
      uop_lo_m    <= 1'b0;
    end else if (miss_hold) begin
    end else if (md_hold && !crack_lo) begin
      uop_lo_m    <= 1'b0;
      reg_write_m <= 1'b0;
      mem_read_m  <= 1'b0;
      mem_write_m <= 1'b0;
      halt_req_m  <= 1'b0;
      valid_m     <= 1'b0;
      is_mul_m    <= 1'b0;
      rd_a_m      <= 5'd0;
      late_m      <= 1'b0;
      is_fpi_m    <= 1'b0;
      is_fpld_m   <= 1'b0;
    end else begin
      rd_a_m      <= rd_a_x;
      reg_write_m <= reg_write_x && !halted && !trap_taken && !lr;
      mem_read_m  <= mem_read_x  && !trap_taken && !lr;
      mem_write_m <= mem_write_x && !halted && !trap_taken && !lr;
      halt_req_m  <= (halt_req_x || (fp_ill_x && !trap_enabled)) && !lr;
      valid_m     <= valid_x && !trap_taken && !lr;
      is_mul_m    <= is_mul_x || is_zb_x;
      late_m      <= late_x && valid_x && !trap_taken && !lr;
      is_fpi_m    <= is_fpi_x;
      is_fpld_m   <= is_fpld_x;
      uop_lo_m    <= crack_lo;
    end
  end

  always_ff @(posedge clk) begin
    if (!miss_hold && (!md_hold || crack_lo)) begin
      result_m    <= ex_result;
      rs2_d_m     <= fp_st_x ? (crack_q ? fp_b_x[FLEN-1:FLEN-32] : fp_b_x[31:0]) : fwd_rs2;
      funct3_m    <= funct3_x;
      wb_sel_m    <= wb_sel_x;
      pc_m        <= pc_x;
      instr_m     <= instr_x;
      m_cmp_q       <= x_cmp;
      m_tgt_q       <= ex_actual_target;
      pred_taken_m  <= pred_taken_x;
      pred_target_m <= pred_target_x;
      is_branch_m   <= is_branch_x;
      is_jal_m      <= is_jal_x;
      is_jalr_m     <= is_jalr_x;
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk)
    if (rst_n && !halted && (mem_read_x || mem_write_x) && !miss_hold && (!md_hold || crack_lo)
        && d_mem_pre_addr !== ex_result[11:0])
      $fatal(1, "SHADOW: D$ pre-read address %03h != EX address %03h at pc=%08h",
             d_mem_pre_addr, ex_result[11:0], pc_x);
`endif

  logic        m_cf, m_taken, m_tmm, m_mp;
  logic [31:0] m_target;
  assign m_cf = is_branch_m | is_jal_m | is_jalr_m;
  assign m_taken  = (is_branch_m && m_cmp_q) | is_jal_m | is_jalr_m;
  assign m_target = is_jalr_m ? {m_tgt_q[31:1], 1'b0} : m_tgt_q;
  assign m_tmm    = (pred_target_m != m_target);
  always_comb begin
    if (m_cf) m_mp = m_taken ? (!pred_taken_m || m_tmm) : pred_taken_m;
    else      m_mp = pred_taken_m;
  end

  assign lr_nh       = late_m && m_mp;
  assign lr          = lr_nh && !halted;
  assign late_target = m_taken ? m_target : (pc_m + 32'd4);

  assign upd_valid_m   = valid_m && m_cf && !halted;
  assign upd_taken_m   = m_taken;
  assign upd_target_m  = m_target;
  assign upd_is_jump_m = is_jal_m | is_jalr_m;

`ifndef SYNTHESIS
  logic        sh_mp_m, sh_taken_m;
  logic [31:0] sh_target_m;
  always_ff @(posedge clk) if (!miss_hold && !md_hold) begin
    sh_mp_m     <= mispredict;
    sh_taken_m  <= ex_actual_taken;
    sh_target_m <= ex_actual_target;
  end
  always_ff @(posedge clk) if (rst_n && valid_m && !late_m && !miss_hold && !halted) begin
    if (m_mp !== sh_mp_m
        || (m_cf && (m_taken !== sh_taken_m || (m_taken && m_target !== sh_target_m))))
      $fatal(1, "SHADOW: MEM re-derived branch verdict (mp %b taken %b tgt %08h) != EX's (%b %b %08h) at pc=%08h",
             m_mp, m_taken, m_target, sh_mp_m, sh_taken_m, sh_target_m, pc_m);
  end
  function automatic logic br_golden(input logic [2:0] f3, input logic [31:0] a, input logic [31:0] b);
    case (f3)
      3'b000:  br_golden = (a == b);
      3'b001:  br_golden = (a != b);
      3'b100:  br_golden = ($signed(a) <  $signed(b));
      3'b101:  br_golden = ($signed(a) >= $signed(b));
      3'b110:  br_golden = (a <  b);
      default: br_golden = (a >= b);
    endcase
  endfunction
  logic [31:0] sh_rs1_m, sh_imm_m;
  always_ff @(posedge clk) if (!miss_hold && !md_hold) begin
    sh_rs1_m <= fwd_rs1;
    sh_imm_m <= imm_x;
  end
  always_ff @(posedge clk) if (rst_n && valid_m && m_cf && !halted) begin
    if (is_branch_m && (m_cmp_q !== br_golden(funct3_m, sh_rs1_m, rs2_d_m)))
      $fatal(1, "SHADOW: lever 21 registered compare diverged at pc=%08h", pc_m);
    if (m_target !== (is_jalr_m ? ((sh_rs1_m + sh_imm_m) & 32'hFFFF_FFFE) : (pc_m + sh_imm_m)))
      $fatal(1, "SHADOW: lever 21 registered target diverged at pc=%08h", pc_m);
  end
  always_ff @(posedge clk) if (rst_n && !halted && late_m && valid_x
                               && (is_csr_x || is_mret_x || is_fence_i_x || illegal_x
                                   || is_ecall_x || halt_req_x || is_div_x || trap_taken
                                   || is_fp_x))
    $fatal(1, "SHADOW: serial instruction or trap at pc=%08h behind the late branch at pc=%08h",
           pc_x, pc_m);
  always_ff @(posedge clk) if (rst_n && valid_m && m_cf && (d_mem_req_valid || d_miss))
    $fatal(1, "SHADOW: control instruction at pc=%08h in MEM with a D$ request", pc_m);
  always_ff @(posedge clk) if (rst_n && late_x && valid_x && mispredict)
    $fatal(1, "SHADOW: late branch at pc=%08h resolved in EX", pc_x);
`endif

  assign d_mem_req_valid = (mem_read_m || mem_write_m) && !halted && !d_req_sent;
  assign d_mem_req_addr  = result_m;
  assign d_mem_req_we    = mem_write_m;

  always_comb begin
    d_mem_req_wstrb = 4'b0000;
    d_mem_req_wdata = rs2_d_m;
    if (mem_write_m && !halted) begin
      case (funct3_m)
        3'b000: begin d_mem_req_wstrb = 4'b0001 << result_m[1:0]; d_mem_req_wdata = {4{rs2_d_m[7:0]}};  end
        3'b001: begin d_mem_req_wstrb = result_m[1] ? 4'b1100 : 4'b0011; d_mem_req_wdata = {2{rs2_d_m[15:0]}}; end
        default:begin d_mem_req_wstrb = 4'b1111;                  d_mem_req_wdata = rs2_d_m;            end
      endcase
    end
  end

  logic [31:0] pc_w;
  logic [31:0] instr_w;
  logic [2:0]  funct3_w;
  logic        halt_req_w, valid_w;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      reg_write_w <= 1'b0;
      halt_req_w  <= 1'b0;
      valid_w     <= 1'b0;
      rd_a_w      <= 5'd0;
      is_fpld_w   <= 1'b0;
      uop_lo_w    <= 1'b0;
    end else if (miss_hold) begin
    end else begin
      rd_a_w      <= rd_a_m;
      reg_write_w <= reg_write_m && !halted;
      halt_req_w  <= halt_req_m;
      valid_w     <= valid_m;
      is_fpld_w   <= is_fpld_m;
      uop_lo_w    <= uop_lo_m;
    end
  end

  logic        rw_hi, rw_lo;
  logic [31:0] rw_rest, result_w_d;
  assign rw_hi      = is_mul_m && !mul_zbsel_m &&  mul_hi_m;
  assign rw_lo      = is_mul_m && !mul_zbsel_m && !mul_hi_m;
  assign rw_rest    = is_mul_m ? mul_zb_m : (is_fpi_m ? fpu_int_res : result_m);
  assign result_w_d = rw_hi ? mul_prod_hi_m : (rw_lo ? mul_prod_lo_m : rw_rest);
`ifndef SYNTHESIS
  always_ff @(posedge clk)
    if (rst_n && (result_w_d !== (is_mul_m ? mul_result_m : (is_fpi_m ? fpu_int_res : result_m))))
      $fatal(1, "SHADOW: lever 26 result_w %08h, the old formula %08h at pc=%08h",
             result_w_d, is_mul_m ? mul_result_m : result_m, pc_m);
`endif

  always_ff @(posedge clk) begin
    if (!miss_hold) begin
      result_w    <= result_w_d;
      result_w_br <= result_m;
      ld_lane_w   <= funct3_m[1] ? 2'd0 : (funct3_m[0] ? {result_m[1], 1'b0} : result_m[1:0]);
      ld_hi_w     <= funct3_m[1] ? 2'd0 : (funct3_m[0] ? {1'b0, result_m[1]}
                                                     : (funct3_m[2] ? 2'd3 : 2'd2));
      ld_up_w     <= funct3_m[1] ? 2'd0 : (funct3_m[2] ? 2'd3 : (funct3_m[0] ? 2'd1 : 2'd2));
      funct3_w    <= funct3_m;
      wb_sel_w    <= wb_sel_m;
      pc_w        <= pc_m;
      instr_w     <= instr_m;
    end
  end

`ifndef SYNTHESIS
  function [31:0] mul_golden(input [2:0] f3, input [31:0] a, input [31:0] b);
    reg [63:0] p;
    begin
      case (f3)
        3'b000:  p = a * b;
        3'b001:  p = $signed({{32{a[31]}}, a}) * $signed({{32{b[31]}}, b});
        3'b010:  p = $signed({{32{a[31]}}, a}) * $signed({32'b0, b});
        default: p = {32'b0, a} * {32'b0, b};
      endcase
      mul_golden = (f3 == 3'b000) ? p[31:0] : p[63:32];
    end
  endfunction
  function [31:0] zb_golden(input zb_op_e op, input [31:0] a, input [31:0] b);
    integer k;
    reg [31:0] r;
    begin
      r = 32'h0;
      case (op)
        ZB_CLZ:  begin r = 32; for (k = 31; k >= 0; k = k - 1) if (a[k] && r == 32) r = 31 - k; end
        ZB_CTZ:  begin r = 32; for (k = 0; k < 32; k = k + 1) if (a[k] && r == 32) r = k; end
        ZB_CPOP: begin for (k = 0; k < 32; k = k + 1) r = r + a[k]; end
        ZB_MIN:  r = ($signed(a) <= $signed(b)) ? a : b;
        ZB_MINU: r = (a <= b) ? a : b;
        ZB_MAX:  r = ($signed(a) >= $signed(b)) ? a : b;
        ZB_MAXU: r = (a >= b) ? a : b;
        ZB_ROL:  r = (a << b[4:0]) | ((b[4:0] == 0) ? 32'h0 : (a >> (32 - b[4:0])));
        ZB_ROR:  r = (a >> b[4:0]) | ((b[4:0] == 0) ? 32'h0 : (a << (32 - b[4:0])));
        ZB_ORCB: for (k = 0; k < 4; k = k + 1) r[8*k +: 8] = (a[8*k +: 8] != 0) ? 8'hFF : 8'h00;
        ZB_REV8: for (k = 0; k < 4; k = k + 1) r[8*k +: 8] = a[8*(3-k) +: 8];
        ZB_ANDN: r = a & ~b;
        ZB_ORN:  r = a | ~b;
        ZB_XNOR: r = ~(a ^ b);
        ZB_SH1ADD: r = a * 2 + b;
        ZB_SH2ADD: r = a * 4 + b;
        ZB_SH3ADD: r = a * 8 + b;
        ZB_SEXTB:  r = $signed(a[7:0]);
        ZB_SEXTH:  r = $signed(a[15:0]);
        default: r = 32'hDEAD_BEEF;
      endcase
      zb_golden = r;
    end
  endfunction
  logic [31:0] mul_exp_m, mul_exp_w;
  logic        mul_chk_m, mul_chk_w;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      mul_chk_m <= 1'b0; mul_chk_w <= 1'b0;
    end else if (!miss_hold) begin
      if (md_hold) mul_chk_m <= 1'b0;
      else begin
        mul_chk_m <= (is_mul_x || is_zb_x) && valid_x && !trap_taken && !halted;
        mul_exp_m <= is_zb_x ? zb_golden(zb_op_x, fwd_rs1, alu_b)
                             : mul_golden(funct3_x, fwd_rs1, fwd_rs2);
      end
      mul_chk_w <= mul_chk_m;
      mul_exp_w <= mul_exp_m;
    end
  end
  always_ff @(posedge clk)
    if (rst_n && mul_chk_w && !halted && (result_w !== mul_exp_w))
      $fatal(1, "SHADOW: pipelined multiply / Zbb-in-MEM = %08h, golden %08h at pc=%08h",
             result_w, mul_exp_w, pc_w);
  logic zsh_x;
  assign zsh_x = (zb_op_x == ZB_SH1ADD) || (zb_op_x == ZB_SH2ADD) || (zb_op_x == ZB_SH3ADD);
  always_ff @(posedge clk) begin
    if (rst_n && valid_x && !halted) begin
      if (zalu_x && (is_zb_x !== (fwd1_wl_main || (zsh_x && fwd2_wl_main))))
        $fatal(1, "SHADOW: early-Zb routing wrong at pc=%08h (in MEM unit %b, WB-load operand %b%b)",
               pc_x, is_zb_x, fwd1_wl_main, fwd2_wl_main);
      if (zalu_x && !is_zb_x && (zalu_y !== zb_golden(zb_op_x, fwd_rs1, fwd_rs2)))
        $fatal(1, "SHADOW: early-Zb = %08h, golden %08h at pc=%08h",
               zalu_y, zb_golden(zb_op_x, fwd_rs1, fwd_rs2), pc_x);
      if (ex_result !== (is_div_x ? md_result : (wb_sel_x == WB_CSR) ? csr_rdata
                         : (wb_sel_x == WB_PC4) ? (pc_x + 32'd4) : zalu_x ? zalu_y : alu_y))
        $fatal(1, "SHADOW: ex_result select (ex_alu_x) diverged at pc=%08h", pc_x);
    end
  end
  logic sh_use1_x, sh_use2_x;
  control #(.FPU(FPU)) u_ctrl_sh_x (
    .instr(instr_x), .imm_sel(), .alu_op(), .alu_a_pc(), .alu_b_imm(),
    .reg_write(), .mem_read(), .mem_write(), .wb_sel(),
    .is_branch(), .is_jal(), .is_jalr(), .is_ebreak(), .is_ecall(), .illegal(),
    .uses_rs1(sh_use1_x), .uses_rs2(sh_use2_x), .is_muldiv(),
    .is_csr(), .csr_op(), .csr_imm(), .is_mret(), .is_zb(), .zb_op(),
    .is_fp(), .fp_unit(), .fp_op(), .fp_fmt(), .fp_rm_used(),
    .fp_rs1(), .fp_rs2(), .fp_rs3(), .fp_c_rs2(), .fp_rd()
  );
  always_ff @(posedge clk)
    if (rst_n && valid_x && !halted && !(miss_hold || md_hold) && is_mul_m && reg_write_m
        && (rd_a_m != 5'd0)
        && ((sh_use1_x && (rs1_a_x == rd_a_m)) || (sh_use2_x && (rs2_a_x == rd_a_m))))
      $fatal(1, "SHADOW: pc=%08h in EX reads x%0d from the multiply still in MEM",
             pc_x, rd_a_m);
`endif

  logic [31:0] dmem_rdata;
`ifndef SYNTHESIS
  logic [31:0] shifted;
  logic [7:0]  load_byte;
  logic [15:0] load_half;
`endif

  logic        d_fresh_q;
  logic [31:0] ld_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      d_fresh_q <= 1'b0;
      ld_q      <= 32'h0;
    end else begin
      d_fresh_q <= !miss_hold &&
                   ((d_mem_req_valid && d_mem_req_ready) || d_req_sent);
      if (d_fresh_q) ld_q <= d_mem_resp_rdata;
    end
  end
  assign dmem_rdata = d_fresh_q ? d_mem_resp_rdata : ld_q;

  function automatic logic [31:0] ld_align(input logic [31:0] w, input logic [1:0] lane,
                                           input logic [1:0] hi, input logic [1:0] up);
    logic [7:0] b;
    logic       sb, sh;
    case (lane)
      2'd0:    begin b = w[7:0];   sb = w[7];  end
      2'd1:    begin b = w[15:8];  sb = w[15]; end
      2'd2:    begin b = w[23:16]; sb = w[23]; end
      default: begin b = w[31:24]; sb = w[31]; end
    endcase
    sh = lane[1] ? w[31] : w[15];
    ld_align[7:0] = b;
    case (hi)
      2'd0:    ld_align[15:8] = w[15:8];
      2'd1:    ld_align[15:8] = w[31:24];
      2'd2:    ld_align[15:8] = {8{sb}};
      default: ld_align[15:8] = 8'h00;
    endcase
    case (up)
      2'd0:    ld_align[31:16] = w[31:16];
      2'd1:    ld_align[31:16] = {16{sh}};
      2'd2:    ld_align[31:16] = {16{sb}};
      default: ld_align[31:16] = 16'h0000;
    endcase
  endfunction

  assign ld_bsel   = d_fresh_q && d_mem_resp_from_bram;
  assign ld_fast   = ld_align(d_mem_resp_bram, ld_lane_w, ld_hi_w, ld_up_w);
  assign ld_alt    = ld_align(d_fresh_q ? d_mem_resp_uc : ld_q, ld_lane_w, ld_hi_w, ld_up_w);
  assign load_data = ld_bsel ? ld_fast : ld_alt;

  assign wb_value = (wb_sel_w == WB_MEM) ? load_data : result_w;

`ifndef SYNTHESIS
  always_comb begin
    shifted   = dmem_rdata >> {result_w[1:0], 3'b000};
    load_byte = shifted[7:0];
    load_half = result_w[1] ? dmem_rdata[31:16] : dmem_rdata[15:0];
    case (funct3_w)
      3'b000:  load_data_ref = {{24{load_byte[7]}},  load_byte};
      3'b001:  load_data_ref = {{16{load_half[15]}}, load_half};
      3'b010:  load_data_ref = dmem_rdata;
      3'b100:  load_data_ref = {24'h0, load_byte};
      3'b101:  load_data_ref = {16'h0, load_half};
      default: load_data_ref = dmem_rdata;
    endcase
  end
  assign wb_value_ref = (wb_sel_w == WB_MEM) ? load_data_ref : result_w;
  always_ff @(posedge clk)
    if (rst_n && (wb_sel_w == WB_MEM) && (load_data !== load_data_ref))
      $fatal(1, "SHADOW: lever 24 load data %08h, the old formula %08h (f3 %b, addr %b) at pc=%08h",
             load_data, load_data_ref, funct3_w, result_w[1:0], pc_w);
`endif

`ifndef SYNTHESIS
  logic        sb_acc_q, sb_adv_q;
  logic        exp_m_v, exp_w_v;
  logic [31:0] exp_m, exp_w;
  logic        resp_in_wb, resp_in_mem;
  assign resp_in_wb  = sb_acc_q &&  sb_adv_q;
  assign resp_in_mem = sb_acc_q && !sb_adv_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sb_acc_q <= 1'b0; sb_adv_q <= 1'b0;
      exp_m_v <= 1'b0; exp_w_v <= 1'b0; exp_m <= 32'h0; exp_w <= 32'h0;
    end else begin
      sb_acc_q <= d_mem_req_valid && d_mem_req_ready && mem_read_m;
      sb_adv_q <= !miss_hold;
      if (valid_w && (wb_sel_w == WB_MEM) && !miss_hold && !halted) begin
        if (!(resp_in_wb || exp_w_v))
          $fatal(1, "LOAD SCOREBOARD: load retiring at pc=%08h with no D$ response", pc_w);
        else if (dmem_rdata !== (resp_in_wb ? d_mem_resp_rdata : exp_w))
          $fatal(1, "LOAD SCOREBOARD: load at pc=%08h retired word %08h, the D$ returned %08h",
                 pc_w, dmem_rdata, resp_in_wb ? d_mem_resp_rdata : exp_w);
      end
      if (!miss_hold) begin
        exp_w_v <= resp_in_mem || exp_m_v;
        exp_w   <= resp_in_mem ? d_mem_resp_rdata : exp_m;
        exp_m_v <= 1'b0;
      end else begin
        if (resp_in_wb)  begin exp_w_v <= 1'b1; exp_w <= d_mem_resp_rdata; end
        if (resp_in_mem) begin exp_m_v <= 1'b1; exp_m <= d_mem_resp_rdata; end
      end
    end
  end
`endif

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                       halted <= 1'b0;
    else if (halt_req_w && valid_w)   halted <= 1'b1;
  end

  logic [31:0] dbg_overrides;
  logic [31:0] dbg_late_br, dbg_late_mp;
  logic [31:0] dbg_stall_fetch;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      dbg_cycles  <= 32'h0;
      dbg_instret <= 32'h0;
      dbg_stall_cache  <= 32'h0;
      dbg_stall_hazard <= 32'h0;
      dbg_stall_muldiv <= 32'h0;
      dbg_flushes      <= 32'h0;
      dbg_br_lookups        <= 32'h0;
      dbg_br_predict_taken  <= 32'h0;
      dbg_br_mispredicts    <= 32'h0;
      dbg_btb_target_misses <= 32'h0;
      dbg_traps             <= 32'h0;
      dbg_overrides         <= 32'h0;
      dbg_late_br           <= 32'h0;
      dbg_late_mp           <= 32'h0;
      dbg_stall_fetch       <= 32'h0;
    end else if (!halted) begin
      dbg_cycles <= dbg_cycles + 32'd1;

      if (valid_w && !miss_hold && !uop_lo_w) dbg_instret <= dbg_instret + 32'd1;
      if (redirect)              dbg_flushes <= dbg_flushes + (lr ? 32'd3 : 32'd2);
      if (valid_m && late_m && !miss_hold) dbg_late_br <= dbg_late_br + 32'd1;
      if (lr)                    dbg_late_mp <= dbg_late_mp + 32'd1;
      if (trap_taken)            dbg_traps   <= dbg_traps   + 32'd1;
      if (override_id && pc_ce && !redirect_pending && !stall)
                                 dbg_overrides <= dbg_overrides + 32'd1;

      if (miss_hold)             dbg_stall_cache  <= dbg_stall_cache  + 32'd1;
      else if (fi_wait)          dbg_stall_fetch  <= dbg_stall_fetch  + 32'd1;
      else if (md_hold)          dbg_stall_muldiv <= dbg_stall_muldiv + 32'd1;
      else if (stall && !redirect) dbg_stall_hazard <= dbg_stall_hazard + 32'd1;
      else if (flush_d && fbub && !redirect) dbg_stall_fetch <= dbg_stall_fetch + 32'd1;

      if (!miss_hold && valid_m) begin
          if (m_cf) begin
              dbg_br_lookups <= dbg_br_lookups + 32'd1;
              if (pred_taken_m) dbg_br_predict_taken <= dbg_br_predict_taken + 32'd1;
              if (m_mp) begin
                  dbg_br_mispredicts <= dbg_br_mispredicts + 32'd1;
                  if (m_taken && pred_taken_m && (pred_target_m != m_target))
                      dbg_btb_target_misses <= dbg_btb_target_misses + 32'd1;
              end
          end else if (pred_taken_m) begin
              dbg_br_mispredicts <= dbg_br_mispredicts + 32'd1;
          end
      end
    end
  end

endmodule
