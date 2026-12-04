`timescale 1ns/1ps

module soc_top #(
  parameter PROGRAM_HEX = "program.hex",
  parameter bit DCACHE_WB = 0,
  parameter int CACHE_POLICY = 0,
  parameter int DCACHE_SETS = 32,
  parameter int DCACHE_WAYS = 4,
  parameter int PREDICTOR = 0,
  parameter int BTB_ENTRIES = 64,
  parameter int FPU = 0,
  parameter int    MEM_LATENCY = 30,
  parameter int    MEM_KB = 64,
  parameter int    ICACHE_SETS = 32,
  parameter int    ICACHE_WAYS = 1,
  parameter bit    DCACHE_PREREAD = 1,
  parameter int    PREFETCH = 0,
  parameter int    IRQ_DEBOUNCE = 100_000
)(
  input  logic clk,
  input  logic rst_n,
  input  logic irq_ext,
  input  logic [3:0]  btn,
  input  logic [1:0]  sw,
  output logic        uart_txd,
  output logic [3:0]  led,
  output logic        char_we,
  output logic [11:0] char_waddr,
  output logic [7:0]  char_wdata,
  output logic [23:0] fg_rgb,
  output logic [23:0] bg_rgb,
  output logic halted
);

  logic        i_req_valid, i_req_ready, i_req_we;
  logic        i_req_ready_if_valid;
  logic [31:0] i_req_addr, i_req_wdata;
  logic [3:0]  i_req_wstrb;
  logic        i_resp_valid;
  logic [31:0] i_resp_rdata;
  logic [31:0] i_resp_mirror;
  logic        i_cache_inval;

  logic        d_req_valid, d_req_ready, d_req_we;
  logic [31:0] d_req_addr, d_req_wdata;
  logic [3:0]  d_req_wstrb;
  logic        d_resp_valid;
  logic [31:0] d_resp_rdata;
  logic [31:0] d_resp_bram, d_resp_uc;
  logic        d_resp_from_bram;
  logic [11:0] d_pre_addr;
  logic        d_pre_load;

  logic        im_valid, im_ready, im_we, im_rvalid;
  logic [31:0] im_addr, im_wdata, im_rdata;
  logic [3:0]  im_wstrb;
  logic [7:0]  im_len;
  logic        dm_valid, dm_ready, dm_we, dm_rvalid;
  logic [31:0] dm_addr, dm_wdata, dm_rdata;
  logic [3:0]  dm_wstrb;
  logic [7:0]  dm_len;

  logic        dc_valid, dc_ready, dc_we, dc_rvalid;
  logic [31:0] dc_addr, dc_wdata, dc_rdata;
  logic [3:0]  dc_wstrb;
  logic [7:0]  dc_len;
  logic        mmio_ready, mmio_resp_valid;
  logic [31:0] mmio_rdata;
  logic        irq_from_ctrl;

  logic        mem_req_valid, mem_req_ready, mem_req_we, mem_resp_valid;
  logic [31:0] mem_req_addr, mem_req_wdata, mem_resp_rdata;
  logic [3:0]  mem_req_wstrb;
  logic [7:0]  mem_req_len;

  logic        da_valid, da_ready, da_we, da_rvalid;
  logic [31:0] da_addr, da_wdata, da_rdata;
  logic [3:0]  da_wstrb;
  logic [7:0]  da_len;
  logic        d_refill_ready;
  logic        d_wb_owed;
  logic [31:0] sb_hits, sb_hit_wait_cycles, sb_pf_issued, sb_pf_unused;

  logic i_stat_hit, i_stat_miss;
  logic d_stat_hit, d_stat_miss, d_stat_wb;
  logic i_busy, d_busy;

  logic [31:0] icache_hits, icache_misses;
  logic [31:0] dcache_hits, dcache_misses;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      icache_hits   <= 32'h0;
      icache_misses <= 32'h0;
      dcache_hits   <= 32'h0;
      dcache_misses <= 32'h0;
    end else begin
      if (i_stat_hit)  icache_hits   <= icache_hits + 32'd1;
      if (i_stat_miss) icache_misses <= icache_misses + 32'd1;
      if (d_stat_hit)  dcache_hits   <= dcache_hits + 32'd1;
      if (d_stat_miss) dcache_misses <= dcache_misses + 32'd1;
    end
  end

  core_pl #(.PREDICTOR(PREDICTOR), .BTB_ENTRIES(BTB_ENTRIES), .FPU(FPU)) u_core (
    .clk(clk), .rst_n(rst_n),
    .i_mem_req_valid(i_req_valid), .i_mem_req_ready(i_req_ready),
    .i_mem_ready_if_req(i_req_ready_if_valid),
    .i_mem_req_addr(i_req_addr),   .i_mem_req_we(i_req_we),
    .i_mem_req_wdata(i_req_wdata), .i_mem_req_wstrb(i_req_wstrb),
    .i_mem_resp_valid(i_resp_valid), .i_mem_resp_rdata(i_resp_rdata),
    .i_mem_resp_mirror(i_resp_mirror),
    .d_mem_req_valid(d_req_valid), .d_mem_req_ready(d_req_ready),
    .d_mem_req_addr(d_req_addr),   .d_mem_req_we(d_req_we),
    .d_mem_req_wdata(d_req_wdata), .d_mem_req_wstrb(d_req_wstrb),
    .d_mem_resp_valid(d_resp_valid), .d_mem_resp_rdata(d_resp_rdata),
    .d_mem_resp_bram(d_resp_bram), .d_mem_resp_uc(d_resp_uc),
    .d_mem_resp_from_bram(d_resp_from_bram),
    .d_mem_pre_addr(d_pre_addr),   .d_mem_pre_load(d_pre_load),
    .i_cache_inval(i_cache_inval), .i_busy(i_busy),
    .halted(halted), .dbg_cycles(), .dbg_instret(),
    .dbg_stall_cache(), .dbg_stall_hazard(), .dbg_stall_muldiv(), .dbg_flushes(),
    .dbg_br_lookups(), .dbg_br_predict_taken(), .dbg_br_mispredicts(), .dbg_btb_target_misses(),
    .irq_ext(irq_ext | irq_from_ctrl), .dbg_traps()
  );

  localparam int MEM_LOG2 = $clog2(MEM_KB * 1024);

  cache #(.SETS(ICACHE_SETS), .WAYS(ICACHE_WAYS), .LINE_BYTES(32), .I_CACHE(1),
          .CACHEABLE_LOG2(MEM_LOG2), .HZ_MIRROR(1), .FPU(FPU)) u_icache (
    .clk(clk), .rst_n(rst_n),
    .cpu_req_valid(i_req_valid), .cpu_req_ready(i_req_ready),
    .cpu_req_ready_if_valid(i_req_ready_if_valid),
    .cpu_req_addr(i_req_addr),   .cpu_req_we(i_req_we),
    .cpu_req_wdata(i_req_wdata), .cpu_req_wstrb(i_req_wstrb),
    .cpu_resp_valid(i_resp_valid), .cpu_resp_rdata(i_resp_rdata),
    .cpu_resp_mirror(i_resp_mirror),
    .cpu_resp_bram(), .cpu_resp_uc(), .cpu_resp_from_bram(),
    .invalidate(i_cache_inval),
    .cpu_pre_addr(12'h000), .cpu_pre_load(1'b0),
    .mem_req_valid(im_valid), .mem_req_ready(im_ready),
    .mem_req_addr(im_addr),   .mem_req_we(im_we),
    .mem_req_wdata(im_wdata), .mem_req_wstrb(im_wstrb),
    .mem_req_len(im_len),
    .mem_resp_valid(im_rvalid), .mem_resp_rdata(im_rdata),
    .stat_hit(i_stat_hit), .stat_miss(i_stat_miss), .stat_writeback(), .busy(i_busy),
    .refill_ready(), .wb_owed()
  );

  cache #(.SETS(DCACHE_SETS), .WAYS(DCACHE_WAYS), .LINE_BYTES(32), .I_CACHE(0), .WRITE_BACK(DCACHE_WB), .POLICY(CACHE_POLICY),
          .CACHEABLE_LOG2(MEM_LOG2), .PREREAD(DCACHE_PREREAD)) u_dcache (
    .clk(clk), .rst_n(rst_n),
    .cpu_req_valid(d_req_valid), .cpu_req_ready(d_req_ready),
    .cpu_req_addr(d_req_addr),   .cpu_req_we(d_req_we),
    .cpu_req_wdata(d_req_wdata), .cpu_req_wstrb(d_req_wstrb),
    .cpu_resp_valid(d_resp_valid), .cpu_resp_rdata(d_resp_rdata), .cpu_req_ready_if_valid(),
    .cpu_resp_mirror(),
    .cpu_resp_bram(d_resp_bram), .cpu_resp_uc(d_resp_uc), .cpu_resp_from_bram(d_resp_from_bram),
    .invalidate(1'b0),
    .cpu_pre_addr(d_pre_addr), .cpu_pre_load(d_pre_load),
    .mem_req_valid(dc_valid), .mem_req_ready(dc_ready),
    .mem_req_addr(dc_addr),   .mem_req_we(dc_we),
    .mem_req_wdata(dc_wdata), .mem_req_wstrb(dc_wstrb),
    .mem_req_len(dc_len),
    .mem_resp_valid(dc_rvalid), .mem_resp_rdata(dc_rdata),
    .stat_hit(d_stat_hit), .stat_miss(d_stat_miss), .stat_writeback(d_stat_wb), .busy(d_busy),
    .refill_ready(d_refill_ready), .wb_owed(d_wb_owed)
  );

  logic dc_is_mmio;
  assign dc_is_mmio = (dc_addr[31:16] == 16'h4000) && !dc_addr[15];

  assign dm_valid  = dc_valid && !dc_is_mmio;
  assign dm_addr   = dc_addr;
  assign dm_we     = dc_we;
  assign dm_wdata  = dc_wdata;
  assign dm_wstrb  = dc_wstrb;
  assign dm_len    = dc_len;
  assign dc_ready  = dc_is_mmio ? mmio_ready : dm_ready;
  assign dc_rvalid = dm_rvalid | mmio_resp_valid;
  assign dc_rdata  = mmio_resp_valid ? mmio_rdata : dm_rdata;

  mmio_block #(.IRQ_DEBOUNCE(IRQ_DEBOUNCE)) u_mmio (
    .clk(clk), .rst_n(rst_n),
    .req_valid (dc_valid && dc_is_mmio),
    .req_ready (mmio_ready),
    .req_we    (dc_we),
    .req_addr  (dc_addr),
    .req_wdata (dc_wdata),
    .req_wstrb (dc_wstrb),
    .resp_valid(mmio_resp_valid),
    .resp_rdata(mmio_rdata),
    .btn(btn), .sw(sw),
    .uart_txd(uart_txd), .led(led),
    .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata),
    .fg_rgb(fg_rgb), .bg_rgb(bg_rgb),
    .irq_ext(irq_from_ctrl)
  );

  generate
    if (PREFETCH > 0) begin : g_pf
      stream_buffer #(.MODE(PREFETCH), .LINE_BYTES(32)) u_sb (
        .clk(clk), .rst_n(rst_n),
        .up_req_valid(dm_valid), .up_req_ready(dm_ready),
        .up_req_addr(dm_addr),   .up_req_we(dm_we),
        .up_req_wdata(dm_wdata), .up_req_wstrb(dm_wstrb), .up_req_len(dm_len),
        .up_resp_valid(dm_rvalid), .up_resp_rdata(dm_rdata),
        .up_refill_ready(d_refill_ready),
        .dn_req_valid(da_valid), .dn_req_ready(da_ready),
        .dn_req_addr(da_addr),   .dn_req_we(da_we),
        .dn_req_wdata(da_wdata), .dn_req_wstrb(da_wstrb), .dn_req_len(da_len),
        .dn_resp_valid(da_rvalid), .dn_resp_rdata(da_rdata),
        .dbg_hits(sb_hits), .dbg_hit_wait_cycles(sb_hit_wait_cycles),
        .dbg_pf_issued(sb_pf_issued), .dbg_pf_unused(sb_pf_unused)
      );
`ifndef SYNTHESIS
      always_ff @(posedge clk) begin
        if (rst_n && u_sb.sb_rvalid_q &&
            (u_sb.sb_rdata_q !== u_mem.mem[u_sb.sv_addr_q[2 +: $clog2(MEM_KB*256)]]))
          $fatal(1, "stream_buffer: served %h for %h, memory holds %h", u_sb.sb_rdata_q,
                 u_sb.sv_addr_q, u_mem.mem[u_sb.sv_addr_q[2 +: $clog2(MEM_KB*256)]]);
      end
