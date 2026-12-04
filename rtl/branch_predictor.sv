`ifndef BHT_ENTRIES_DEFAULT
`define BHT_ENTRIES_DEFAULT 256
`endif
`ifndef BIM_RULE_DEFAULT
`define BIM_RULE_DEFAULT 0
`endif
module branch_predictor #(
    parameter int PREDICTOR = 0,
    parameter int BTB_ENTRIES = 64,
    parameter int BHT_ENTRIES = `BHT_ENTRIES_DEFAULT,
    parameter int BIM_RULE    = `BIM_RULE_DEFAULT
)(
    input  logic        clk,
    input  logic        rst_n,

    input  logic [31:0] if_pc,
    output logic        pred_taken,
    output logic [31:0] pred_target,
    output logic        pred_slow_taken,
    output logic        pred_cond,

    input  logic        upd_valid,
    input  logic [31:0] upd_pc,
    input  logic [31:0] upd_target,
    input  logic        upd_taken,
    input  logic        upd_is_jump,
    input  logic [31:0] upd_pc_next,
    input  logic        upd_load,
    input  logic        if_load
);

    localparam int IDX_BITS = $clog2(BTB_ENTRIES);
    localparam int TAG_BITS = 32 - 2 - IDX_BITS;
    localparam int BHT_IDX_BITS = $clog2(BHT_ENTRIES);
    localparam bit GHIST = (PREDICTOR == 4 || PREDICTOR == 6 || PREDICTOR == 7);

    logic                btb_valid   [0:BTB_ENTRIES-1];
    logic [TAG_BITS-1:0] btb_tag     [0:BTB_ENTRIES-1];
    logic [31:0]         btb_target  [0:BTB_ENTRIES-1];
    logic                btb_is_jump [0:BTB_ENTRIES-1];

    logic [1:0]              bht_2b [0:BHT_ENTRIES-1];
    logic                    bht_1b [0:BHT_ENTRIES-1];
    logic [BHT_IDX_BITS-1:0] ghr;

    logic [IDX_BITS-1:0]     if_idx;
    logic [TAG_BITS-1:0]     if_tag;
    logic [BHT_IDX_BITS-1:0] if_bht_idx, if_gshare_idx, if_final_idx;

    assign if_idx = if_pc[2 +: IDX_BITS];
    assign if_tag = if_pc[31 : 32-TAG_BITS];

    assign if_bht_idx = if_pc[2 +: BHT_IDX_BITS];
    assign if_gshare_idx = if_bht_idx ^ ghr;

    assign if_final_idx = GHIST ? if_gshare_idx : if_bht_idx;

    logic hit;
    assign hit = btb_valid[if_idx] && (btb_tag[if_idx] == if_tag);

    logic tage_dir;
    generate
        if (PREDICTOR == 5 || PREDICTOR == 6) begin : g_tage
            tage_predictor u_tage (
                .clk        (clk),
                .rst_n      (rst_n),
                .if_pc      (if_pc),
                .pred_taken (tage_dir),
                .upd_valid  (upd_valid && !upd_is_jump),
                .upd_pc     (upd_pc),
                .upd_taken  (upd_taken),
                .upd_pc_next(upd_pc_next),
                .upd_load   (upd_load),
                .if_load    (if_load)
            );
        end else begin : g_no_tage
            assign tage_dir = 1'b0;
        end
    endgenerate

    logic bim_dir, bim_sel_if;

    always_comb begin
        pred_taken  = 1'b0;
        pred_target = btb_target[if_idx];

        if (PREDICTOR > 0 && hit) begin
            if (btb_is_jump[if_idx]) begin
                pred_taken = 1'b1;
            end else if (PREDICTOR == 1) begin
                pred_taken = (btb_target[if_idx] < if_pc);
            end else if (PREDICTOR == 2 || PREDICTOR == 4 || PREDICTOR == 6) begin
                pred_taken = bht_2b[if_final_idx][1];
            end else if (PREDICTOR == 3) begin
                pred_taken = bht_1b[if_final_idx];
            end else if (PREDICTOR == 5) begin
                pred_taken = tage_dir;
            end else if (PREDICTOR == 7) begin
                pred_taken = bim_dir;
            end
        end
    end

    assign pred_slow_taken = (PREDICTOR == 6) ? tage_dir : 1'b0;
    assign pred_cond       = (PREDICTOR == 6) && hit && !btb_is_jump[if_idx];

    logic [IDX_BITS-1:0]     upd_idx;
    logic [TAG_BITS-1:0]     upd_tag;
    logic [BHT_IDX_BITS-1:0] upd_bht_idx, upd_gshare_idx, upd_final_idx;

    assign upd_idx = upd_pc[2 +: IDX_BITS];
    assign upd_tag = upd_pc[31 : 32-TAG_BITS];

    assign upd_bht_idx = upd_pc[2 +: BHT_IDX_BITS];
    logic [BHT_IDX_BITS-1:0] gidx_id, gidx_x, gidx_m;
    always_ff @(posedge clk) begin
        if (if_load)  gidx_id <= if_final_idx;
        if (upd_load) begin
            gidx_x <= gidx_id;
            gidx_m <= gidx_x;
        end
    end
    assign upd_gshare_idx = gidx_m;

