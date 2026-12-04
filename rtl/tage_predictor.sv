module tage_predictor #(
    parameter int BASE_ENTRIES = 256,
    parameter int TAGE_ENTRIES = 128,
    parameter int TAG_BITS     = 8,
    parameter int MAX_HIST     = 32
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [31:0] if_pc,
    output logic        pred_taken,

    input  logic        upd_valid,
    input  logic [31:0] upd_pc,
    input  logic        upd_taken,
    input  logic [31:0] upd_pc_next,
    input  logic        upd_load,
    input  logic        if_load
);
    localparam int BIDX = $clog2(BASE_ENTRIES);
    localparam int TIDX = $clog2(TAGE_ENTRIES);
    localparam int NT   = 4;

    logic [MAX_HIST-1:0] ghr;

    function logic [TIDX-1:0] fold_i(input logic [MAX_HIST-1:0] h, input int t);
        case (t)
            0:       fold_i = {3'b0, h[3:0]};
            1:       fold_i = h[6:0] ^ {6'b0, h[7]};
            2:       fold_i = h[6:0] ^ h[13:7] ^ {5'b0, h[15:14]};
            default: fold_i = h[6:0] ^ h[13:7] ^ h[20:14] ^ h[27:21]
                            ^ {3'b0, h[31:28]};
        endcase
    endfunction
    function logic [TAG_BITS-1:0] fold_t(input logic [MAX_HIST-1:0] h, input int t);
        case (t)
            0:       fold_t = {4'b0, h[3:0]};
            1:       fold_t = h[7:0];
            2:       fold_t = h[7:0] ^ h[15:8];
            default: fold_t = h[7:0] ^ h[15:8] ^ h[23:16] ^ h[31:24];
        endcase
    endfunction

    logic [NT-1:0][TIDX-1:0]                       fidx_id;
    logic [NT-1:0][TAG_BITS-1:0]                   ftag_id;
    logic [NT-1:0][TIDX-1:0]                       upd_idx_q;
    logic [NT-1:0][TAG_BITS-1:0]                   upd_tag_q;
    logic [BIDX-1:0]                               upd_base_idx_q;
    (* max_fanout = 24 *) logic [NT-1:0][TIDX-1:0] upd_idx_m;
    logic [NT-1:0][TAG_BITS-1:0]                   upd_tag_m;
    (* max_fanout = 24 *) logic [BIDX-1:0]         upd_base_idx_m;

    logic [1:0] base_ctr [0:BASE_ENTRIES-1];
    logic [BIDX-1:0] if_base_idx, upd_base_idx;
    assign if_base_idx  = if_pc [2 +: BIDX];
    assign upd_base_idx = upd_base_idx_m;

    logic [NT-1:0]               if_val_r,  upd_val_r;
    logic [NT-1:0][TAG_BITS-1:0] if_tag_r,  upd_tag_r;
    logic [NT-1:0][2:0]          upd_ctr_r;
    logic [NT-1:0]               if_dir_r,  upd_dir_r;
    logic [NT-1:0][1:0]          upd_u_r;

    logic [TIDX-1:0]     if_ih  [0:NT-1];
    logic [TAG_BITS-1:0] if_th  [0:NT-1];
    logic [TIDX-1:0]     if_idx [0:NT-1], upd_idx [0:NT-1];
    logic [TAG_BITS-1:0] if_tag [0:NT-1], upd_tag [0:NT-1];

    always_comb begin
        if_ih[0] = {3'b0, ghr[3:0]};
        if_ih[1] = ghr[6:0] ^ {6'b0, ghr[7]};
        if_ih[2] = ghr[6:0] ^ ghr[13:7] ^ {5'b0, ghr[15:14]};
        if_ih[3] = ghr[6:0] ^ ghr[13:7] ^ ghr[20:14] ^ ghr[27:21]
                            ^ {3'b0, ghr[31:28]};
        if_th[0] = {4'b0, ghr[3:0]};
        if_th[1] = ghr[7:0];
        if_th[2] = ghr[7:0] ^ ghr[15:8];
        if_th[3] = ghr[7:0] ^ ghr[15:8] ^ ghr[23:16] ^ ghr[31:24];
    end

    integer k;
    always_comb begin
        for (k = 0; k < NT; k = k + 1) begin
            if_idx[k]  = if_pc [2 +: TIDX] ^ if_ih[k];
            upd_idx[k] = upd_idx_m[k];
            if_tag[k]  = if_pc [9 +: TAG_BITS] ^ if_pc [2 +: TAG_BITS] ^ if_th[k];
            upd_tag[k] = upd_tag_m[k];
        end
    end

    integer r;
    always_ff @(posedge clk) begin
        if (if_load) begin
            for (r = 0; r < NT; r = r + 1) begin
                fidx_id[r] <= if_idx[r];
                ftag_id[r] <= if_tag[r];
            end
        end
        if (upd_load) begin
            upd_idx_q      <= fidx_id;
            upd_tag_q      <= ftag_id;
            upd_base_idx_q <= upd_pc_next[2 +: BIDX];
            upd_idx_m      <= upd_idx_q;
            upd_tag_m      <= upd_tag_q;
            upd_base_idx_m <= upd_base_idx_q;
        end
    end

`ifndef SYNTHESIS
    logic [MAX_HIST-1:0] sh_ghr_id, sh_ghr_x, sh_ghr_m;
    always_ff @(posedge clk) begin
        if (if_load)  sh_ghr_id <= ghr;
        if (upd_load) begin
            sh_ghr_x <= sh_ghr_id;
            sh_ghr_m <= sh_ghr_x;
        end
    end
    integer s2;
    always_ff @(posedge clk) if (rst_n && upd_valid) begin
        for (s2 = 0; s2 < NT; s2 = s2 + 1)
            if (upd_idx_m[s2] !== (upd_pc[2 +: TIDX] ^ fold_i(sh_ghr_m, s2))
             || upd_tag_m[s2] !== (upd_pc[9 +: TAG_BITS] ^ upd_pc[2 +: TAG_BITS]
                                   ^ fold_t(sh_ghr_m, s2)))
                $fatal(1, "SHADOW: TAGE carried index/tag is not this branch's fetch-time lookup, table %0d, pc=%08h",
                       s2, upd_pc);
        if (upd_base_idx_m !== upd_pc[2 +: BIDX])
            $fatal(1, "SHADOW: TAGE registered base index (lever 18) diverged, pc=%08h", upd_pc);
    end
`endif

    logic [NT-1:0] if_match;
    integer m;
    always_comb begin
        for (m = 0; m < NT; m = m + 1)
            if_match[m] = if_val_r[m] && (if_tag_r[m] == if_tag[m]);
    end

    logic       provider_valid;
    logic [1:0] provider;
    integer p;
    always_comb begin
        provider_valid = 1'b0;
        provider       = 2'd0;
        for (p = 0; p < NT; p = p + 1)
            if (if_match[p]) begin
                provider_valid = 1'b1;
                provider       = p[1:0];
            end
    end

    always_comb begin
        if (provider_valid)
            pred_taken = if_dir_r[provider];
        else
            pred_taken = base_ctr[if_base_idx][1];
    end

    logic [NT-1:0] upd_match;
    integer n;
    always_comb begin
        for (n = 0; n < NT; n = n + 1)
            upd_match[n] = upd_val_r[n] && (upd_tag_r[n] == upd_tag[n]);
    end

    logic       u_provider_valid;
    logic [1:0] u_provider;
    logic       u_alt_valid;
    logic [1:0] u_alt;
    integer q;
    always_comb begin
        u_provider_valid = 1'b0;
        u_provider       = 2'd0;
        u_alt_valid      = 1'b0;
        u_alt            = 2'd0;
        for (q = 0; q < NT; q = q + 1)
            if (upd_match[q]) begin
                u_alt_valid      = u_provider_valid;
                u_alt            = u_provider;
                u_provider_valid = 1'b1;
                u_provider       = q[1:0];
            end
    end

    logic upd_pred;
    assign upd_pred = u_provider_valid
                    ? upd_dir_r[u_provider]
                    : base_ctr[upd_base_idx][1];
    logic upd_wrong;
    assign upd_wrong = (upd_pred != upd_taken);
    logic upd_alt_pred;
    assign upd_alt_pred = u_alt_valid ? upd_dir_r[u_alt]
                                      : base_ctr[upd_base_idx][1];
    logic u_train;
    assign u_train = (upd_pred != upd_alt_pred);

    logic       alloc_valid;
    logic [1:0] alloc_table;
    integer a;
    always_comb begin
        alloc_valid = 1'b0;
        alloc_table = 2'd0;
        for (a = NT-1; a >= 0; a = a - 1) begin
            if ((!u_provider_valid || a > u_provider)
                && (!upd_val_r[a] || upd_u_r[a] == 2'b00)) begin
                alloc_valid = 1'b1;
                alloc_table = a[1:0];
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)         ghr <= '0;
        else if (upd_valid) ghr <= {ghr[MAX_HIST-2:0], upd_taken};
    end

    logic [1:0] base_cur, base_next;
    assign base_cur  = base_ctr[upd_base_idx];
    assign base_next = u_provider_valid ? base_cur
                     : upd_taken ? ((base_cur == 2'b11) ? 2'b11 : base_cur + 2'b01)
                                 : ((base_cur == 2'b00) ? 2'b00 : base_cur - 2'b01);
    always_ff @(posedge clk) begin
        if (upd_valid) base_ctr[upd_base_idx] <= base_next;
    end

    genvar gt;
    generate
        for (gt = 0; gt < NT; gt++) begin : g_tbl
            logic [2:0]          ctr [0:TAGE_ENTRIES-1];
            logic [TAG_BITS-1:0] tag [0:TAGE_ENTRIES-1];
            logic [1:0]          u   [0:TAGE_ENTRIES-1];
            logic                val [0:TAGE_ENTRIES-1];

            assign if_val_r [gt] = val[if_idx[gt]];
            assign if_tag_r [gt] = tag[if_idx[gt]];
            assign if_dir_r [gt] = ctr[if_idx[gt]][2];
            assign upd_val_r[gt] = val[upd_idx[gt]];
            assign upd_tag_r[gt] = tag[upd_idx[gt]];
            assign upd_ctr_r[gt] = ctr[upd_idx[gt]];
            assign upd_u_r  [gt] = u  [upd_idx[gt]];
            assign upd_dir_r[gt] = upd_ctr_r[gt][2];

            logic [1:0] u_next;
            always_comb begin
                u_next = upd_u_r[gt];
                if (u_provider_valid && (u_provider == gt[1:0]) && u_train)
                    u_next = upd_wrong
                           ? ((upd_u_r[gt] == 2'b00) ? 2'b00 : upd_u_r[gt] - 2'b01)
                           : ((upd_u_r[gt] == 2'b11) ? 2'b11 : upd_u_r[gt] + 2'b01);
                if (upd_wrong && alloc_valid && (alloc_table == gt[1:0]))
                    u_next = 2'b00;
                else if (upd_wrong && !alloc_valid)
                    u_next = (upd_u_r[gt] == 2'b00) ? 2'b00 : upd_u_r[gt] - 2'b01;
            end

            always_ff @(posedge clk) begin
                if (upd_valid) begin
                    if (u_provider_valid && (u_provider == gt[1:0])) begin
                        if (upd_taken) begin
                            if (upd_ctr_r[gt] != 3'b111)
                                ctr[upd_idx[gt]] <= upd_ctr_r[gt] + 3'b001;
                        end else begin
                            if (upd_ctr_r[gt] != 3'b000)
                                ctr[upd_idx[gt]] <= upd_ctr_r[gt] - 3'b001;
                        end
                    end

                    if (upd_wrong && alloc_valid && (alloc_table == gt[1:0])) begin
                        val[upd_idx[gt]] <= 1'b1;
                        tag[upd_idx[gt]] <= upd_tag[gt];
                        ctr[upd_idx[gt]] <= upd_taken ? 3'b100 : 3'b011;
                    end

                    u[upd_idx[gt]] <= u_next;
                end
            end

            integer j;
            initial begin
                for (j = 0; j < TAGE_ENTRIES; j = j + 1) begin
                    val[j] = 1'b0;
                    ctr[j] = 3'b011;
                    tag[j] = '0;
                    u  [j] = 2'b00;
                end
            end
        end
    endgenerate

    integer i;
    initial begin
        for (i = 0; i < BASE_ENTRIES; i++) base_ctr[i] = 2'b01;
    end

endmodule
