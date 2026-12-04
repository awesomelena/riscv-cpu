module policy_fifo #(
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

        logic [W-1:0] order [0:SETS-1][0:W-1];

        integer s, i, j;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++)
                    for (i = 0; i < W; i++)
                        for (j = 0; j < W; j++)
                            order[s][i][j] <= (i < j) ? 1'b1 : 1'b0;
            end else begin
                if (alloc_valid) begin
                    for (j = 0; j < W; j++)
                        order[alloc_set][alloc_way][j] <= (j == alloc_way) ? 1'b0 : 1'b1;
                    for (i = 0; i < W; i++)
                        if (i != alloc_way)
                            order[alloc_set][i][alloc_way] <= 1'b0;
                end
            end
        end

        wire _unused_touch = &{1'b0, touch_valid, touch_set, touch_way};

        logic [W-1:0] row_is_oldest;
        always_comb begin
            for (int r = 0; r < W; r++)
                row_is_oldest[r] = (order[query_set][r] == '0);
        end
        always_comb begin
            victim_way = '0;
            for (int r = W-1; r >= 0; r--)
                if (row_is_oldest[r])
                    victim_way = r[$clog2(W)-1:0];
        end

`ifndef SYNTHESIS
        integer zero_rows;
        always_ff @(posedge clk) begin
            if (rst_n) begin
                zero_rows = 0;
                for (int r = 0; r < W; r++)
                    if (order[0][r] == '0) zero_rows = zero_rows + 1;
                assert (zero_rows == 1)
                  else $error("policy_fifo: set0 has %0d all-zero rows", zero_rows);
            end
        end
`endif

    end
    endgenerate

endmodule