`ifndef SYNTHESIS
    logic [BHT_IDX_BITS-1:0] sh_ghr_id, sh_ghr_x, sh_ghr_m;
    always_ff @(posedge clk) begin
        if (if_load)  sh_ghr_id <= ghr;
        if (upd_load) begin
            sh_ghr_x <= sh_ghr_id;
            sh_ghr_m <= sh_ghr_x;
        end
    end
    always_ff @(posedge clk)
        if (rst_n && upd_valid && !upd_is_jump && GHIST
            && (gidx_m !== (upd_pc[2 +: BHT_IDX_BITS] ^ sh_ghr_m)))
            $fatal(1, "SHADOW: gshare carried index %0h is not this branch's fetch-time pc^ghr %0h, pc=%08h",
                   gidx_m, upd_pc[2 +: BHT_IDX_BITS] ^ sh_ghr_m, upd_pc);
`endif

    assign upd_final_idx = GHIST ? upd_gshare_idx : upd_bht_idx;

    initial begin
        for (int i = 0; i < BHT_ENTRIES; i++) begin
            bht_2b[i] = 2'b01;
            bht_1b[i] = 1'b0;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < BTB_ENTRIES; i++) btb_valid[i] <= 1'b0;
            ghr <= '0;
        end else if (upd_valid) begin
            btb_valid[upd_idx] <= btb_valid[upd_idx] | upd_taken;
            if (!upd_is_jump && GHIST)
                ghr <= {ghr[BHT_IDX_BITS-2:0], upd_taken};
        end
    end

    always_ff @(posedge clk) begin
        if (upd_valid && upd_taken) begin
            btb_tag[upd_idx]     <= upd_tag;
            btb_target[upd_idx]  <= upd_target;
            btb_is_jump[upd_idx] <= upd_is_jump;
        end
    end

    logic [1:0] bht_cur, bht_next;
    assign bht_cur  = bht_2b[upd_final_idx];
    assign bht_next = upd_taken ? ((bht_cur == 2'b11) ? 2'b11 : bht_cur + 2'b01)
                                : ((bht_cur == 2'b00) ? 2'b00 : bht_cur - 2'b01);

    always_ff @(posedge clk) begin
        if (upd_valid && !upd_is_jump) begin
            bht_1b[upd_final_idx] <= upd_taken;
            bht_2b[upd_final_idx] <= bht_next;
        end
    end

    generate
        if (PREDICTOR == 7) begin : g_bim
            logic [1:0] bim_t [0:BHT_ENTRIES-1];
            logic [1:0] bim_n [0:BHT_ENTRIES-1];
            logic [1:0] bim_c [0:BHT_ENTRIES-1];
            initial begin
                for (int i = 0; i < BHT_ENTRIES; i++) begin
                    bim_t[i] = 2'b10;
                    bim_n[i] = 2'b01;
                    bim_c[i] = 2'b01;
                end
            end

            assign bim_sel_if = bim_c[if_bht_idx][1];
            assign bim_dir    = bim_sel_if ? bim_t[if_gshare_idx][1] : bim_n[if_gshare_idx][1];

            logic bsel_id, bsel_x, bsel_m;
            always_ff @(posedge clk) begin
                if (if_load)  bsel_id <= bim_sel_if;
                if (upd_load) begin
                    bsel_x <= bsel_id;
                    bsel_m <= bsel_x;
                end
            end

            logic [1:0] t_cur, n_cur, c_cur, d_cur, d_next, c_next;
            logic       c_skip;
            always_comb begin
                t_cur  = bim_t[upd_gshare_idx];
                n_cur  = bim_n[upd_gshare_idx];
                c_cur  = bim_c[upd_bht_idx];
                d_cur  = bsel_m ? t_cur : n_cur;
                d_next = upd_taken ? ((d_cur == 2'b11) ? 2'b11 : d_cur + 2'b01)
                                   : ((d_cur == 2'b00) ? 2'b00 : d_cur - 2'b01);
                c_skip = (BIM_RULE == 1) && (bsel_m != upd_taken) && (d_cur[1] == upd_taken);
                c_next = c_skip    ? c_cur
                       : upd_taken ? ((c_cur == 2'b11) ? 2'b11 : c_cur + 2'b01)
                                   : ((c_cur == 2'b00) ? 2'b00 : c_cur - 2'b01);
            end
            always_ff @(posedge clk)
                if (upd_valid && !upd_is_jump &&  bsel_m) bim_t[upd_gshare_idx] <= d_next;
            always_ff @(posedge clk)
                if (upd_valid && !upd_is_jump && !bsel_m) bim_n[upd_gshare_idx] <= d_next;
            always_ff @(posedge clk)
                if (upd_valid && !upd_is_jump)            bim_c[upd_bht_idx]    <= c_next;
        end else begin : g_no_bim
            assign bim_dir    = 1'b0;
            assign bim_sel_if = 1'b0;
        end
    endgenerate

endmodule
