module policy_plru #(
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
    localparam int LEVELS = $clog2(W);
    localparam int NODES  = W - 1;

`ifndef SYNTHESIS
    initial begin
        assert ((W & (W-1)) == 0)
          else $fatal(1, "policy_plru: WAYS must be a power of two (tree layout)");
    end
`endif

    generate
    if (W == 1) begin : g_dm
        assign victim_way = '0;
        wire _unused = &{1'b0, touch_valid, touch_set, touch_way,
                         alloc_valid, alloc_set, alloc_way, query_set,
                         clk, rst_n};
    end else begin : g_assoc

        logic [NODES-1:0] tree [0:SETS-1];

        integer un, ud;
        integer vn, vd;
        logic                    upd_valid;
        logic [$clog2(SETS)-1:0] upd_set;
        logic [$clog2(W)-1:0]    upd_way;
        assign upd_valid = touch_valid || alloc_valid;
        assign upd_set   = touch_valid ? touch_set : alloc_set;
        assign upd_way   = touch_valid ? touch_way : alloc_way;

        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                for (int s = 0; s < SETS; s++)
                    tree[s] <= '0;
            end else if (upd_valid) begin
                un = 0;
                for (ud = LEVELS-1; ud >= 0; ud--) begin
                    tree[upd_set][un] <= ~upd_way[ud];
                    un = 2*un + 1 + ((upd_way[ud]) ? 1 : 0);
                end
            end
        end

        always_comb begin
            vn = 0;
            victim_way = '0;
            for (vd = LEVELS-1; vd >= 0; vd--) begin
                victim_way[vd] = tree[query_set][vn];
                vn = 2*vn + 1 + ((tree[query_set][vn]) ? 1 : 0);
            end
        end

    end
    endgenerate

endmodule
