module fp_divsqrt
    import fpu_pkg::*;
#(
    parameter int FLEN = 64,
    parameter int TAGW = 8
) (
    input  logic            clk,
    input  logic            rst_n,
    input  logic            in_valid,
    output logic            in_ready,
    input  logic            in_sqrt,
    input  logic            in_fmt,
    input  logic [2:0]      in_rm,
    input  logic [FLEN-1:0] in_a,
    input  logic [FLEN-1:0] in_b,
    input  logic [TAGW-1:0] in_tag,
    output logic            out_valid,
    output logic [FLEN-1:0] out_result,
    output logic [4:0]      out_flags,
    output logic [TAGW-1:0] out_tag
);
    localparam bit HAS_D = (FLEN == 64);
    localparam int P    = HAS_D ? 53 : 24;
    localparam int NMAX = HAS_D ? 28 : 14;
    localparam int QW   = 2 * NMAX;
    localparam int RW   = P + 10;
    localparam int XW   = 14;
    localparam int LPW  = $clog2(P + 1);
    localparam int B0   = (P % 2 == 1) ? 0 : 1;
    localparam int KS   = (4*NMAX - 1 - P - B0) / 2;
    localparam int XRW  = 4 * NMAX - 2 * KS;

    typedef logic signed [XW-1:0] exp_t;
    typedef struct packed {
        logic         s;
        logic [P-1:0] sig;
        exp_t         e;
        logic         zero, sub, inf, nan, snan;
    } unp_t;

    function automatic unp_t unpack(input logic [FLEN-1:0] x, input logic fmt_d);
        unp_t        u;
        logic [63:0] x64;
        logic [10:0] e11;
        logic [7:0]  e8;
        logic [52:0] t;
        logic        ez, eo, fz, boxed;
        x64   = {{(64-FLEN){1'b1}}, x};
        boxed = &x64[63:32];
        u     = '0;
        if (HAS_D && fmt_d) begin
            e11    = x64[62:52];
            ez     = (e11 == 11'd0);
            eo     = (e11 == 11'h7FF);
            fz     = (x64[51:0] == 52'd0);
            u.s    = x64[63];
            t      = {!ez, x64[51:0]};
            u.e    = exp_t'(ez ? 11'd1 : e11) - exp_t'(1023);
            u.snan = eo && !fz && !x64[51];
        end else begin
            e8     = x64[30:23];
            ez     = (e8 == 8'd0);
            eo     = (e8 == 8'hFF);
            fz     = (x64[22:0] == 23'd0);
            u.s    = x64[31];
            t      = {!ez, x64[22:0], 29'd0};
            u.e    = exp_t'(ez ? 8'd1 : e8) - exp_t'(127);
            u.snan = eo && !fz && !x64[22];
        end
        u.sig  = t[52 -: P];
        u.zero = ez && fz;
        u.sub  = ez && !fz;
        u.inf  = eo && fz;
        u.nan  = eo && !fz;
        if (HAS_D && !fmt_d && !boxed) begin
            u     = '0;
            u.nan = 1'b1;
        end
        return u;
    endfunction

    function automatic logic [FLEN-1:0] pack(input logic d, input logic s,
                                             input logic [10:0] field, input logic [51:0] frac);
        logic [63:0] r;
        if (HAS_D && d) r = {s, field, frac};
        else            r = {32'hFFFF_FFFF, s, field[7:0], frac[22:0]};
        return r[FLEN-1:0];
    endfunction

    function automatic logic [FLEN-1:0] canonical_nan(input logic d);
        return (HAS_D && d) ? pack(1'b1, 1'b0, 11'h7FF, 52'h8_0000_0000_0000)
                            : pack(1'b0, 1'b0, 11'h0FF, {29'd0, 23'h40_0000});
    endfunction
    function automatic logic [FLEN-1:0] infinity(input logic d, input logic s);
        return pack(d, s, (HAS_D && d) ? 11'h7FF : 11'h0FF, 52'd0);
    endfunction
    function automatic logic [FLEN-1:0] zero_v(input logic d, input logic s);
        return pack(d, s, 11'd0, 52'd0);
    endfunction

    typedef enum logic [2:0] {S_IDLE, S_NORM, S_PREP, S_ITER, S_POST1, S_POST2, S_ROUND} st_e;
    st_e             st;
    logic [5:0]      cnt;
    logic            outv;
    logic            acc;
    assign in_ready = (st == S_IDLE);
    assign acc      = in_valid && in_ready;

    logic            sq, dq, sign_q;
    logic [2:0]      rm_q;
    logic [TAGW-1:0] tag_q;
    logic            spec_q;
    logic [FLEN-1:0] spec_res_q;
    logic [4:0]      spec_fl_q;
    logic [P-1:0]    siga_q, sigb_q, sigra_q, sigrb_q;
    exp_t            ea_q, eb_q, era_q, erb_q;
    logic [LPW-1:0]  lza_q, lzb_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st   <= S_IDLE;
            cnt  <= '0;
            outv <= 1'b0;
        end else begin
            outv <= 1'b0;
            case (st)
                S_IDLE:  if (acc) st <= S_NORM;
                S_NORM:  st <= S_PREP;
                S_PREP:  begin st <= S_ITER; cnt <= (HAS_D && dq) ? 6'(28) : 6'(14); end
                S_ITER:  begin cnt <= cnt - 6'd1; if (cnt == 6'd1) st <= S_POST1; end
                S_POST1: st <= S_POST2;
                S_POST2: st <= S_ROUND;
                S_ROUND: begin st <= S_IDLE; outv <= 1'b1; end
                default: st <= S_IDLE;
            endcase
        end
    end
    assign out_valid = outv;

    unp_t ua, ub;
    logic fmt_d;
    logic spec;
    logic [FLEN-1:0] spec_res;
    logic [4:0] spec_fl;
    logic [LPW-1:0] lza, lzb;
    fp_lzc #(.W(P)) u_lza (.x(ua.sig), .cnt(lza));
    fp_lzc #(.W(P)) u_lzb (.x(ub.sig), .cnt(lzb));
    always_comb begin
        fmt_d = HAS_D && in_fmt;
        ua    = unpack(in_a, fmt_d);
        ub    = unpack(in_b, fmt_d);
        spec_fl  = '0;
        spec     = 1'b1;
        spec_res = '0;
        if (in_sqrt) begin
            if (ua.nan) begin
                spec_res = canonical_nan(fmt_d);
                spec_fl[FF_NV] = ua.snan;
            end else if (ua.s && !ua.zero) begin
                spec_res = canonical_nan(fmt_d);
                spec_fl[FF_NV] = 1'b1;
            end else if (ua.zero) spec_res = zero_v(fmt_d, ua.s);
            else if (ua.inf)      spec_res = infinity(fmt_d, 1'b0);
            else                  spec = 1'b0;
        end else begin
            if (ua.nan || ub.nan) begin
                spec_res = canonical_nan(fmt_d);
                spec_fl[FF_NV] = ua.snan || ub.snan;
            end else if ((ua.zero && ub.zero) || (ua.inf && ub.inf)) begin
                spec_res = canonical_nan(fmt_d);
                spec_fl[FF_NV] = 1'b1;
            end else if (ua.inf || ub.zero) begin
                spec_res = infinity(fmt_d, ua.s ^ ub.s);
                spec_fl[FF_DZ] = ub.zero && !ua.inf;
            end else if (ua.zero || ub.inf)
                spec_res = zero_v(fmt_d, ua.s ^ ub.s);
            else spec = 1'b0;
        end
    end

    always_ff @(posedge clk) begin
        if (in_ready) begin
            sq         <= in_sqrt;
            dq         <= fmt_d;
            rm_q       <= in_rm;
            tag_q      <= in_tag;
            sign_q     <= in_sqrt ? 1'b0 : (ua.s ^ ub.s);
            spec_q     <= spec;
            spec_res_q <= spec_res;
            spec_fl_q  <= spec_fl;
            sigra_q    <= ua.sig;
            sigrb_q    <= ub.sig;
            era_q      <= ua.e;
            erb_q      <= ub.e;
            lza_q      <= lza;
            lzb_q      <= lzb;
        end
        if (st == S_NORM) begin
            siga_q <= sigra_q << lza_q;
            sigb_q <= sigrb_q << lzb_q;
            ea_q   <= era_q - exp_t'(lza_q);
            eb_q   <= erb_q - exp_t'(lzb_q);
        end
    end

    logic [RW-1:0]   R, D1, D2, D3;
    logic [QW-1:0]   Q;
    logic [QW+2:0]   Q3p1;
    logic [XRW+3:0]  X;
    exp_t            ex_q;

    logic            s_odd;
    exp_t            ex0;
    logic [P+1:0]    mrad;
    always_comb begin
        ex0   = ea_q - exp_t'(P - 1) - exp_t'(B0);
        s_odd = ex0[0];
        mrad  = (P+2)'(siga_q) << (B0 + (s_odd ? 1 : 0));
    end

    logic [RW:0]     t1, t2, t3;
    (* keep = "true" *) logic [RW:0]   s1, s2, s3;
    (* keep = "true" *) logic [RW-1:0] T, C1, C2, C3;
    (* keep = "true" *) logic [1:0]    dig;
    logic [RW-1:0]   Rn;
    logic [QW-1:0]   Qn;
    logic [QW+2:0]   Q3n;
    always_comb begin
        if (sq) begin
            T  = (R << 4) | RW'(X[XRW+3 -: 4]);
            C1 = (RW'(Q) << 3) | RW'(1);
            C2 = (RW'(Q) << 4) | RW'(4);
            C3 = (RW'(Q3p1) << 3) | RW'(1);
        end else begin
            T  = R << 2;
            C1 = D1;
            C2 = D2;
            C3 = D3;
        end
        s1  = {1'b0, T} - {1'b0, C1};
        s2  = {1'b0, T} - {1'b0, C2};
        s3  = {1'b0, T} - {1'b0, C3};
        dig = !s3[RW] ? 2'd3 : !s2[RW] ? 2'd2 : !s1[RW] ? 2'd1 : 2'd0;
        Rn  = (dig == 2'd3) ? s3[RW-1:0] : (dig == 2'd2) ? s2[RW-1:0] :
              (dig == 2'd1) ? s1[RW-1:0] : T;
        Qn  = {Q[QW-3:0], dig};
        case (dig)
            2'd0:    Q3n = (Q3p1 << 2) - (QW+3)'(3);
            2'd1:    Q3n = (Q3p1 << 2);
            2'd2:    Q3n = (Q3p1 << 2) + (QW+3)'(3);
            default: Q3n = (Q3p1 << 2) + (QW+3)'(6);
        endcase
    end

    always_ff @(posedge clk) begin
        if (st == S_PREP) begin
            Q    <= '0;
            Q3p1 <= (QW+3)'(1);
            if (sq) begin
                R  <= '0;
                X  <= {mrad[XRW-1:0], 4'b0000};
            end else begin
                R  <= RW'(siga_q);
                D1 <= RW'(sigb_q) << 1;
                D2 <= RW'(sigb_q) << 2;
                D3 <= (RW'(sigb_q) << 1) + (RW'(sigb_q) << 2);
            end
            ex_q <= ex0 - exp_t'(s_odd);
        end else if (st == S_ITER) begin
            R    <= Rn;
            Q    <= Qn;
            Q3p1 <= Q3n;
            X    <= X << 4;
        end
    end

    logic [55:0]  k56;
    logic         hi;
    logic [54:0]  k55a;
    logic         sta;
    exp_t         emsb, emin;
    logic [5:0]   nst;
    always_comb begin
        nst  = (HAS_D && dq) ? 6'd28 : 6'd14;
        k56  = 56'(Q) << (56 - 2 * nst);
        hi   = sq ? 1'b1 : k56[55];
        k55a = hi ? k56[55:1] : k56[54:0];
        sta  = (R != '0) || (hi && k56[0]);
        emsb = sq ? exp_t'(2*NMAX - 1 - KS) + (ex_q >>> 1)
                  : ea_q - eb_q - exp_t'(!hi);
        emin = (HAS_D && dq) ? exp_t'(-1022) : exp_t'(-126);
    end

    logic [54:0] k55b;
    logic        stb, limb, by1b;
    exp_t        erb;
    logic [5:0]  shb;
    always_ff @(posedge clk) begin
        if (st == S_POST1) begin
            k55b <= k55a;
            stb  <= sta;
            limb <= (emsb < emin);
            by1b <= (emsb == emin - exp_t'(1));
            erb  <= (emsb < emin) ? emin : emsb;
            shb  <= (emsb < emin) ? ((emin - emsb > exp_t'(56)) ? 6'd56 : 6'(emin - emsb)) : 6'd0;
        end
    end

    logic [54:0] k55c;
    logic        stc, limc, by1c;
    exp_t        erc;
    always_ff @(posedge clk) begin
        if (st == S_POST2) begin
            k55c <= k55b >> shb;
            stc  <= stb || ((k55b & ((55'd1 << shb) - 55'd1)) != '0);
            limc <= limb;
            by1c <= by1b;
            erc  <= erb;
        end
    end

    logic [FLEN-1:0] rres;
    logic [4:0]      rfl;
    fp_round #(.FLEN(FLEN)) u_round (
        .d(dq), .rm(rm_q), .sign(sign_q), .er(erc), .k55(k55c), .sty(stc),
        .lim(limc), .by1(by1c), .result(rres), .flags(rfl));

    always_ff @(posedge clk) begin
        if (st == S_ROUND) begin
            out_result <= spec_q ? spec_res_q : rres;
            out_flags  <= spec_q ? spec_fl_q  : rfl;
            out_tag    <= tag_q;
        end
    end

endmodule
