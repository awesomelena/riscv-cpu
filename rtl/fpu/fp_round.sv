module fp_round
    import fpu_pkg::*;
#(
    parameter int FLEN = 64
) (
    input  logic                d,
    input  logic [2:0]          rm,
    input  logic                sign,
    input  logic signed [13:0]  er,
    input  logic [54:0]         k55,
    input  logic                sty,
    input  logic                lim,
    input  logic                by1,
    output logic [FLEN-1:0]     result,
    output logic [4:0]          flags
);
    localparam bit HAS_D = (FLEN == 64);
    typedef logic signed [13:0] exp_t;

    function automatic logic [FLEN-1:0] pack(input logic dd, input logic s,
                                             input logic [10:0] field, input logic [51:0] frac);
        logic [63:0] r;
        if (HAS_D && dd) r = {s, field, frac};
        else             r = {32'hFFFF_FFFF, s, field[7:0], frac[22:0]};
        return r[FLEN-1:0];
    endfunction

    logic        dd;
    logic [52:0] mant;
    logic        g, rr, st, rest, inc, inc_full, inexact, ovf, tiny_after, to_inf;
    logic        ones, ones_low, carry, sub2norm;
    logic [53:0] mr, ulp;
    logic [51:0] frac;
    exp_t        emax;
    logic [10:0] field0, field1, field;
    always_comb begin
        dd = HAS_D && d;
        if (dd) begin
            mant     = k55[54:2];
            g        = k55[1];
            rr       = k55[0];
            st       = sty;
            ulp      = 54'd1;
            ones     = &k55[54:2];
            ones_low = &k55[53:2];
            emax     = exp_t'(1023);
        end else begin
            mant     = {k55[54:31], 29'd0};
            g        = k55[30];
            rr       = k55[29];
            st       = sty || (k55[28:0] != '0);
            ulp      = 54'd1 << 29;
            ones     = &k55[54:31];
            ones_low = &k55[53:31];
            emax     = exp_t'(127);
        end
        rest     = rr || st;
        inc      = round_up(rm, sign, dd ? mant[0] : mant[29], g, rest);
        inexact  = g || rest;
        carry    = ones && inc;
        sub2norm = lim && ones_low && inc;
        ovf      = !lim && ((er > emax) || ((er == emax) && carry));
        field0   = 11'(er + (dd ? exp_t'(1023) : exp_t'(127)));
        field1   = 11'(er + (dd ? exp_t'(1024) : exp_t'(128)));
        field    = lim ? 11'(sub2norm) : (carry ? field1 : field0);
        if (dd) inc_full = (&{mant[51:0],  g}) && round_up(rm, sign, g, rr, st);
        else    inc_full = (&{mant[51:29], g}) && round_up(rm, sign, g, rr, st);
        tiny_after = lim && !(by1 && inc_full);
        to_inf   = (rm == RM_RNE) || (rm == RM_RMM) ||
                   ((rm == RM_RUP) && !sign) || ((rm == RM_RDN) && sign);
        mr       = {1'b0, mant} + (inc ? ulp : 54'd0);
        frac     = carry ? 52'd0 : mr[51:0];
        flags    = '0;
        if (ovf) begin
            result = to_inf ? pack(dd, sign, dd ? 11'h7FF : 11'h0FF, 52'd0)
                            : (dd ? pack(1'b1, sign, 11'h7FE, {52{1'b1}})
                                  : pack(1'b0, sign, 11'h0FE, {29'd0, {23{1'b1}}}));
            flags[FF_OF] = 1'b1;
            flags[FF_NX] = 1'b1;
        end else begin
            result = dd ? pack(1'b1, sign, field, frac)
                        : pack(1'b0, sign, field, {29'd0, frac[51:29]});
            flags[FF_NX] = inexact;
            flags[FF_UF] = inexact && tiny_after;
        end
    end
endmodule
