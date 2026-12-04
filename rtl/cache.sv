module cache #(
    parameter int SETS       = 32,
    parameter int WAYS       = 4,
    parameter int LINE_BYTES = 32,
    parameter bit I_CACHE    = 0,
    parameter bit WRITE_BACK = 0,
    parameter int POLICY = 0,
    parameter logic [31:0] UNCACHED_HOLE = 32'h8000_8000,
    parameter int CACHEABLE_LOG2 = 16,
    parameter bit PREREAD = 0,
    parameter bit HZ_MIRROR = 0,
    parameter int FPU = 0
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        cpu_req_valid,
    output logic        cpu_req_ready,
    output logic        cpu_req_ready_if_valid,
    input  logic [31:0] cpu_req_addr,
    input  logic        cpu_req_we,
    input  logic [31:0] cpu_req_wdata,
    input  logic [3:0]  cpu_req_wstrb,
    output logic        cpu_resp_valid,
    output logic [31:0] cpu_resp_rdata,
    output logic [31:0] cpu_resp_mirror,
    output logic [31:0] cpu_resp_bram,
    output logic [31:0] cpu_resp_uc,
    output logic        cpu_resp_from_bram,

    input  logic        invalidate,

    input  logic [11:0] cpu_pre_addr,
    input  logic        cpu_pre_load,

    output logic        mem_req_valid,
    input  logic        mem_req_ready,
    output logic [31:0] mem_req_addr,
    output logic        mem_req_we,
    output logic [31:0] mem_req_wdata,
    output logic [3:0]  mem_req_wstrb,
    output logic [7:0]  mem_req_len,
    input  logic        mem_resp_valid,
    input  logic [31:0] mem_resp_rdata,

    output logic        stat_hit,
    output logic        stat_miss,
    output logic        stat_writeback,
    output logic        busy,
    output logic        refill_ready,
    output logic        wb_owed
);

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (rst_n && WRITE_BACK && invalidate)
            $fatal(1, "FENCE.I (invalidate) is illegal on a Write-Back cache.");
    end
