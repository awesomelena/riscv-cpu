module policy_slru #(
    parameter int SETS = 32,
    parameter int WAYS = 4,
    parameter int PROT_WAYS = (WAYS >= 2) ? WAYS/2 : 1
) (
    input  logic                     clk,
    input  logic                     rst_n,

    input  logic                     touch_valid,
    input  logic [$clog2(SETS)-1:0]  touch_set,
    input  logic [$clog2(WAYS)-1:0]  touch_way,

    input  logic                     alloc_valid,
    input  logic [$clog2(SETS)-1:0]  alloc_set,
    input  logic [$clog2(WAYS)-1:0]  alloc_way,

    input  logic [$clog2(SETS)-1:0]  query_set,
    output logic [$clog2(WAYS)-1:0]  victim_way
);

    localparam int W = (WAYS < 1) ? 1 : WAYS;

    generate
    if (W == 1) begin : g_dm
        assign victim_way = '0;
        wire _unused = &{1'b0, touch_valid, touch_set, touch_way,
                         alloc_valid, alloc_set, alloc_way, query_set,
                         clk, rst_n};
    end else begin : g_assoc

        logic [W-1:0] order [0:SETS-1][0:W-1];
        logic [W-1:0] prot [0:SETS-1];

        logic [W-1:0] self_oh [0:W-1];
        genvar gv;
        for (gv = 0; gv < W; gv++) begin : g_oh
            assign self_oh[gv] = (W)'(1) << gv;
        end

        logic                    pend_v, pend_touch;
        logic [$clog2(SETS)-1:0] pend_set;
        logic [$clog2(W)-1:0]    pend_way;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                pend_v     <= 1'b0;
                pend_touch <= 1'b0;
                pend_set   <= '0;
                pend_way   <= '0;
            end else begin
                pend_v     <= touch_valid || alloc_valid;
                pend_touch <= touch_valid;
                pend_set   <= touch_valid ? touch_set : alloc_set;
                pend_way   <= touch_valid ? touch_way : alloc_way;
            end
        end

        logic [W-1:0] cur_p, way_oh;
        assign cur_p  = prot[pend_set];
        assign way_oh = self_oh[pend_way];

        integer pc_k;
        logic [$clog2(W+1)-1:0] prot_count;
        always_comb begin
            prot_count = '0;
            for (pc_k = 0; pc_k < W; pc_k = pc_k + 1)
                prot_count = prot_count + {{($clog2(W+1)-1){1'b0}}, cur_p[pc_k]};
        end

        logic [W-1:0] is_plru;
        integer pr_r;
        always_comb begin
            for (pr_r = 0; pr_r < W; pr_r = pr_r + 1)
                is_plru[pr_r] = cur_p[pr_r] &&
                    ((order[pend_set][pr_r] & cur_p & ~self_oh[pr_r]) == '0);
        end
        logic [W-1:0] demote_oh;
        logic [$clog2(W)-1:0] demote_idx;
        integer de_r;
        always_comb begin
            demote_oh  = '0;
            demote_idx = '0;
            for (de_r = W-1; de_r >= 0; de_r = de_r - 1)
                if (is_plru[de_r]) begin
                    demote_oh  = self_oh[de_r];
                    demote_idx = de_r[$clog2(W)-1:0];
                end
        end
        logic [W-1:0] prob_after;
        assign prob_after = ~((cur_p & ~demote_oh) | way_oh);

        logic [W-1:0] nx_order [0:W-1];
        logic [W-1:0] nx_prot;
        integer ni, nj;
        always_comb begin
            for (ni = 0; ni < W; ni = ni + 1) nx_order[ni] = order[pend_set][ni];
            nx_prot = cur_p;
            for (nj = 0; nj < W; nj = nj + 1)
                nx_order[pend_way][nj] = (nj != pend_way);
            for (ni = 0; ni < W; ni = ni + 1)
                if (ni != pend_way) nx_order[ni][pend_way] = 1'b0;
            if (pend_touch) begin
                if (!cur_p[pend_way]) begin
                    if (prot_count >= PROT_WAYS[$clog2(W+1)-1:0]) begin
                        nx_prot = (cur_p & ~demote_oh) | way_oh;
                        for (nj = 0; nj < W; nj = nj + 1)
                            if (prob_after[nj] && (nj != demote_idx)) begin
                                nx_order[demote_idx][nj] = 1'b1;
                                nx_order[nj][demote_idx] = 1'b0;
                            end
                    end else
                        nx_prot = cur_p | way_oh;
                end
            end else begin
                nx_prot = cur_p & ~way_oh;
            end
        end

        integer s, i, j;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++) begin
                    prot[s] <= '0;
                    for (i = 0; i < W; i++)
                        for (j = 0; j < W; j++)
                            order[s][i][j] <= (i < j) ? 1'b1 : 1'b0;
                end
            end else if (pend_v) begin
                for (i = 0; i < W; i++)
                    order[pend_set][i] <= nx_order[i];
                prot[pend_set] <= nx_prot;
            end
        end

        logic fwd;
        assign fwd = pend_v && (pend_set == query_set);

        logic [W-1:0] q_order [0:W-1];
        logic [W-1:0] prob_mask;
        integer qr;
        if (W - PROT_WAYS >= 2) begin : g_fwd_mask
            always_comb begin
                for (qr = 0; qr < W; qr = qr + 1)
                    q_order[qr] = order[query_set][qr];
                prob_mask = ~prot[query_set] & ~(fwd ? way_oh : '0);
            end
        end else begin : g_fwd_next
            always_comb begin
                for (qr = 0; qr < W; qr = qr + 1)
                    q_order[qr] = fwd ? nx_order[qr] : order[query_set][qr];
                prob_mask = fwd ? ~nx_prot : ~prot[query_set];
            end
        end

        logic [W-1:0] is_lru_prob;
        logic [W-1:0] is_lru_glob;
        integer vq_r;
        always_comb begin
            for (vq_r = 0; vq_r < W; vq_r = vq_r + 1) begin
                is_lru_prob[vq_r] = prob_mask[vq_r] &&
                    ((q_order[vq_r] & prob_mask & ~self_oh[vq_r]) == '0);
                is_lru_glob[vq_r] = (q_order[vq_r] == '0);
            end
        end

        integer ve_r;
        always_comb begin
            victim_way = '0;
            for (ve_r = W-1; ve_r >= 0; ve_r = ve_r - 1)
                if (is_lru_glob[ve_r]) victim_way = ve_r[$clog2(W)-1:0];
            for (ve_r = W-1; ve_r >= 0; ve_r = ve_r - 1)
                if (is_lru_prob[ve_r]) victim_way = ve_r[$clog2(W)-1:0];
        end

`ifndef SYNTHESIS
        logic [W-1:0] order_sh [0:SETS-1][0:W-1];
        logic [W-1:0] prot_sh [0:SETS-1];
        logic [W-1:0] sp_t, sh_plru, sh_dem_oh, sh_prob_after, sh_touch_oh, sh_alloc_oh;
        logic [$clog2(W)-1:0] sh_dem_idx;
        logic [$clog2(W+1)-1:0] sh_count;
        integer sk, ss, si, sj;
        always_comb begin
            sp_t = prot_sh[touch_set];
            sh_count = '0;
            for (sk = 0; sk < W; sk = sk + 1)
                sh_count = sh_count + {{($clog2(W+1)-1){1'b0}}, sp_t[sk]};
            for (sk = 0; sk < W; sk = sk + 1)
                sh_plru[sk] = sp_t[sk] && ((order_sh[touch_set][sk] & sp_t & ~self_oh[sk]) == '0);
            sh_dem_oh = '0; sh_dem_idx = '0;
            for (sk = W-1; sk >= 0; sk = sk - 1)
                if (sh_plru[sk]) begin sh_dem_oh = self_oh[sk]; sh_dem_idx = sk[$clog2(W)-1:0]; end
            sh_touch_oh = self_oh[touch_way];
            sh_alloc_oh = self_oh[alloc_way];
            sh_prob_after = ~((sp_t & ~sh_dem_oh) | sh_touch_oh);
        end
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (ss = 0; ss < SETS; ss++) begin
                    prot_sh[ss] <= '0;
                    for (si = 0; si < W; si++)
                        for (sj = 0; sj < W; sj++)
                            order_sh[ss][si][sj] <= (si < sj) ? 1'b1 : 1'b0;
                end
            end else if (touch_valid) begin
                for (sj = 0; sj < W; sj++)
                    order_sh[touch_set][touch_way][sj] <= (sj == touch_way) ? 1'b0 : 1'b1;
                for (si = 0; si < W; si++)
                    if (si != touch_way) order_sh[touch_set][si][touch_way] <= 1'b0;
                if (!prot_sh[touch_set][touch_way]) begin
                    if (sh_count >= PROT_WAYS[$clog2(W+1)-1:0]) begin
                        prot_sh[touch_set] <= (sp_t & ~sh_dem_oh) | sh_touch_oh;
                        for (sj = 0; sj < W; sj++)
                            if (sh_prob_after[sj] && (sj != sh_dem_idx)) begin
                                order_sh[touch_set][sh_dem_idx][sj] <= 1'b1;
                                order_sh[touch_set][sj][sh_dem_idx] <= 1'b0;
                            end
                    end else
                        prot_sh[touch_set] <= sp_t | sh_touch_oh;
                end
            end else if (alloc_valid) begin
                for (sj = 0; sj < W; sj++)
                    order_sh[alloc_set][alloc_way][sj] <= (sj == alloc_way) ? 1'b0 : 1'b1;
                for (si = 0; si < W; si++)
                    if (si != alloc_way) order_sh[alloc_set][si][alloc_way] <= 1'b0;
                prot_sh[alloc_set] <= prot_sh[alloc_set] & ~sh_alloc_oh;
            end
        end
        logic [W-1:0] sh_pm, sh_lp, sh_lg;
        logic [$clog2(W)-1:0] victim_sh;
        integer sv;
        always_comb begin
            sh_pm = ~prot_sh[query_set];
            for (sv = 0; sv < W; sv = sv + 1) begin
                sh_lp[sv] = sh_pm[sv] && ((order_sh[query_set][sv] & sh_pm & ~self_oh[sv]) == '0);
                sh_lg[sv] = (order_sh[query_set][sv] == '0);
            end
            victim_sh = '0;
            for (sv = W-1; sv >= 0; sv = sv - 1) if (sh_lg[sv]) victim_sh = sv[$clog2(W)-1:0];
            for (sv = W-1; sv >= 0; sv = sv - 1) if (sh_lp[sv]) victim_sh = sv[$clog2(W)-1:0];
        end
        always_ff @(posedge clk) if (rst_n) begin
            if (victim_way !== victim_sh)
                $fatal(1, "SHADOW: SLRU victim (lever S1) %0d != original %0d (set %0d)",
                       victim_way, victim_sh, query_set);
            for (ss = 0; ss < SETS; ss++) begin
                if (((pend_v && pend_set == ss) ? nx_prot : prot[ss]) !== prot_sh[ss])
                    $fatal(1, "SHADOW: SLRU prot (lever S1) set %0d = %b, original %b",
                           ss, (pend_v && pend_set == ss) ? nx_prot : prot[ss], prot_sh[ss]);
                for (si = 0; si < W; si++)
                    if (((pend_v && pend_set == ss) ? nx_order[si] : order[ss][si]) !== order_sh[ss][si])
                        $fatal(1, "SHADOW: SLRU order (lever S1) set %0d row %0d, original %b",
                               ss, si, order_sh[ss][si]);
            end
        end

        logic [W-1:0] chk_prot, chk_lru_p, chk_lru_q;
        integer ck;
        always_ff @(posedge clk) begin
            if (rst_n) begin
                chk_prot = prot[0];
                for (ck = 0; ck < W; ck = ck + 1) begin
                    chk_lru_p[ck] = chk_prot[ck] &&
                        ((order[0][ck] & chk_prot & ~self_oh[ck]) == '0);
                    chk_lru_q[ck] = !chk_prot[ck] &&
                        ((order[0][ck] & ~chk_prot & ~self_oh[ck]) == '0);
                end
                assert ($countones(chk_prot) <= PROT_WAYS)
                  else $error("policy_slru: set0 protected overflow (%0d > %0d)",
                              $countones(chk_prot), PROT_WAYS);
                assert ((chk_prot == '0) || ($countones(chk_lru_p) == 1))
                  else $error("policy_slru: set0 protected order broken (%b)", chk_lru_p);
                assert ((chk_prot == '1) || ($countones(chk_lru_q) == 1))
                  else $error("policy_slru: set0 probationary order broken (%b)", chk_lru_q);
            end
        end
`endif

    end
    endgenerate

endmodule
