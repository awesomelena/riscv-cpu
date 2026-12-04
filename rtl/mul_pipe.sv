module mul_pipe
  import riscv_pkg::*;
(
    input  logic        clk,
    input  logic        load,
    input  logic [2:0]  funct3,
    input  logic        zb,
    input  zb_op_e      zb_op,
    input  logic [31:0] a,
    input  logic [31:0] b,
    output logic [31:0] result,
    output logic [31:0] prod_lo,
    output logic [31:0] prod_hi,
    output logic [31:0] zb_res,
    output logic        is_hi,
    output logic        is_zb
);
    logic signed [32:0] a_q, b_q;
    logic               hi_q, zb_q;
    zb_op_e             zb_op_q;

    always_ff @(posedge clk) begin
        if (load) begin
            a_q     <= $signed({((funct3 == 3'b001) || (funct3 == 3'b010)) ? a[31] : 1'b0, a});
            b_q     <= $signed({(funct3 == 3'b001) ? b[31] : 1'b0, b});
            hi_q    <= (funct3 != 3'b000);
            zb_q    <= zb;
            zb_op_q <= zb_op;
        end
    end

    logic signed [57:0] p_al;
    logic signed [41:0] p_ah;
    assign p_al = $signed({1'b0, a_q[23:0]}) * b_q;
    assign p_ah = $signed(a_q[32:24]) * b_q;
    logic [20:0] s_mid;
    assign s_mid = {1'b0, p_al[43:24]} + {1'b0, p_ah[19:0]};
    logic [19:0] p_up;
    assign p_up = {{6{p_al[57]}}, p_al[57:44]};
    (* keep = "true" *) logic [19:0] s_hi0, s_hi1;
    assign s_hi0 = p_up + p_ah[39:20];
    assign s_hi1 = p_up - ~p_ah[39:20];
    logic [19:0] s_hi;
    assign s_hi = s_mid[20] ? s_hi1 : s_hi0;
    assign prod_lo = {s_mid[7:0], p_al[23:0]};
    assign prod_hi = {s_hi, s_mid[19:8]};
`ifndef SYNTHESIS
    logic signed [65:0] prod_ref;
    logic               ops_v = 1'b0;
    assign prod_ref = a_q * b_q;
    always_ff @(posedge clk) begin
        if (load) ops_v <= 1'b1;
        if (ops_v && ({prod_hi, prod_lo} !== prod_ref[63:0]))
            $fatal(1, "SHADOW: lever 26 product %016h, a*b %016h (a %09h b %09h)",
                   {prod_hi, prod_lo}, prod_ref[63:0], a_q, b_q);
    end
`endif

    logic [31:0] za, zbv;
    assign za  = a_q[31:0];
    assign zbv = b_q[31:0];
    logic [31:0] zc;
    logic [5:0]  n_lz, n_pop;
    integer i;
    always_comb begin
        for (i = 0; i < 32; i = i + 1) zc[i] = (zb_op_q == ZB_CTZ) ? za[31 - i] : za[i];
        n_lz = 6'd32;
        for (i = 0; i < 32; i = i + 1) if (zc[i]) n_lz = 6'd31 - i[5:0];
        n_pop = 6'd0;
        for (i = 0; i < 32; i = i + 1) n_pop = n_pop + {5'd0, za[i]};
    end
    logic [4:0]  sh, ramt;
    assign sh   = zbv[4:0];
    assign ramt = (zb_op_q == ZB_ROL) ? (5'd0 - sh) : sh;
    logic [63:0] rot;
    assign rot  = {za, za} >> ramt;
    logic        zsgn, zlt;
    assign zsgn = (zb_op_q == ZB_MIN) || (zb_op_q == ZB_MAX);
    assign zlt  = {za[31] ^ zsgn, za[30:0]} < {zbv[31] ^ zsgn, zbv[30:0]};
    logic [31:0] zsh, zsum;
    always_comb begin
        case (zb_op_q)
            ZB_SH1ADD: zsh = {za[30:0], 1'b0};
            ZB_SH2ADD: zsh = {za[29:0], 2'b0};
            default:   zsh = {za[28:0], 3'b0};
        endcase
    end
    assign zsum = zsh + zbv;
    logic [31:0] zres;
    always_comb begin
        case (zb_op_q)
            ZB_CLZ:  zres = {26'd0, n_lz};
            ZB_CTZ:  zres = {26'd0, n_lz};
            ZB_CPOP: zres = {26'd0, n_pop};
            ZB_MIN:  zres = zlt ? za : zbv;
            ZB_MINU: zres = zlt ? za : zbv;
            ZB_MAX:  zres = zlt ? zbv : za;
            ZB_MAXU: zres = zlt ? zbv : za;
            ZB_ROL:  zres = rot[31:0];
            ZB_ROR:  zres = rot[31:0];
            ZB_ORCB: zres = {{8{|za[31:24]}}, {8{|za[23:16]}}, {8{|za[15:8]}}, {8{|za[7:0]}}};
            ZB_REV8: zres = {za[7:0], za[15:8], za[23:16], za[31:24]};
            ZB_ANDN: zres = za & ~zbv;
            ZB_ORN:  zres = za | ~zbv;
            ZB_XNOR: zres = ~(za ^ zbv);
            ZB_SH1ADD: zres = zsum;
            ZB_SH2ADD: zres = zsum;
            ZB_SH3ADD: zres = zsum;
            ZB_SEXTB:  zres = {{24{za[7]}},  za[7:0]};
            ZB_SEXTH:  zres = {{16{za[15]}}, za[15:0]};
            default: zres = 32'h0;
        endcase
    end

    assign result = zb_q ? zres : (hi_q ? prod_hi : prod_lo);
    assign zb_res = zres;
    assign is_hi  = hi_q;
    assign is_zb  = zb_q;
endmodule