`endif

    localparam int WORDS = LINE_BYTES / 4;
    localparam int INDEX_BITS = $clog2(SETS);
    localparam int OFFSET_BITS = $clog2(LINE_BYTES);
    localparam int TAG_BITS = 32 - INDEX_BITS - OFFSET_BITS;
    localparam int WAY_BITS = (WAYS > 1) ? $clog2(WAYS) : 1;

    logic valid_ram [0:WAYS-1][0:SETS-1];
    logic dirty_ram [0:WAYS-1][0:SETS-1];

    logic [TAG_BITS-1:0] read_tag  [0:WAYS-1];
    logic                way_valid [0:WAYS-1];
    logic                way_dirty [0:WAYS-1];
    logic [WAY_BITS-1:0] policy_victim_way;
    (* max_fanout = 8 *) logic policy_touch;
    logic [INDEX_BITS-1:0] policy_touch_set;
    logic [WAY_BITS-1:0] policy_touch_way;
    logic policy_alloc;
    logic [INDEX_BITS-1:0] policy_alloc_set;
    logic [WAY_BITS-1:0] policy_alloc_way;

    logic [TAG_BITS-1:0] cpu_tag;
    logic [INDEX_BITS-1:0] cpu_index;
    logic [OFFSET_BITS-3:0] cpu_word_offset;
    logic [INDEX_BITS-1:0] active_index;
    logic [TAG_BITS-1:0]   active_ntag;
    logic [31:0]           uc_addr_q;

    assign cpu_tag = cpu_req_addr[31:32-TAG_BITS];
    assign cpu_index = cpu_req_addr[OFFSET_BITS +: INDEX_BITS];
    assign cpu_word_offset = cpu_req_addr[2 +: OFFSET_BITS-2];

    logic [INDEX_BITS-1:0] pre_index;
    logic [31:0] pre_addr_ext;
    assign pre_addr_ext = {20'b0, cpu_pre_addr};
    assign pre_index = pre_addr_ext[OFFSET_BITS +: INDEX_BITS];

    logic inval_seen;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)                         inval_seen <= 1'b0;
        else if (invalidate && !WRITE_BACK) inval_seen <= 1'b1;
        else if (cpu_pre_load)              inval_seen <= 1'b0;
    end
    generate
        if (PREREAD && (OFFSET_BITS + INDEX_BITS > 12)) begin : g_pre_bad
            $error("cache.sv: PREREAD needs the index inside cpu_pre_addr[11:0]");
        end
    endgenerate

    generate
        for (genvar w = 0; w < WAYS; w++) begin : g_way
            logic [TAG_BITS-1:0] tag_ram [0:SETS-1];
            always_ff @(posedge clk) begin
                if (policy_alloc && (policy_alloc_way == w[WAY_BITS-1:0]))
                    tag_ram[policy_alloc_set] <= active_ntag;
            end
            if (PREREAD) begin : g_pre
                logic [TAG_BITS-1:0] tags_q;
                logic                valid_q;
                always_ff @(posedge clk) begin
                    if (cpu_pre_load)
                        tags_q <= tag_ram[pre_index];
                    else if (policy_alloc && (policy_alloc_way == w[WAY_BITS-1:0]))
                        tags_q <= active_ntag;
                end
                logic valid_pre_q, alloc_seen;
                always_ff @(posedge clk or negedge rst_n) begin
                    if (!rst_n)            valid_pre_q <= 1'b0;
                    else if (cpu_pre_load) valid_pre_q <= valid_ram[w][pre_index];
                end
                always_ff @(posedge clk or negedge rst_n) begin
                    if (!rst_n)                                    alloc_seen <= 1'b0;
                    else if (cpu_pre_load || (invalidate && !WRITE_BACK))
                                                                   alloc_seen <= 1'b0;
                    else if (policy_alloc && (policy_alloc_way == w[WAY_BITS-1:0]))
                                                                   alloc_seen <= 1'b1;
                end
                assign valid_q      = (valid_pre_q && !inval_seen) || alloc_seen;
                assign read_tag[w]  = tags_q;
                assign way_valid[w] = valid_q;
`ifndef SYNTHESIS
                always_ff @(posedge clk) if (rst_n) begin
                    if (cpu_pre_load && policy_alloc)
                        $fatal(1, "cache: tag pre-read strobe during a refill - argument (4) broken");
                    if (cpu_req_valid && (tags_q !== tag_ram[cpu_index]
                                       || valid_q !== valid_ram[w][cpu_index]))
                        $fatal(1, "SHADOW: D$ tag pre-read diverged (way %0d set %0d: tag %h/%h valid %b/%b)",
                               w, cpu_index, tags_q, tag_ram[cpu_index],
                               valid_q, valid_ram[w][cpu_index]);
                end
