module policy_nru #(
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

        logic [W-1:0] ref_bits [0:SETS-1];

        integer s;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (s = 0; s < SETS; s++)
                    ref_bits[s] <= '0;
            end else begin
                if (touch_valid) begin
                    if ((ref_bits[touch_set] | (1 << touch_way)) == {W{1'b1}})
                        ref_bits[touch_set] <= (1 << touch_way);
                    else
                        ref_bits[touch_set] <= ref_bits[touch_set] | (1 << touch_way);
                end else if (alloc_valid) begin
                    if ((ref_bits[alloc_set] | (1 << alloc_way)) == {W{1'b1}})
                        ref_bits[alloc_set] <= (1 << alloc_way);
                    else
                        ref_bits[alloc_set] <= ref_bits[alloc_set] | (1 << alloc_way);
                end
            end
        end

        always_comb begin
            victim_way = '0;
            for (int w = W-1; w >= 0; w--)
                if (!ref_bits[query_set][w])
                    victim_way = w[$clog2(W)-1:0];
        end

`ifndef SYNTHESIS
        always_ff @(posedge clk) begin
            if (rst_n) begin
                assert (ref_bits[0] != {W{1'b1}})
                  else $error("policy_nru: set0 all reference bits set (aging stalled)");
            end
        end
`endif

    end
    endgenerate

endmodule
