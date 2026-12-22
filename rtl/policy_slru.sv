// SLRU (segmented LRU) replacement. Each set keeps one stack of way numbers
// and a counter of protected ways. The first nprot positions of the stack are
// the protected segment, the rest is the probationary segment. Both segments
// go from the most recently used way down to the least recently used one.
//   refill: the way goes to the top of the probationary segment
//   hit:    the way goes to the top of the protected segment; when that
//           segment is full, its last way drops into the probationary one
//   victim: the last way of the probationary segment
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
        localparam int WB = $clog2(W);
        localparam int NB = $clog2(PROT_WAYS + 1);

        logic [W-1:0][WB-1:0] stack [0:SETS-1];
        logic [NB-1:0]        nprot [0:SETS-1];

        // The hit way is known late in the cycle, so the access is registered
        // here and the stack is updated one cycle later.
        logic                    pend_v, pend_touch;
        logic [$clog2(SETS)-1:0] pend_set;
        logic [WB-1:0]           pend_way;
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

        logic [W-1:0][WB-1:0] cur, nxt;
        logic [NB-1:0]        cur_n, nxt_n;
        assign cur   = stack[pend_set];
        assign cur_n = nprot[pend_set];

        // Is the accessed way in the protected segment?
        logic in_prot;
        always_comb begin
            in_prot = 1'b0;
            for (int k = 0; k < W; k++)
                if ((k < cur_n) && (cur[k] == pend_way)) in_prot = 1'b1;
        end

        always_comb begin
            nxt_n = cur_n;
            if (pend_touch && !in_prot && (cur_n != PROT_WAYS[NB-1:0]))
                nxt_n = cur_n + 1'b1;
            else if (!pend_touch && in_prot)
                nxt_n = cur_n - 1'b1;
        end

        // Take the accessed way out of the stack, then put it back at position
        // 0 on a hit, or at the first probationary position on a refill.
        logic [W-1:0][WB-1:0] rest;
        logic [NB-1:0]        pos;
        logic                 found;
        assign pos = pend_touch ? '0 : nxt_n;
        always_comb begin
            rest  = cur;
            found = 1'b0;
            for (int k = 0; k < W-1; k++) begin
                found = found || (cur[k] == pend_way);
                if (found) rest[k] = cur[k+1];
            end
            nxt    = rest;
            nxt[0] = (pos == '0) ? pend_way : rest[0];
            for (int k = 1; k < W; k++) begin
                if (k == pos)     nxt[k] = pend_way;
                else if (k > pos) nxt[k] = rest[k-1];
            end
        end

        integer s, k0;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++) begin
                    nprot[s] <= '0;
                    for (k0 = 0; k0 < W; k0++)
                        stack[s][k0] <= k0[WB-1:0];
                end
            end else if (pend_v) begin
                stack[pend_set] <= nxt;
                nprot[pend_set] <= nxt_n;
            end
        end

        // A victim asked for in that one cycle must already see the update.
        logic [W-1:0][WB-1:0] q;
        assign q          = (pend_v && (pend_set == query_set)) ? nxt : stack[query_set];
        assign victim_way = q[W-1];

`ifndef SYNTHESIS
        logic [W-1:0] seen;
        always_ff @(posedge clk) if (rst_n) begin
            seen = '0;
            for (int k = 0; k < W; k++) seen[q[k]] = 1'b1;
            if (seen !== {W{1'b1}})
                $fatal(1, "policy_slru: the stack of set %0d does not hold every way once", query_set);
        end
`endif

    end
    endgenerate

endmodule