`endif
            end else begin : g_direct
                assign read_tag[w]  = tag_ram[cpu_index];
                assign way_valid[w] = valid_ram[w][cpu_index];
            end
            assign way_dirty[w] = dirty_ram[w][cpu_index];
        end
    endgenerate

    localparam int BRAM_WORDS = WAYS * SETS * WORDS;
    logic [31:0] data_bram [0:BRAM_WORDS-1];

    localparam logic [31:0] CACHE_BASE = 32'h8000_0000;
    logic is_cacheable;
    assign is_cacheable = (cpu_req_addr[31:CACHEABLE_LOG2] == CACHE_BASE[31:CACHEABLE_LOG2])
                       && (cpu_req_addr[31:2] != UNCACHED_HOLE[31:2]);

    logic hit;
    logic [WAY_BITS-1:0] hit_way;

    always_comb begin
        hit = 1'b0;
        hit_way = '0;
        for (int w = 0; w < WAYS; w++) begin
            if (way_valid[w] && (read_tag[w] == cpu_tag) && is_cacheable) begin
                hit = 1'b1;
                hit_way = w;
            end
        end
    end

    logic has_invalid_way;
    logic [WAY_BITS-1:0] first_invalid_way;

    always_comb begin
        has_invalid_way = 1'b0;
        first_invalid_way = '0;
        for (int w = WAYS-1; w >= 0; w--) begin
            if (!way_valid[w]) begin
                has_invalid_way = 1'b1;
                first_invalid_way = w[WAY_BITS-1:0];
            end
        end
    end

    logic is_read, is_write;
    assign is_read = cpu_req_valid && !cpu_req_we;
    assign is_write = cpu_req_valid && cpu_req_we;

    typedef enum logic [3:0] {
        IDLE,
        REFILL_REQ,
        WB_ISSUE,
        VBUF_LOAD,
        REFILL_WAIT,
        WB_DRAIN,
        WT_REQ,
        WT_WAIT,
        UC_READ_REQ,
        UC_READ_WAIT
    } state_e;

    state_e state;
    logic [$clog2(WORDS):0] word_count;
    logic [31:0] uc_rdata_reg;

    logic [31:0]              vbuf_data [0:WORDS-1];
    logic [TAG_BITS-1:0]      vbuf_tag;
    logic [INDEX_BITS-1:0]    vbuf_index;
    logic [$clog2(WORDS)-1:0] vbuf_ptr;
    logic                     wb_needed;

    logic dirty_miss_now;
    assign dirty_miss_now = (state == IDLE) && cpu_req_valid && is_cacheable
                            && !hit && WRITE_BACK && !has_invalid_way
                            && way_valid[policy_victim_way]
                            && way_dirty[policy_victim_way];

    logic [31:0] dbg_dirty_misses;
    logic [31:0] dbg_wb_drain_cycles;

    logic miss_pending;
    logic pend;
    assign pend = miss_pending && (!I_CACHE || ((cpu_index == active_index) && (cpu_tag == active_ntag)));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) miss_pending <= 1'b0;
        else begin
            if (state == IDLE && cpu_req_valid && is_cacheable && !hit && !pend)
                miss_pending <= 1'b1;
            else if (cpu_req_valid && cpu_req_ready)
                miss_pending <= 1'b0;
            else if (invalidate)
                miss_pending <= 1'b0;
        end
    end

    assign stat_hit = (state == IDLE) && cpu_req_valid && is_cacheable && hit && !pend;
    assign stat_miss = (state == IDLE) && cpu_req_valid && is_cacheable && !hit && !pend;
    assign stat_writeback = (state == WB_ISSUE && mem_req_ready);
    assign busy = (state != IDLE);
    assign refill_ready = (state == REFILL_WAIT);
    assign wb_owed      = wb_needed && (state == REFILL_REQ || state == WB_ISSUE);

    logic [WAY_BITS-1:0] active_way;
    logic [TAG_BITS-1:0] active_tag;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active_way   <= '0;
            active_tag   <= '0;
            active_index <= '0;
            active_ntag  <= '0;
        end else if (state == IDLE && cpu_req_valid && !hit && is_cacheable) begin
            active_way   <= has_invalid_way ? first_invalid_way : policy_victim_way;
            active_tag   <= has_invalid_way ? '0 : read_tag[policy_victim_way];
            active_index <= cpu_index;
            active_ntag  <= cpu_tag;
        end
    end

    assign policy_touch = (state == IDLE && cpu_req_valid && hit && is_cacheable && !pend);
    assign policy_touch_set = cpu_index;
    assign policy_touch_way = hit_way;

    assign policy_alloc     = (state == REFILL_WAIT && mem_resp_valid && word_count == WORDS - 1);
    assign policy_alloc_set = active_index;
    assign policy_alloc_way = active_way;

    generate
        if (WAYS <= 1) begin : g_pol_dm
            assign policy_victim_way = '0;
        end else if (POLICY == 0) begin : g_pol_lru
            policy_lru #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else if (POLICY == 1) begin : g_pol_1b
            policy_1b #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else if (POLICY == 2) begin : g_pol_random
            policy_random #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else if (POLICY == 3) begin : g_pol_fifo
            policy_fifo #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else if (POLICY == 4) begin : g_pol_nru
            policy_nru #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else if (POLICY == 5) begin : g_pol_plru
            policy_plru #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else if (POLICY == 6) begin : g_pol_slru
            policy_slru #(.SETS(SETS), .WAYS(WAYS)) u_policy (
                .clk(clk), .rst_n(rst_n),
                .touch_valid(policy_touch),
                .touch_set  (policy_touch_set),
                .touch_way  (policy_touch_way),
                .alloc_valid(policy_alloc),
                .alloc_set  (policy_alloc_set),
                .alloc_way  (policy_alloc_way),
                .query_set  (cpu_index),
                .victim_way (policy_victim_way)
            );
        end else begin : g_pol_bad
            $error("cache.sv: unknown POLICY code %0d", POLICY);
        end
    endgenerate

    logic [31:0] bram_rdata;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            word_count <= '0;
            uc_rdata_reg <= '0;
            uc_addr_q <= '0;
            vbuf_ptr            <= '0;
            wb_needed           <= 1'b0;
            vbuf_tag            <= '0;
            vbuf_index          <= '0;
            dbg_dirty_misses    <= 32'd0;
            dbg_wb_drain_cycles <= 32'd0;
            for (int w = 0; w < WAYS; w++) begin
                for (int i = 0; i < SETS; i++) begin
                    valid_ram[w][i] <= 1'b0;
                    dirty_ram[w][i] <= 1'b0;
                end
            end
        end else begin
            if (invalidate && !WRITE_BACK) begin
                for (int w = 0; w < WAYS; w++)
                    for (int i = 0; i < SETS; i++) valid_ram[w][i] <= 1'b0;
            end

            if (state == IDLE && cpu_req_valid && is_cacheable && hit && is_write && WRITE_BACK)
                dirty_ram[hit_way][cpu_index] <= 1'b1;

            if (state == REFILL_WAIT && mem_resp_valid && word_count == WORDS - 1)
                dirty_ram[active_way][active_index] <= 1'b0;

            case (state)
                IDLE: begin
                    if (cpu_req_valid) begin
                        if (is_cacheable) begin
                            if (!hit) begin
                                if (WRITE_BACK) begin
                                    state      <= REFILL_REQ;
                                    wb_needed  <= dirty_miss_now;
                                    vbuf_tag   <= read_tag[policy_victim_way];
                                    vbuf_index <= cpu_index;
                                    vbuf_ptr   <= '0;
                                    if (dirty_miss_now)
                                        dbg_dirty_misses <= dbg_dirty_misses + 32'd1;
                                end else begin
                                    if (is_read) state <= REFILL_REQ;
                                    else         state <= WT_REQ;
                                end
                            end else begin
                                if (is_write && !WRITE_BACK) state <= WT_REQ;
                            end
                        end else begin
                            if (is_read) state <= UC_READ_REQ;
                            else         state <= WT_REQ;
                            uc_addr_q <= cpu_req_addr;
                        end
                    end
                end

                REFILL_REQ: if (mem_req_ready)
                                state <= wb_needed ? WB_ISSUE : REFILL_WAIT;

                WB_ISSUE: if (mem_req_ready) begin
                              state    <= VBUF_LOAD;
                              vbuf_ptr <= '0;
                          end

                VBUF_LOAD: begin
                    if (WRITE_BACK) vbuf_data[vbuf_ptr] <= bram_rdata;
                    if (vbuf_ptr == WORDS - 1) begin
                        vbuf_ptr <= '0;
                        state    <= REFILL_WAIT;
                    end else begin
                        vbuf_ptr <= vbuf_ptr + 1'b1;
                    end
                end

                REFILL_WAIT: begin
                    if (mem_resp_valid) begin
                        if (word_count == WORDS - 1) begin
                            word_count <= '0;
                            valid_ram[active_way][active_index] <= 1'b1;
                            state <= wb_needed ? WB_DRAIN : IDLE;
                        end else begin
                            word_count <= word_count + 1;
                        end
                    end
                end

                WB_DRAIN: begin
                    dbg_wb_drain_cycles <= dbg_wb_drain_cycles + 32'd1;
                    if (mem_resp_valid) begin
                        if (vbuf_ptr == WORDS - 1) begin
                            vbuf_ptr  <= '0;
                            wb_needed <= 1'b0;
                            state     <= IDLE;
                        end else begin
                            vbuf_ptr <= vbuf_ptr + 1'b1;
                        end
                    end
                end

                WT_REQ:  if (mem_req_ready) state <= WT_WAIT;
                WT_WAIT: if (mem_resp_valid) state <= IDLE;

                UC_READ_REQ:  if (mem_req_ready) state <= UC_READ_WAIT;
                UC_READ_WAIT: begin
                    if (mem_resp_valid) begin
                        uc_rdata_reg <= mem_resp_rdata;
                        state <= IDLE;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end

    logic [WAY_BITS-1:0] target_way;
    assign target_way = (state == IDLE) ? hit_way : active_way;

    logic [$clog2(WORDS)-1:0] vbuf_rd_word;
    assign vbuf_rd_word = (state == WB_ISSUE) ? '0
                                              : (vbuf_ptr + 1'b1);

    logic [$clog2(BRAM_WORDS)-1:0] bram_addr;
    logic [31:0] bram_wdata;
    logic [3:0]  bram_we;

    logic [$clog2(BRAM_WORDS)-1:0] cpu_bram_idx, refill_bram_idx, wb_bram_idx;
    assign cpu_bram_idx = (WAYS > 1) ? {target_way, cpu_index, cpu_word_offset} : {cpu_index, cpu_word_offset};
    assign refill_bram_idx = (WAYS > 1) ? {active_way, active_index, word_count[$clog2(WORDS)-1:0]} : {active_index, word_count[$clog2(WORDS)-1:0]};
    assign wb_bram_idx = (WAYS > 1) ? {active_way, vbuf_index, vbuf_rd_word}
                                    : {vbuf_index, vbuf_rd_word};

    always_comb begin
        bram_we    = 4'b0000;
        bram_addr  = cpu_bram_idx;
        bram_wdata = cpu_req_wdata;

        if (state == IDLE) begin
            if (cpu_req_valid && is_cacheable && hit && is_write)
                bram_we = cpu_req_wstrb;
        end else if (state == REFILL_WAIT) begin
            bram_addr  = refill_bram_idx;
            bram_wdata = mem_resp_rdata;
            if (mem_resp_valid) 
                bram_we = 4'b1111; 
        end else if (state == WB_ISSUE || state == VBUF_LOAD) begin
            bram_addr = wb_bram_idx;
        end
    end

    always_ff @(posedge clk) begin
        if (bram_we[0]) data_bram[bram_addr][7:0]   <= bram_wdata[7:0];
        if (bram_we[1]) data_bram[bram_addr][15:8]  <= bram_wdata[15:8];
        if (bram_we[2]) data_bram[bram_addr][23:16] <= bram_wdata[23:16];
        if (bram_we[3]) data_bram[bram_addr][31:24] <= bram_wdata[31:24];

        bram_rdata <= data_bram[bram_addr];
    end

    logic uc_same;
    assign uc_same = !I_CACHE || (cpu_req_addr == uc_addr_q);
`ifndef SYNTHESIS
    logic uc_drop;
    assign uc_drop = (state == UC_READ_WAIT) && mem_resp_valid && !uc_same;
    always_ff @(posedge clk) if (rst_n && invalidate && state != IDLE)
        $fatal(1, "cache: invalidate while busy (state %0d)", state);
