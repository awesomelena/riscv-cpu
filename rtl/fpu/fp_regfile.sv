module fp_regfile #(
    parameter int FLEN = 64
) (
    input  logic            clk,
    input  logic            rst_n,
    input  logic [4:0]      ra1, ra2, ra3,
    output logic [FLEN-1:0] rd1, rd2, rd3,
    input  logic            a_we,
    input  logic [4:0]      a_addr,
    input  logic [FLEN-1:0] a_data,
    input  logic            b_we,
    input  logic [4:0]      b_addr,
    input  logic            b_hi,
    input  logic            b_box,
    input  logic [31:0]     b_data
);
    localparam bit HAS_D = (FLEN == 64);

    (* ram_style = "distributed" *) logic [FLEN-1:0] bank_a  [0:31];
    (* ram_style = "distributed" *) logic [31:0]     bank_bl [0:31];
    (* ram_style = "distributed" *) logic [31:0]     bank_bh [0:31];
    logic [31:0] lvt_lo, lvt_hi;

    initial for (int i = 0; i < 32; i++) begin
        bank_a[i]  = '0;
        bank_bl[i] = '0;
        bank_bh[i] = '0;
    end

    always_ff @(posedge clk) begin
        if (a_we) bank_a[a_addr] <= a_data;
        if (b_we && !b_hi)          bank_bl[b_addr] <= b_data;
        if (b_we && (b_hi || b_box)) bank_bh[b_addr] <= b_hi ? b_data : 32'hFFFF_FFFF;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lvt_lo <= '0;
            lvt_hi <= '0;
        end else begin
            if (a_we) begin
                lvt_lo[a_addr] <= 1'b0;
                lvt_hi[a_addr] <= 1'b0;
            end
            if (b_we && !b_hi)           lvt_lo[b_addr] <= 1'b1;
            if (b_we && (b_hi || b_box)) lvt_hi[b_addr] <= 1'b1;
        end
    end

    assign rd1[31:0] = lvt_lo[ra1] ? bank_bl[ra1] : bank_a[ra1][31:0];
    assign rd2[31:0] = lvt_lo[ra2] ? bank_bl[ra2] : bank_a[ra2][31:0];
    assign rd3[31:0] = lvt_lo[ra3] ? bank_bl[ra3] : bank_a[ra3][31:0];
    generate if (HAS_D) begin : g_hi
        assign rd1[FLEN-1:32] = lvt_hi[ra1] ? bank_bh[ra1] : bank_a[ra1][FLEN-1:32];
        assign rd2[FLEN-1:32] = lvt_hi[ra2] ? bank_bh[ra2] : bank_a[ra2][FLEN-1:32];
        assign rd3[FLEN-1:32] = lvt_hi[ra3] ? bank_bh[ra3] : bank_a[ra3][FLEN-1:32];
    end endgenerate

`ifndef SYNTHESIS
    always_ff @(posedge clk) if (rst_n) begin
        if (a_we && b_we && (a_addr == b_addr))
            $fatal(1, "fp_regfile: both write ports write f%0d in one cycle (scoreboard broken)", a_addr);
        if (b_we && b_hi && !HAS_D)
            $fatal(1, "fp_regfile: a high-half write without D");
    end
`endif
endmodule
