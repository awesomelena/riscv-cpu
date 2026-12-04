module policy_random #(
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
    localparam int WB = (W > 1) ? $clog2(W) : 1;

    generate
    if (W == 1) begin : g_dm
        assign victim_way = '0;
        wire _unused = &{1'b0, touch_valid, alloc_valid,
                         touch_set, touch_way, alloc_set, alloc_way,
                         query_set, clk, rst_n};
    end else begin : g_assoc

        logic [15:0] lfsr;
        localparam logic [15:0] TAPS = 16'hB400;
        localparam logic [15:0] SEED = 16'hACE1;

        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                lfsr <= SEED;
            end else begin
                if (lfsr[0]) lfsr <= (lfsr >> 1) ^ TAPS;
                else         lfsr <= (lfsr >> 1);
            end
        end

        assign victim_way = lfsr[WB-1:0];

        wire _unused = &{1'b0, touch_valid, alloc_valid,
                         touch_set, touch_way, alloc_set, alloc_way,
                         query_set};
    end
    endgenerate

endmodule