`endif
    assign cpu_req_ready = (state == IDLE && (!cpu_req_valid || (is_cacheable && hit && (!is_write || WRITE_BACK)))) ||
                           (state == WT_WAIT && mem_resp_valid) ||
                           (state == UC_READ_WAIT && mem_resp_valid && uc_same);

    assign cpu_req_ready_if_valid =
                           (state == IDLE && is_cacheable && hit && (!cpu_req_we || WRITE_BACK)) ||
                           (state == WT_WAIT && mem_resp_valid) ||
                           (state == UC_READ_WAIT && mem_resp_valid && uc_same);

    logic was_uncacheable;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) was_uncacheable <= 1'b0;
        else if (cpu_req_valid && cpu_req_ready)
            was_uncacheable <= !is_cacheable;
    end

    assign cpu_resp_rdata = was_uncacheable ? uc_rdata_reg : bram_rdata;
    assign cpu_resp_bram      = bram_rdata;
    assign cpu_resp_uc        = uc_rdata_reg;
    assign cpu_resp_from_bram = !was_uncacheable;
`ifndef SYNTHESIS
    always_ff @(posedge clk) if (rst_n && !I_CACHE && cpu_req_valid) begin
        if ((state == REFILL_REQ || state == WB_ISSUE || state == VBUF_LOAD || state == REFILL_WAIT)
            && (cpu_index !== active_index || cpu_tag !== active_ntag))
            $fatal(1, "cache: D$ request address moved during a refill (set %0d vs %0d)", cpu_index, active_index);
        if ((state == UC_READ_REQ || state == UC_READ_WAIT) && cpu_req_addr !== uc_addr_q)
            $fatal(1, "cache: D$ request address moved during an uncached read (%08h vs %08h)",
                   cpu_req_addr, uc_addr_q);
    end