`endif
    end else begin : g_nopf
      assign da_valid  = dm_valid;
      assign da_addr   = dm_addr;
      assign da_we     = dm_we;
      assign da_wdata  = dm_wdata;
      assign da_wstrb  = dm_wstrb;
      assign da_len    = dm_len;
      assign dm_ready  = da_ready;
      assign dm_rvalid = da_rvalid;
      assign dm_rdata  = da_rdata;
      assign sb_hits = '0; assign sb_hit_wait_cycles = '0;
      assign sb_pf_issued = '0; assign sb_pf_unused = '0;
    end
  endgenerate

  mem_arbiter u_arb (
    .clk(clk), .rst_n(rst_n),
    .i_req_valid(im_valid), .i_req_ready(im_ready),
    .i_req_addr(im_addr),   .i_req_we(im_we),
    .i_req_wdata(im_wdata), .i_req_wstrb(im_wstrb), .i_req_len(im_len),
    .i_resp_valid(im_rvalid), .i_resp_rdata(im_rdata),
    .d_req_valid(da_valid), .d_req_ready(da_ready), .d_pair(d_wb_owed),
    .d_req_addr(da_addr),   .d_req_we(da_we),
    .d_req_wdata(da_wdata), .d_req_wstrb(da_wstrb), .d_req_len(da_len),
    .d_resp_valid(da_rvalid), .d_resp_rdata(da_rdata),
    .mem_req_valid(mem_req_valid), .mem_req_ready(mem_req_ready),
    .mem_req_addr(mem_req_addr),   .mem_req_we(mem_req_we),
    .mem_req_wdata(mem_req_wdata), .mem_req_wstrb(mem_req_wstrb),
    .mem_req_len(mem_req_len),
    .mem_resp_valid(mem_resp_valid), .mem_resp_rdata(mem_resp_rdata),
    .dbg_i_starve_cycles(), .dbg_both_outstanding()
  );

  backing_mem #(.SIZE_KB(MEM_KB), .LATENCY(MEM_LATENCY),
                .INIT_FILE(PROGRAM_HEX)) u_mem (
    .clk(clk), .rst_n(rst_n),
    .req_valid(mem_req_valid), .req_ready(mem_req_ready),
    .req_addr(mem_req_addr),   .req_we(mem_req_we),
    .req_wdata(mem_req_wdata), .req_wstrb(mem_req_wstrb),
    .req_len(mem_req_len),
    .resp_valid(mem_resp_valid), .resp_rdata(mem_resp_rdata)
  );

  logic [31:0] dcache_writebacks, overlap_miss_cycles;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      dcache_writebacks <= '0;
      overlap_miss_cycles <= '0;
    end else begin
      if (d_stat_wb) dcache_writebacks <= dcache_writebacks + 32'd1;
      if (i_busy && d_busy) overlap_miss_cycles <= overlap_miss_cycles + 32'd1;
    end
  end

`ifndef SYNTHESIS
  logic [31:0] mem_rd_words, mem_wr_words;
  logic        tr_we    [0:1];
  logic [7:0]  tr_beats [0:1];
  logic        tr_head, tr_tail;
  logic [1:0]  tr_count;
  logic [7:0]  tr_seen;
  logic        tr_push, tr_pop;
  logic [7:0]  req_beats;
  assign tr_push   = mem_req_valid && mem_req_ready;
  assign req_beats = (mem_req_len <= 8'd1) ? 8'd1 : mem_req_len;
  assign tr_pop    = mem_resp_valid && (tr_seen == tr_beats[tr_head] - 8'd1);

  always_ff @(posedge clk) begin
    if (tr_push) begin
      tr_we   [tr_tail] <= mem_req_we;
      tr_beats[tr_tail] <= req_beats;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tr_head      <= 1'b0;
      tr_tail      <= 1'b0;
      tr_count     <= 2'd0;
      tr_seen      <= 8'd0;
      mem_rd_words <= '0;
      mem_wr_words <= '0;
    end else begin
      if (tr_push) tr_tail <= ~tr_tail;
      if (mem_resp_valid) begin
        if (tr_we[tr_head]) mem_wr_words <= mem_wr_words + 32'd1;
        else                mem_rd_words <= mem_rd_words + 32'd1;
        if (tr_pop) begin
          tr_head <= ~tr_head;
          tr_seen <= 8'd0;
        end else begin
          tr_seen <= tr_seen + 8'd1;
        end
      end
      case ({tr_push, tr_pop})
        2'b10:   tr_count <= tr_count + 2'd1;
        2'b01:   tr_count <= tr_count - 2'd1;
        default: tr_count <= tr_count;
      endcase
    end
  end

  localparam logic [31:0] D_LINE_WORDS = 32 / 4;
  logic [31:0] acc_rd_words, acc_wr_words, d_single_wr;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      acc_rd_words <= '0;
      acc_wr_words <= '0;
      d_single_wr  <= '0;
    end else begin
      if (tr_push) begin
        if (mem_req_we) acc_wr_words <= acc_wr_words + {24'd0, req_beats};
        else            acc_rd_words <= acc_rd_words + {24'd0, req_beats};
      end
      if (dm_valid && dm_ready && dm_we && (dm_len <= 8'd1))
        d_single_wr <= d_single_wr + 32'd1;
    end
  end

  logic [31:0] i_acc_words, i_uc_reads;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      i_acc_words <= 32'h0;
      i_uc_reads  <= 32'h0;
    end else if (im_valid && im_ready) begin
      i_acc_words <= i_acc_words + im_len;
      if (im_len == 8'd1) i_uc_reads <= i_uc_reads + 32'd1;
    end
  end
  always_ff @(posedge clk) if (rst_n) begin
    if (mem_resp_valid && (tr_count == 2'd0))
      $fatal(1, "traffic: memory beat with no transaction outstanding");
    if (tr_push && (tr_count == 2'd2) && !tr_pop)
      $fatal(1, "traffic: a third transaction accepted");
    if ((mem_rd_words > acc_rd_words) || (mem_wr_words > acc_wr_words))
      $fatal(1, "traffic: beats exceed accepted words (rd %0d/%0d, wr %0d/%0d)",
             mem_rd_words, acc_rd_words, mem_wr_words, acc_wr_words);
    if ((mem_rd_words + mem_wr_words == acc_rd_words + acc_wr_words) &&
        ((mem_rd_words != acc_rd_words) || (mem_wr_words != acc_wr_words)))
      $fatal(1, "traffic: port books - rd %0d beats vs %0d accepted, wr %0d vs %0d",
             mem_rd_words, acc_rd_words, mem_wr_words, acc_wr_words);
    if (!d_busy && (mem_wr_words != D_LINE_WORDS * dcache_writebacks + d_single_wr))
      $fatal(1, "traffic: D$ books - mem_wr_words %0d != 8 x %0d writebacks + %0d single writes",
             mem_wr_words, dcache_writebacks, d_single_wr);
    if (!i_busy && (i_acc_words != 32'd8 * icache_misses + i_uc_reads))
      $fatal(1, "traffic: I$ books - %0d words asked != 8 x %0d misses + %0d uncached reads",
             i_acc_words, icache_misses, i_uc_reads);
  end
`endif

endmodule
