module fpu_top
    import riscv_pkg::*;
#(
    parameter int FLEN = 64
) (
    input  logic            clk,
    input  logic            rst_n,

    input  logic            hold,

    input  logic            issue,
    input  fp_unit_e        unit,
    input  logic [3:0]      op,
    input  logic            fmt,
    input  logic [2:0]      rm,
    input  logic [FLEN-1:0] a, b, c,
    input  logic [31:0]     x,
    input  logic [4:0]      rd,
    input  logic            rd_fp,

    input  fp_unit_e        chk_unit,
    input  logic            chk_fmt,
    input  logic            chk_rd_fp,
    output logic            slot_busy,
    output logic [31:0]     busy,
    output logic            empty,

    input  logic            ld_issue,
    input  logic [4:0]      ld_rd,
    input  logic            ld_done,
    input  logic [4:0]      ld_done_rd,

    output logic            wb_we,
    output logic [4:0]      wb_rd,
    output logic [FLEN-1:0] wb_data,

    output logic [31:0]     int_res,

    output logic [4:0]      flags,
    output logic            dirty
);
    import fpu_pkg::*;

    localparam bit HAS_D  = (FLEN == 64);
    localparam int L_FMA  = 8;
    localparam int L_MISC = 3;
    localparam int L_DS   = 20;
    localparam int L_DD   = 34;
    localparam int RW     = L_DD + 1;

    initial begin
        if (FP_FMA_ADD != FMA_ADD || FP_FMA_SUB != FMA_SUB || FP_FMA_MUL != FMA_MUL ||
            FP_FMA_MADD != FMA_MADD || FP_FMA_MSUB != FMA_MSUB || FP_FMA_NMSUB != FMA_NMSUB ||
            FP_FMA_NMADD != FMA_NMADD ||
            FP_MISC_SGNJ != MISC_SGNJ || FP_MISC_SGNJN != MISC_SGNJN || FP_MISC_SGNJX != MISC_SGNJX ||
            FP_MISC_MIN != MISC_MIN || FP_MISC_MAX != MISC_MAX || FP_MISC_EQ != MISC_EQ ||
            FP_MISC_LT != MISC_LT || FP_MISC_LE != MISC_LE || FP_MISC_CLASS != MISC_CLASS ||
            FP_MISC_MVXW != MISC_MVXW || FP_MISC_MVWX != MISC_MVWX || FP_MISC_CVTW != MISC_CVTW ||
            FP_MISC_CVTWU != MISC_CVTWU || FP_MISC_CVTFW != MISC_CVTFW ||
            FP_MISC_CVTFWU != MISC_CVTFWU || FP_MISC_CVTFF != MISC_CVTFF)
            $fatal(1, "fpu_top: riscv_pkg's FP operation codes differ from fpu_pkg's");
    end

    logic iss, ldi, ldd;
    assign iss = issue    && !hold;
    assign ldi = ld_issue && !hold;
    assign ldd = ld_done  && !hold;
    logic iss_fma, iss_div, iss_misc;
    assign iss_fma  = iss && (unit == FPU_FMA);
    assign iss_div  = iss && (unit == FPU_DIV);
    assign iss_misc = iss && (unit == FPU_MISC);

    logic            fma_v, div_v, mfp_v, mint_v, div_ready;
    logic [FLEN-1:0] fma_r, div_r, mfp_r;
    logic [4:0]      fma_f, div_f, mfp_f, mint_f_d, mint_f;
    logic [4:0]      fma_t, div_t, mfp_t, mint_t;
    logic [31:0]     mint_r, mint_r_d;

    fp_fma #(.FLEN(FLEN), .TAGW(5)) u_fma (
        .clk(clk), .rst_n(rst_n),
        .in_valid(iss_fma), .in_op(op[2:0]), .in_fmt(fmt), .in_rm(rm),
        .in_a(a), .in_b(b), .in_c(c), .in_tag(rd),
        .out_valid(fma_v), .out_result(fma_r), .out_flags(fma_f), .out_tag(fma_t));

    fp_divsqrt #(.FLEN(FLEN), .TAGW(5)) u_div (
        .clk(clk), .rst_n(rst_n),
        .in_valid(iss_div), .in_ready(div_ready), .in_sqrt(op[0]), .in_fmt(fmt), .in_rm(rm),
        .in_a(a), .in_b(b), .in_tag(rd),
        .out_valid(div_v), .out_result(div_r), .out_flags(div_f), .out_tag(div_t));

    fp_misc #(.FLEN(FLEN), .TAGW(5)) u_misc (
        .clk(clk), .rst_n(rst_n),
        .in_valid(iss_misc), .in_op(op), .in_fmt(fmt), .in_rm(rm),
        .in_a(a), .in_b(b), .in_x(x), .in_tag(rd),
        .out_int_valid(mint_v), .out_int(mint_r), .out_int_flags(mint_f), .out_int_tag(mint_t),
        .out_int_d(mint_r_d), .out_int_flags_d(mint_f_d),
        .out_fp_valid(mfp_v), .out_fp(mfp_r), .out_fp_flags(mfp_f), .out_fp_tag(mfp_t));

    assign wb_we   = fma_v || div_v || mfp_v;
    assign wb_rd   = fma_v ? fma_t : (div_v ? div_t : mfp_t);
    assign wb_data = fma_v ? fma_r : (div_v ? div_r : mfp_r);

    logic int_pend;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) int_pend <= 1'b0;
        else        int_pend <= hold ? 1'b0 : (issue && (unit == FPU_MISC) && !rd_fp);
    end
    assign int_res = mint_r_d;

    assign flags = (fma_v ? fma_f : 5'd0) | (div_v ? div_f : 5'd0) | (mfp_v ? mfp_f : 5'd0)
                 | (int_pend ? mint_f_d : 5'd0);
    assign dirty = (iss && rd_fp) || ldi;

    function automatic int lat(input fp_unit_e u, input logic d);
        case (u)
            FPU_FMA:  lat = L_FMA;
            FPU_MISC: lat = L_MISC;
            FPU_DIV:  lat = (HAS_D && d) ? L_DD : L_DS;
            default:  lat = 0;
        endcase
    endfunction
    logic [RW-1:0] resv;
    logic [RW-1:0] resv_set;
    always_comb begin
        resv_set = '0;
        if (issue && rd_fp) resv_set[lat(unit, fmt) - 1] = 1'b1;
    end
    (* keep = "true" *) logic [RW-1:0] resv_adv;
    assign resv_adv = (resv >> 1) | resv_set;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) resv <= '0;
        else        resv <= hold ? (resv >> 1) : resv_adv;
    end
    assign slot_busy = (chk_rd_fp && (chk_unit == FPU_FMA || chk_unit == FPU_MISC || chk_unit == FPU_DIV)
                        && resv[lat(chk_unit, chk_fmt)])
                    || ((chk_unit == FPU_DIV) && !div_ready);

    (* keep = "true" *) logic [31:0] busy_hold, busy_adv;
    always_comb begin
        busy_hold = busy;
        if (wb_we) busy_hold[wb_rd] = 1'b0;
        busy_adv = busy_hold;
        if (ld_done)          busy_adv[ld_done_rd] = 1'b0;
        if (issue && rd_fp)   busy_adv[rd]         = 1'b1;
        if (ld_issue)         busy_adv[ld_rd]      = 1'b1;
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) busy <= '0;
        else        busy <= hold ? busy_hold : busy_adv;
    end
    assign empty = (busy == 32'd0) && (resv == '0) && div_ready && !int_pend;