`endif

    function automatic logic [31:0] hz_place(input logic [13:0] p);
        hz_place = {7'b0, p[12:8], p[7:3], 11'b0, p[13], p[2:0]};
    endfunction
    function automatic logic serial_of(input logic [31:0] w, input logic il,
                                       input logic md);
        serial_of = (w[6:0] == 7'b1110011) || (w[6:0] == 7'b0001111)
                 || il || (md && w[14]);
    endfunction
    generate
        if (HZ_MIRROR) begin : g_hz
            logic w_u1, w_u2, w_br, w_jr, uc_u1, uc_u2, uc_br, uc_jr;
            logic w_il, w_md, uc_il, uc_md;
            logic w_fp, uc_fp;
            control #(.FPU(FPU)) u_pre_w (
                .instr(bram_wdata), .imm_sel(), .alu_op(), .alu_a_pc(), .alu_b_imm(),
                .reg_write(), .mem_read(), .mem_write(), .wb_sel(),
                .is_branch(w_br), .is_jal(), .is_jalr(w_jr),
                .is_ebreak(), .is_ecall(), .illegal(w_il),
                .uses_rs1(w_u1), .uses_rs2(w_u2), .is_muldiv(w_md),
                .is_csr(), .csr_op(), .csr_imm(), .is_mret(), .is_zb(), .zb_op(),
                .is_fp(w_fp), .fp_unit(), .fp_op(), .fp_fmt(), .fp_rm_used(),
                .fp_rs1(), .fp_rs2(), .fp_rs3(), .fp_c_rs2(), .fp_rd()
            );
            control #(.FPU(FPU)) u_pre_uc (
                .instr(uc_rdata_reg), .imm_sel(), .alu_op(), .alu_a_pc(), .alu_b_imm(),
                .reg_write(), .mem_read(), .mem_write(), .wb_sel(),
                .is_branch(uc_br), .is_jal(), .is_jalr(uc_jr),
                .is_ebreak(), .is_ecall(), .illegal(uc_il),
                .uses_rs1(uc_u1), .uses_rs2(uc_u2), .is_muldiv(uc_md),
                .is_csr(), .csr_op(), .csr_imm(), .is_mret(), .is_zb(), .zb_op(),
                .is_fp(uc_fp), .fp_unit(), .fp_op(), .fp_fmt(), .fp_rm_used(),
                .fp_rs1(), .fp_rs2(), .fp_rs3(), .fp_c_rs2(), .fp_rd()
            );
            (* ram_style = "distributed" *) logic [13:0] hz_ram [0:BRAM_WORDS-1];
            logic [13:0] hz_rdata;
            always_ff @(posedge clk) begin
                if (bram_we != 4'b0000)
                    hz_ram[bram_addr] <= {serial_of(bram_wdata, w_il || w_fp, w_md),
                                          bram_wdata[24:20], bram_wdata[19:15],
                                          w_jr, w_u2, w_u1};
                hz_rdata <= hz_ram[bram_addr];
            end
            assign cpu_resp_mirror = was_uncacheable
                                   ? hz_place({serial_of(uc_rdata_reg, uc_il || uc_fp, uc_md),
                                               uc_rdata_reg[24:20], uc_rdata_reg[19:15],
                                               uc_jr, uc_u2, uc_u1})
                                   : hz_place(hz_rdata);
            initial for (int i = 0; i < BRAM_WORDS; i++) hz_ram[i] = 14'h2000;
`ifndef SYNTHESIS
            logic s_u1, s_u2, s_br, s_jr, s_il, s_md, s_fp;
            control #(.FPU(FPU)) u_pre_sh (
                .instr(cpu_resp_rdata), .imm_sel(), .alu_op(), .alu_a_pc(), .alu_b_imm(),
                .reg_write(), .mem_read(), .mem_write(), .wb_sel(),
                .is_branch(s_br), .is_jal(), .is_jalr(s_jr),
                .is_ebreak(), .is_ecall(), .illegal(s_il),
                .uses_rs1(s_u1), .uses_rs2(s_u2), .is_muldiv(s_md),
                .is_csr(), .csr_op(), .csr_imm(), .is_mret(), .is_zb(), .zb_op(),
                .is_fp(s_fp), .fp_unit(), .fp_op(), .fp_fmt(), .fp_rm_used(),
                .fp_rs1(), .fp_rs2(), .fp_rs3(), .fp_c_rs2(), .fp_rd()
            );
            always_ff @(posedge clk) if (rst_n) begin
                if (cpu_resp_mirror !== hz_place({serial_of(cpu_resp_rdata, s_il || s_fp, s_md),
                                                  cpu_resp_rdata[24:20], cpu_resp_rdata[19:15],
                                                  s_jr, s_u2, s_u1}))
                    $fatal(1, "SHADOW: I$ predecoded hazard mirror (lever 16b) %h vs BRAM word %h",
                           cpu_resp_mirror, cpu_resp_rdata);
                if (bram_we != 4'b0000 && bram_we != 4'b1111)
                    $fatal(1, "cache: partial BRAM write with HZ_MIRROR - lever 16's premise is gone");
            end
