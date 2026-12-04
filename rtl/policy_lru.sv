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
    end else begin : g_assoc

        logic [W-1:0] order [0:SETS-1][0:W-1];

        logic                    pend_v;
        logic [$clog2(SETS)-1:0] pend_set;
        logic [$clog2(W)-1:0]    pend_way;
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

        integer s, i, j;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++)
                    for (i = 0; i < W; i++)
                        for (j = 0; j < W; j++)
                            order[s][i][j] <= (i < j) ? 1'b1 : 1'b0;
            end else begin
                if (pend_v) begin
                    for (j = 0; j < W; j++)
                        order[pend_set][pend_way][j] <= (j == pend_way) ? 1'b0 : 1'b1;
                    for (i = 0; i < W; i++)
                        if (i != pend_way)
                            order[pend_set][i][pend_way] <= 1'b0;
                end
            end
        end

        logic         fwd;
        logic [W-1:0] pend_hot;
        assign fwd      = pend_v && (pend_set == query_set);
        assign pend_hot = {{(W-1){1'b0}}, 1'b1} << pend_way;

        logic [W-1:0] row_is_lru;
        always_comb begin
            for (int r = 0; r < W; r++)
                row_is_lru[r] = fwd ? ((r != pend_way) && ((order[query_set][r] & ~pend_hot) == '0))
                                    : (order[query_set][r] == '0);
        end

        always_comb begin
            victim_way = '0;
            for (int r = W-1; r >= 0; r--)
                if (row_is_lru[r])
                    victim_way = r[$clog2(W)-1:0];
        end

`ifndef SYNTHESIS
        logic [W-1:0] order_sh [0:SETS-1][0:W-1];
        integer ss, ii, jj;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (ss = 0; ss < SETS; ss++)
                    for (ii = 0; ii < W; ii++)
                        for (jj = 0; jj < W; jj++)
                            order_sh[ss][ii][jj] <= (ii < jj) ? 1'b1 : 1'b0;
            end else if (touch_valid) begin
                for (jj = 0; jj < W; jj++)
                    order_sh[touch_set][touch_way][jj] <= (jj == touch_way) ? 1'b0 : 1'b1;
                for (ii = 0; ii < W; ii++)
                    if (ii != touch_way) order_sh[touch_set][ii][touch_way] <= 1'b0;
            end else if (alloc_valid) begin
                for (jj = 0; jj < W; jj++)
                    order_sh[alloc_set][alloc_way][jj] <= (jj == alloc_way) ? 1'b0 : 1'b1;
                for (ii = 0; ii < W; ii++)
                    if (ii != alloc_way) order_sh[alloc_set][ii][alloc_way] <= 1'b0;
            end
        end
        logic [$clog2(W)-1:0] victim_sh;
        always_comb begin
            victim_sh = '0;
            for (int r = W-1; r >= 0; r--)
                if (order_sh[query_set][r] == '0) victim_sh = r[$clog2(W)-1:0];
        end
        logic [W-1:0] eff_row;
        always_ff @(posedge clk) if (rst_n) begin
            if (victim_way !== victim_sh)
                $fatal(1, "SHADOW: LRU victim (lever 8) %0d != original %0d (set %0d)",
                       victim_way, victim_sh, query_set);
            for (ss = 0; ss < SETS; ss++)
                for (ii = 0; ii < W; ii++) begin
                    eff_row = order[ss][ii];
                    if (pend_v && pend_set == ss) begin
                        if (ii == pend_way) eff_row = ~pend_hot;
                        else                eff_row = eff_row & ~pend_hot;
                    end
                    if (eff_row !== order_sh[ss][ii])
                        $fatal(1, "SHADOW: LRU matrix (lever 8) set %0d row %0d = %b, original %b",
                               ss, ii, eff_row, order_sh[ss][ii]);
                end
        end

        integer zero_rows;
        always_ff @(posedge clk) begin
            if (rst_n) begin
                zero_rows = 0;
                for (int r = 0; r < W; r++)
                    if (order[0][r] == '0) zero_rows = zero_rows + 1;
                assert (zero_rows == 1)
                  else $error("policy_lru: set0 has %0d all-zero rows (LRU not unique)", zero_rows);
            end
        end
`endif

    end
    endgenerate

endmodule