`ifndef SYNTHESIS
    always_ff @(posedge clk) if (rst_n) begin
        if ((fma_v + div_v + mfp_v) > 1)
            $fatal(1, "fpu_top: two units write back in one cycle (reservation broken)");
        if (wb_we !== resv[0])
            $fatal(1, "fpu_top: a write-back (%b) where the reservation says %b - a latency constant is wrong",
                   wb_we, resv[0]);
        if (iss && rd_fp && resv[lat(unit, fmt)])
            $fatal(1, "fpu_top: issued into a booked write-back slot");
        if (iss_div && !div_ready)
            $fatal(1, "fpu_top: FDIV/FSQRT issued while the unit is busy");
        if (iss && rd_fp && busy[rd])
            $fatal(1, "fpu_top: issued to f%0d while it is busy (WAW)", rd);
        if (ldi && busy[ld_rd])
            $fatal(1, "fpu_top: FP load issued to f%0d while it is busy (WAW)", ld_rd);
        if (wb_we && !busy[wb_rd])
            $fatal(1, "fpu_top: a write-back to f%0d, which is not busy", wb_rd);
        if (ldd && !busy[ld_done_rd])
            $fatal(1, "fpu_top: an FP load's write to f%0d, which is not busy", ld_done_rd);
        if (iss && (unit == FPU_LOAD || unit == FPU_STORE || unit == FPU_NONE))
            $fatal(1, "fpu_top: issue of a non-unit FP instruction");
    end
`endif
endmodule
