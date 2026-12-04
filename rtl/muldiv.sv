module muldiv #(
    parameter bit HAS_MUL = 1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic [2:0]  funct3,
    input  logic [31:0] a,
    input  logic [31:0] b,
    output logic        busy,
    output logic        done,
    output logic [31:0] result
);

typedef enum logic [2:0] {
    IDLE,
    MUL1,
    MUL2,
    DIV_SETUP,
    DIV_ALIGN,
    DIV_RUN,
    DIV_FIXUP,
    DONE
} state_e;

state_e state;

logic [31:0] op_a, op_b;
logic [2:0]  f3;

logic               a_is_signed, b_is_signed;
logic signed [32:0] a_ext, b_ext;
logic signed [65:0] prod;
logic signed [65:0] prod_reg;

logic        is_signed_div;
logic [31:0] abs_a, abs_b;
logic [31:0] ua_q, ub_q;
logic [5:0]  lza_q, lzb_q;
logic        quot_neg, rem_neg;
logic        div_by_zero, overflow;
logic [5:0]  n_al;
logic [4:0]  s_al;
logic        a_lt_b;
logic [31:0] d1_al;
logic [33:0] p_reg;
logic [33:0] d1_reg, d2_reg, d3_reg;
logic [31:0] q_reg;
logic [3:0]  steps;
logic [34:0] t1, t2, t3;
logic [31:0] final_quot, final_rem;

logic [31:0] out_reg;

assign busy = (state != IDLE);
assign done = (state == DONE);
assign result = out_reg;

assign a_is_signed = (f3 == 3'b001) || (f3 == 3'b010);
assign b_is_signed = (f3 == 3'b001);
assign a_ext = $signed({a_is_signed ? op_a[31] : 1'b0, op_a});
assign b_ext = $signed({b_is_signed ? op_b[31] : 1'b0, op_b});
assign prod = HAS_MUL ? a_ext * b_ext : 66'sd0;

function automatic logic [5:0] lzc32(input logic [31:0] v);
    integer i;
    begin
        lzc32 = 6'd32;
        for (i = 0; i < 32; i = i + 1) if (v[i]) lzc32 = 6'd31 - i[5:0];
    end
endfunction

assign is_signed_div = ~f3[0];
assign abs_a = (is_signed_div && op_a[31]) ? -op_a : op_a;
assign abs_b = (is_signed_div && op_b[31]) ? -op_b : op_b;

assign a_lt_b = (ua_q < ub_q);
assign n_al   = lzb_q - lza_q;
assign s_al   = {n_al[4:1], 1'b0};
assign d1_al  = ub_q << s_al;

assign t1 = {1'b0, p_reg} - {1'b0, d1_reg};
assign t2 = {1'b0, p_reg} - {1'b0, d2_reg};
assign t3 = {1'b0, p_reg} - {1'b0, d3_reg};

assign final_quot = quot_neg ? -q_reg : q_reg;
assign final_rem  = rem_neg ? -p_reg[31:0] : p_reg[31:0];

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        out_reg <= 32'h0;
    end else begin
        case (state)
            IDLE: begin
                if (start) begin
                    if (HAS_MUL && funct3[2] == 1'b0) state <= MUL1;
                    else state <= DIV_SETUP;
                end
            end

            MUL1: state <= MUL2;

            MUL2: begin
                out_reg <= (f3 == 3'b000) ? prod_reg[31:0] : prod_reg[63:32];
                state <= DONE;
            end

            DIV_SETUP: state <= DIV_ALIGN;

            DIV_ALIGN: begin
                if (div_by_zero) begin
                    out_reg <= f3[1] ? op_a : 32'hFFFF_FFFF;
                    state <= DONE;
                end else if (overflow) begin
                    out_reg <= f3[1] ? 32'h0 : 32'h8000_0000;
                    state <= DONE;
                end else if (a_lt_b) begin
                    out_reg <= f3[1] ? op_a : 32'h0;
                    state <= DONE;
                end else begin
                    state <= DIV_RUN;
                end
            end

            DIV_RUN: begin
                if (steps == 4'd0) state <= DIV_FIXUP;
            end

            DIV_FIXUP: begin
                if (f3[1] == 1'b1) out_reg <= final_rem;
                else out_reg <= final_quot;
                state <= DONE;
            end

            DONE: begin
                state <= IDLE;
            end

            default: state <= IDLE;
        endcase
    end
end

always_ff @(posedge clk) begin
    if (state == IDLE && start) begin
        op_a <= a;
        op_b <= b;
        f3   <= funct3;
    end

    if (state == MUL1)
        prod_reg <= prod;

    if (state == DIV_SETUP) begin
        ua_q        <= abs_a;
        ub_q        <= abs_b;
        lza_q       <= lzc32(abs_a);
        lzb_q       <= lzc32(abs_b);
        quot_neg    <= is_signed_div & (op_a[31] ^ op_b[31]);
        rem_neg     <= is_signed_div & op_a[31];
        div_by_zero <= (op_b == 32'h0);
        overflow    <= is_signed_div && (op_a == 32'h8000_0000) && (op_b == 32'hFFFF_FFFF);
    end

    if (state == DIV_ALIGN) begin
        p_reg  <= {2'b0, ua_q};
        d1_reg <= {2'b0, d1_al};
        d2_reg <= {1'b0, d1_al, 1'b0};
        d3_reg <= {2'b0, d1_al} + {1'b0, d1_al, 1'b0};
        q_reg  <= 32'h0;
        steps  <= s_al[4:1];
    end

    if (state == DIV_RUN) begin
        if (!t3[34]) begin
            p_reg <= t3[33:0];  q_reg <= {q_reg[29:0], 2'd3};
        end else if (!t2[34]) begin
            p_reg <= t2[33:0];  q_reg <= {q_reg[29:0], 2'd2};
        end else if (!t1[34]) begin
            p_reg <= t1[33:0];  q_reg <= {q_reg[29:0], 2'd1};
        end else begin
            q_reg <= {q_reg[29:0], 2'd0};
        end
        d1_reg <= d1_reg >> 2;
        d2_reg <= d2_reg >> 2;
        d3_reg <= d3_reg >> 2;
        if (steps != 4'd0) steps <= steps - 4'd1;
    end
end

endmodule
