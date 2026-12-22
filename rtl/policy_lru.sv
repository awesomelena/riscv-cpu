// LRU replacement. Each set keeps an LRU stack of way numbers:
// position 0 is the most recently used way, position WAYS-1 the least
// recently used one, which is the victim. WAYS*log2(WAYS) bits per set.
module policy_lru #(
    parameter int SETS = 32,
    parameter int WAYS = 4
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

        logic [W-1:0][WB-1:0] stack [0:SETS-1];

        // The hit way is known late in the cycle, so the access is registered
        // here and the stack is updated one cycle later.
        logic                    pend_v;
        logic [$clog2(SETS)-1:0] pend_set;
        logic [WB-1:0]           pend_way;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                pend_v   <= 1'b0;
                pend_set <= '0;
                pend_way <= '0;
            end else begin
                pend_v   <= touch_valid || alloc_valid;
                pend_set <= touch_valid ? touch_set : alloc_set;
                pend_way <= touch_valid ? touch_way : alloc_way;
            end
        end

        // The accessed way goes to the top. The ways that were above it move
        // one position down, the ways below it stay where they are.
        logic [W-1:0][WB-1:0] cur, nxt;
        logic                 above;
        assign cur = stack[pend_set];
        always_comb begin
            nxt    = cur;
            nxt[0] = pend_way;
            above  = 1'b0;
            for (int k = 1; k < W; k++) begin
                above  = above || (cur[k-1] == pend_way);
                nxt[k] = above ? cur[k] : cur[k-1];
            end
        end

        integer s, k0;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++)
                    for (k0 = 0; k0 < W; k0++)
                        stack[s][k0] <= k0[WB-1:0];
            end else if (pend_v)
                stack[pend_set] <= nxt;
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
                $fatal(1, "policy_lru: the stack of set %0d does not hold every way once", query_set);
        end
`endif

    end
    endgenerate

endmodule