`endif
        end else begin : g_no_hz
            assign cpu_resp_mirror = '0;
        end
    endgenerate

    logic resp_valid_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) resp_valid_q <= 1'b0;
        else        resp_valid_q <= cpu_req_valid && cpu_req_ready && !cpu_req_we;
    end
    assign cpu_resp_valid = resp_valid_q;

    always_comb begin
        mem_req_valid = 1'b0;
        mem_req_addr  = '0;
        mem_req_we    = 1'b0;
        mem_req_wdata = cpu_req_wdata;
        mem_req_wstrb = cpu_req_wstrb;
        mem_req_len   = 8'd0;

        case (state)
            WB_ISSUE: begin
                mem_req_valid = 1'b1;
                mem_req_addr  = {vbuf_tag, vbuf_index, {OFFSET_BITS{1'b0}}};
                mem_req_we    = 1'b1;
                mem_req_len   = WORDS;
                mem_req_wdata = vbuf_data[0];
                mem_req_wstrb = 4'b1111;
            end
            WB_DRAIN: begin
                mem_req_wdata = vbuf_data[vbuf_ptr];
                mem_req_wstrb = 4'b1111;
            end
            REFILL_REQ: begin
                mem_req_valid = 1'b1;
                mem_req_addr  = {active_ntag, active_index, {OFFSET_BITS{1'b0}}};
                mem_req_len   = WORDS;
            end
            WT_REQ: begin
                mem_req_valid = 1'b1;
                mem_req_addr  = cpu_req_addr;
                mem_req_we    = 1'b1;
                mem_req_len   = 8'd1;
            end
            UC_READ_REQ: begin
                mem_req_valid = 1'b1;
                mem_req_addr  = {uc_addr_q[31:2], 2'b00};
                mem_req_len   = 8'd1;
            end
            default: ;
        endcase
    end

    initial begin
        for (int w=0; w<WAYS; w++) begin
            for (int i=0; i<SETS; i++) begin
                valid_ram[w][i] = 1'b0;
                dirty_ram[w][i] = 1'b0;
            end
        end
        for (int i=0; i<BRAM_WORDS; i++) data_bram[i] = 32'h0;
        for (int i=0; i<WORDS; i++) vbuf_data[i] = 32'h0;
    end

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (rst_n && (state == IDLE) && !hit &&
            ((bram_we != 4'b0000) || (cpu_req_valid && cpu_req_ready && !cpu_req_we)))
            $fatal(1, "cache: IDLE BRAM access consumed without a hit - lever 15's premise is gone");
    end

    always_ff @(posedge clk) begin
        if (rst_n) begin
            if ((state == IDLE) && wb_needed)
                $fatal(1, "cache: victim buffer live in IDLE - hazard argument broken");

            if ((state == REFILL_REQ || state == WB_ISSUE || state == VBUF_LOAD)
                && mem_resp_valid && wb_needed)
                $fatal(1, "cache: refill beat arrived during victim load - LATENCY too small");
        end
    end
`endif

endmodule
