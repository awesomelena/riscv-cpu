`timescale 1ns/1ps

module tb_isa #(parameter bit WB = 0, parameter int POL = 0, parameter int PRED = 0,
                parameter int SETS = 32, parameter int WAYS = 4,
                parameter int MEM_KB = 64,    // >64 only for big programs (GB port)
                parameter int ISETS = 32, parameter int IWAYS = 1,   // I$ study
                parameter int PF = 0,    // D$ stream buffer (soc_top PREFETCH)
                parameter int BTB = 64,  // BTB entries (board: 256)
                parameter int FPU = 0);  

  localparam logic [31:0] TOHOST_ADDR = 32'h8000_8000;
  localparam int          TIMEOUT_CYCLES = 2_000_000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic halted;

  soc_top #(.PROGRAM_HEX(""), .DCACHE_WB(WB), .CACHE_POLICY(POL),
            .DCACHE_SETS(SETS), .DCACHE_WAYS(WAYS), .PREDICTOR(PRED), .BTB_ENTRIES(BTB),
            .MEM_KB(MEM_KB), .ICACHE_SETS(ISETS), .ICACHE_WAYS(IWAYS),
            .PREFETCH(PF), .FPU(FPU)) u_soc (
    .clk    (clk),
    .rst_n  (rst_n),
    .irq_ext(1'b0),
    .btn(4'b0), .sw(2'b0),
    .halted (halted)
  );

  always #5 clk = ~clk;

  string hexfile;
  string tracefile, ftracefile;
  integer tf = 0, ff = 0;

  initial begin
    if ($value$plusargs("trace=%s", tracefile))
      tf = $fopen(tracefile, "w");
    if ($value$plusargs("ftrace=%s", ftracefile))
      ff = $fopen(ftracefile, "w");
  end

  always @(posedge clk) if (ff != 0 && rst_n && !halted) begin
    if (u_soc.u_core.fpw_a_ev) $fdisplay(ff, "f%0d %016h", u_soc.u_core.fpw_a_rd, u_soc.u_core.fpw_a_val);
    if (u_soc.u_core.fpw_b_ev) $fdisplay(ff, "f%0d %016h", u_soc.u_core.fpw_b_rd, u_soc.u_core.fpw_b_val);
  end

  always @(posedge clk) begin
    if (tf != 0 && rst_n && !halted && u_soc.u_core.valid_w && !u_soc.u_core.miss_hold
        && !u_soc.u_core.uop_lo_w) begin
      if (u_soc.u_core.reg_write_w && (u_soc.u_core.rd_a_w != 5'd0))
        $fdisplay(tf, "%08h %08h x%0d %08h",
                  u_soc.u_core.pc_w, u_soc.u_core.instr_w,
                  u_soc.u_core.rd_a_w, u_soc.u_core.wb_value);
      else
        $fdisplay(tf, "%08h %08h",
                  u_soc.u_core.pc_w, u_soc.u_core.instr_w);
    end
  end

  always @(posedge clk) if (rst_n && !halted && u_soc.u_core.valid_w && !u_soc.u_core.miss_hold
                            && (u_soc.u_core.instr_w !== u_soc.u_mem.mem[u_soc.u_core.pc_w[2 +: $clog2(MEM_KB*256)]]))
    $fatal(1, "I$ GOLDEN: pc=%08h retired %08h, memory holds %08h", u_soc.u_core.pc_w,
           u_soc.u_core.instr_w, u_soc.u_mem.mem[u_soc.u_core.pc_w[2 +: $clog2(MEM_KB*256)]]);

  initial begin
    if (!$value$plusargs("hex=%s", hexfile)) begin
      $display("ERROR: no +hex=<file> given");
      $finish;
    end
    #1; 
    $readmemh(hexfile, u_soc.u_mem.mem);
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
  end

  logic tohost_wr;
  assign tohost_wr = rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready
                  && u_soc.mem_req_we && (u_soc.mem_req_addr == TOHOST_ADDR);
  always @(posedge clk) begin
    if (tohost_wr && (u_soc.mem_req_wdata[1:0] == 2'b10))
      $write("%c", u_soc.mem_req_wdata[15:8]);
  end

  integer hz_lu = 0, hz_lb = 0, hz_other = 0, md_mul = 0, md_div = 0, hz_mu = 0;
  always @(posedge clk) if (rst_n && !u_soc.u_core.halted) begin
    if (u_soc.u_core.miss_hold) begin
    end else if (u_soc.u_core.fi_wait) begin   // decoupled fetch: a FENCE.I waiting for the I$ (FE)
    end else if (u_soc.u_core.md_hold) begin
      if (u_soc.u_core.funct3_x[2]) md_div = md_div + 1;
      else                          md_mul = md_mul + 1;
    end else if (u_soc.u_core.stall && !u_soc.u_core.redirect) begin 
      if (u_soc.u_core.stall_load_use)     hz_lu = hz_lu + 1;
      else if (u_soc.u_core.stall_mul_use) hz_mu = hz_mu + 1;
      else if (u_soc.u_core.stall_late || u_soc.u_core.stall_ld_jalr) hz_lb = hz_lb + 1;
      else                                 hz_other = hz_other + 1;
    end
  end

  integer df_adv = 0, df_rd = 0, df_lr = 0, df_trap = 0, df_mret = 0;
  integer df_fiw = 0, df_md = 0, df_dm = 0, df_uc = 0;
  always @(posedge clk) if (rst_n && !u_soc.u_core.halted) begin
    if (u_soc.u_core.i_miss && !u_soc.u_core.miss_hold && !u_soc.u_core.md_hold
        && !u_soc.u_core.stall && !u_soc.u_core.redirect && !u_soc.u_core.flush_d)
      df_adv = df_adv + 1;
    if (u_soc.u_core.redirect && (u_soc.i_busy || u_soc.u_core.i_miss)) begin
      df_rd = df_rd + 1;
      if (u_soc.u_core.lr)                             df_lr   = df_lr + 1;
      else if (u_soc.u_core.trap_taken)                df_trap = df_trap + 1;
      else if (u_soc.u_core.is_mret_x)                 df_mret = df_mret + 1;
    end
    if (u_soc.u_core.fi_wait)                          df_fiw = df_fiw + 1;
    if (u_soc.u_core.md_done && u_soc.u_core.i_miss)   df_md  = df_md + 1;
    if (u_soc.u_core.d_miss && u_soc.u_core.i_miss)    df_dm  = df_dm + 1;
    if (u_soc.u_icache.uc_drop)                        df_uc  = df_uc + 1;
  end

  always @(posedge clk) begin
    if (tohost_wr && (u_soc.mem_req_wdata[1:0] != 2'b10)) begin
      if (u_soc.mem_req_wdata == 32'd1) begin
        $display("RESULT: PASS");
        $display("traffic: mem_rd_words=%0d mem_wr_words=%0d writebacks=%0d",
                 u_soc.mem_rd_words, u_soc.mem_wr_words, u_soc.dcache_writebacks);
        $display("D$: hits=%0d misses=%0d", u_soc.dcache_hits, u_soc.dcache_misses);
        $display("CSV,cycles,instret,stall_cache,stall_hazard,stall_muldiv,flushes,icache_hits,icache_misses,dcache_hits,dcache_misses,mem_rd_words,mem_wr_words,writebacks,br_lookups,br_predict_taken,br_mispredicts,btb_target_misses,overlap_miss_cycles");
        $display("CSV,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                 u_soc.u_core.dbg_cycles,
                 u_soc.u_core.dbg_instret,
                 u_soc.u_core.dbg_stall_cache,
                 u_soc.u_core.dbg_stall_hazard,
                 u_soc.u_core.dbg_stall_muldiv,
                 u_soc.u_core.dbg_flushes,
                 u_soc.icache_hits,
                 u_soc.icache_misses,
                 u_soc.dcache_hits,
                 u_soc.dcache_misses,
                 u_soc.mem_rd_words,
                 u_soc.mem_wr_words,
                 u_soc.dcache_writebacks,
                 u_soc.u_core.dbg_br_lookups,
                 u_soc.u_core.dbg_br_predict_taken,
                 u_soc.u_core.dbg_br_mispredicts,
                 u_soc.u_core.dbg_btb_target_misses,
                 u_soc.overlap_miss_cycles);
        if (PRED == 6) $display("OVR,%0d", u_soc.u_core.dbg_overrides);
        if (PF > 0) $display("SB,%0d,%0d,%0d,%0d", u_soc.sb_hits, u_soc.sb_hit_wait_cycles,
                             u_soc.sb_pf_issued, u_soc.sb_pf_unused);
        $display("HZ,%0d,%0d,%0d,%0d,%0d,%0d", hz_lu, hz_lb, hz_other, md_mul, md_div, hz_mu);
        $display("LATE,%0d,%0d", u_soc.u_core.dbg_late_br, u_soc.u_core.dbg_late_mp);
        $display("FE,%0d", u_soc.u_core.dbg_stall_fetch);
        $display("DF,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d", df_adv, df_rd, df_lr, df_trap,
                 df_mret, df_fiw, df_md, df_dm, df_uc);
      end else
        $display("RESULT: FAIL (sub-test %0d)", u_soc.mem_req_wdata >> 1);
      begin : drain
        integer k;
        logic [31:0] st_pc;
        st_pc = u_soc.u_core.pc_m;
        for (k = 0; k < 4000 && !(u_soc.u_core.valid_w && !u_soc.u_core.miss_hold
                                  && u_soc.u_core.pc_w == st_pc); k = k + 1)
          @(posedge clk);
        repeat (2) @(posedge clk);
      end
      if (tf != 0) $fclose(tf);
      $finish;
    end
    if (rst_n && halted) begin
      $display("RESULT: FAIL (core halted at pc=%08h, illegal instruction?)",
               u_soc.u_core.pc);
      $finish;
    end
  end

  integer timeout_cycles;
  initial begin
    if (!$value$plusargs("timeout=%d", timeout_cycles))
      timeout_cycles = TIMEOUT_CYCLES;
    repeat (timeout_cycles) @(posedge clk);
    $display("RESULT: FAIL (timeout - core stuck? last pc=%08h)",
             u_soc.u_core.pc);
    $finish;
  end

endmodule
