module policy_1b #(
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

        logic [SETS-1:0] half;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n)           half <= '0;
            else if (touch_valid) half[touch_set] <= touch_way[WB-1];
            else if (alloc_valid) half[alloc_set] <= alloc_way[WB-1];
        end

        if (W == 2) begin : g_two
            assign victim_way = ~half[query_set];
        end else begin : g_more
            logic [WB-2:0] cnt;
            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n)           cnt <= '0;
                else if (alloc_valid) cnt <= cnt + 1'b1;
            end
            assign victim_way = {~half[query_set], cnt};
        end

`ifndef SYNTHESIS
        always_ff @(posedge clk) if (rst_n && (victim_way[WB-1] == half[query_set]))
            $fatal(1, "policy_1b: victim %0d is in the most recently used half", victim_way);
`endif
    end
    endgenerate

endmodule
