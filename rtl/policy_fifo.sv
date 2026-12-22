// FIFO replacement. Each set has a log2(WAYS)-bit counter that points to the
// way filled longest ago. It moves on a refill only; a hit changes nothing.
// The cache fills the empty ways in order 0..WAYS-1 before it asks for a
// victim, so the counter always follows the real order of the refills.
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
        localparam int WB = $clog2(W);

        logic [WB-1:0] cnt [0:SETS-1];

        integer s;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++)
                    cnt[s] <= '0;
            end else if (alloc_valid)
                cnt[alloc_set] <= cnt[alloc_set] + 1'b1;
        end

        assign victim_way = cnt[query_set];

        wire _unused_touch = &{1'b0, touch_valid, touch_set, touch_way};

    end
    endgenerate

endmodule
