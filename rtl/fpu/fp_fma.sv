module fp_fma
    import fpu_pkg::*;
#(
    parameter int FLEN = 64,
    parameter int TAGW = 8
) (
    input  logic            clk,
    input  logic            rst_n,
    input  logic            in_valid,
    input  logic [2:0]      in_op,
    input  logic            in_fmt,
    input  logic [2:0]      in_rm,
    input  logic [FLEN-1:0] in_a,
    input  logic [FLEN-1:0] in_b,
    input  logic [FLEN-1:0] in_c,
    input  logic [TAGW-1:0] in_tag,
    output logic            out_valid,
    output logic [FLEN-1:0] out_result,
    output logic [4:0]      out_flags,
    output logic [TAGW-1:0] out_tag
);
    localparam bit HAS_D = (FLEN == 64);
    localparam int P   = HAS_D ? 53 : 24;
    localparam int AW  = 3*P + 2;
    localparam int W   = 3*P + 3;
    localparam int XW  = 14;
    localparam int SAW = $clog2(3*P + 4);
    localparam int LW  = $clog2(W + 1);
    localparam int LPW = $clog2(P + 1);
    localparam int LAT = 8;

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
            u      = '0;
            u.nan  = 1'b1;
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

    logic [LAT-1:0] v_pipe;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) v_pipe <= '0;
        else        v_pipe <= {v_pipe[LAT-2:0], in_valid};
    end
    assign out_valid = v_pipe[LAT-1];

    logic [TAGW-1:0] tag_pipe [LAT];
    always_ff @(posedge clk) begin
        tag_pipe[0] <= in_tag;
        for (int i = 1; i < LAT; i++) tag_pipe[i] <= tag_pipe[i-1];
    end
    assign out_tag = tag_pipe[LAT-1];

    typedef struct packed {
        logic             d;
        logic [2:0]       rm;
        logic             sp, sc;
        logic             spec;
        logic [FLEN-1:0]  spec_res;
        logic             spec_nv;
    } ctx_t;

    logic       fmt_d1;
    assign fmt_d1 = HAS_D && in_fmt;

    unp_t ua, ub0, uc0, ub, uc;
    logic is_add, is_mul, neg_p, neg_c;
    always_comb begin
        ua  = unpack(in_a, fmt_d1);
        ub0 = unpack(in_b, fmt_d1);
        uc0 = unpack(in_c, fmt_d1);
        is_add = (in_op == FMA_ADD) || (in_op == FMA_SUB);
        is_mul = (in_op == FMA_MUL);
        neg_p  = (in_op == FMA_NMSUB) || (in_op == FMA_NMADD);
        neg_c  = (in_op == FMA_SUB) || (in_op == FMA_MSUB) || (in_op == FMA_NMADD);
        ub = ub0;
        if (is_add) begin
            ub     = '0;
            ub.sig = P'(1) << (P - 1);
            ub.e   = '0;
        end
        uc = uc0;
        if (is_mul) begin
            uc      = '0;
            uc.zero = 1'b1;
        end
    end

    logic           nsel_a1, nsel_b1;
    logic [LPW-1:0] lza1, lzb1, tzc1;
    exp_t           esum1, dp1;
    fp_lzc #(.W(P))               u_lza (.x(ua.sig), .cnt(lza1));
    fp_lzc #(.W(P))               u_lzb (.x(ub.sig), .cnt(lzb1));
    fp_lzc #(.W(P), .REVERSE(1))  u_tzc (.x(uc.sig), .cnt(tzc1));
    always_comb begin
        nsel_a1 = ua.sub;
        nsel_b1 = !ua.sub && ub.sub;
        esum1   = ua.e + ub.e;
        dp1     = ua.e + ub.e - uc.e + exp_t'(P + 3);
    end

    typedef struct packed {
        logic nan, snan, inf, zero;
    } cls_t;
    logic           d2, sp2, sc2, ismul2;
    logic [2:0]     rm2;
    cls_t           ca2, cb2, cc2;
    logic [P-1:0]   siga2, sigb2, sigc2;
    exp_t           esum2, dp2, ec2;
    logic           czero2, pzero2, nsela2, nselb2;
    logic [LPW-1:0] nlz2, tzc2;
    always_ff @(posedge clk) begin
        d2     <= fmt_d1;
        rm2    <= in_rm;
        sp2    <= ua.s ^ ub.s ^ neg_p;
        sc2    <= uc.s ^ neg_c;
        ismul2 <= is_mul;
        ca2    <= {ua.nan, ua.snan, ua.inf, ua.zero};
        cb2    <= {ub.nan, ub.snan, ub.inf, ub.zero};
        cc2    <= {uc.nan, uc.snan, uc.inf, uc.zero};
        siga2  <= ua.sig;
        sigb2  <= ub.sig;
        sigc2  <= uc.sig;
        esum2  <= esum1;
        dp2    <= dp1;
        ec2    <= uc.e;
        czero2 <= uc.zero;
        pzero2 <= ua.zero || ub.zero;
        nsela2 <= nsel_a1;
        nselb2 <= nsel_b1;
        nlz2   <= nsel_a1 ? lza1 : (nsel_b1 ? lzb1 : '0);
        tzc2   <= tzc1;
    end

    logic nan_any, snan_any, p_inf, inv_mul, inv_add;
    ctx_t c2;
    always_comb begin
        nan_any  = ca2.nan  || cb2.nan  || cc2.nan;
        snan_any = ca2.snan || cb2.snan || cc2.snan;
        p_inf    = ca2.inf  || cb2.inf;
        inv_mul  = (ca2.inf && cb2.zero) || (ca2.zero && cb2.inf);
        inv_add  = p_inf && cc2.inf && (sp2 != sc2);
        c2.d       = d2;
        c2.rm      = rm2;
        c2.sp      = sp2;
        c2.sc      = sc2;
        c2.spec    = nan_any || inv_mul || inv_add || p_inf || cc2.inf || (pzero2 && cc2.zero);
        c2.spec_nv = snan_any || inv_mul || (inv_add && !nan_any);
        if (nan_any || inv_mul || inv_add)
            c2.spec_res = canonical_nan(d2);
        else if (p_inf || cc2.inf)
            c2.spec_res = infinity(d2, p_inf ? sp2 : sc2);
        else
            c2.spec_res = pack(d2, ismul2 ? sp2 : ((sp2 == sc2) ? sp2 : (rm2 == RM_RDN)),
                               11'd0, 52'd0);
    end

    logic [P-1:0]    nrm2, siga2n, sigb2n;
    exp_t            r_raw, b2;
    logic [SAW-1:0]  r2;
    always_comb begin
        nrm2   = (nsela2 ? siga2 : sigb2) << nlz2;
        siga2n = nsela2 ? nrm2 : siga2;
        sigb2n = nselb2 ? nrm2 : sigb2;
        r_raw  = (pzero2 || czero2) ? exp_t'(P + 3) : dp2 - exp_t'(nlz2);
        if (r_raw < 0) begin
            r2 = '0;
            b2 = ec2 - exp_t'(3*P + 1);
        end else begin
            r2 = (r_raw > exp_t'(3*P + 3)) ? SAW'(3*P + 3) : SAW'(r_raw);
            b2 = (pzero2 ? ec2 : esum2 - exp_t'(nlz2)) - exp_t'(2*P - 2);
        end
    end

    ctx_t           c3;
    logic [P-1:0]   siga3, sigb3, sigc3;
    logic [SAW-1:0] r3;
    exp_t           b3;
    logic           czero3;
    logic [LPW-1:0] tzc3;
    always_ff @(posedge clk) begin
        c3     <= c2;
        siga3  <= siga2n;
        sigb3  <= sigb2n;
        sigc3  <= sigc2;
        r3     <= r2;
        b3     <= b2;
        czero3 <= czero2;
        tzc3   <= tzc2;
    end

    logic [AW-1:0]   al3;
    logic            stc3;
    exp_t            btop3, kmax3;
    always_comb begin
        al3   = {sigc3, {(2*P + 2){1'b0}}} >> r3;
        stc3  = !czero3 && (r3 > SAW'(2*P + 2)) &&
                ((r3 - SAW'(2*P + 2)) > SAW'(tzc3));
        btop3 = b3 + exp_t'(3*P + 2);
        kmax3 = btop3 - (c3.d ? exp_t'(-1022) : exp_t'(-126));
    end

    logic [2*P-1:0] prod4, prod5;
    always_ff @(posedge clk) begin
        prod4 <= siga3 * sigb3;
        prod5 <= prod4;
    end

    ctx_t          c4, c5;
    logic [AW-1:0] al4, al5;
    logic          stc4, stc5;
    exp_t          btop4, btop5, kmax4, kmax5;
    always_ff @(posedge clk) begin
        c4 <= c3;  al4 <= al3;  stc4 <= stc3;  btop4 <= btop3;  kmax4 <= kmax3;
        c5 <= c4;  al5 <= al4;  stc5 <= stc4;  btop5 <= btop4;  kmax5 <= kmax4;
    end

    logic          esub5, neg5, sign5;
    logic [W:0]    x5;
    logic [W-1:0]  pw5, aw5, y5, mag5;
    always_comb begin
        esub5 = c5.sp ^ c5.sc;
        pw5   = W'(prod5);
        aw5   = W'(al5);
        x5    = {1'b0, aw5} + {1'b0, esub5 ? ~pw5 : pw5} + (W+1)'(esub5);
        y5    = pw5 + ~aw5 + W'(!stc5);
        neg5  = esub5 && !x5[W];
        mag5  = neg5 ? y5 : x5[W-1:0];
        sign5 = neg5 ? c5.sp : c5.sc;
    end

    logic [W-1:0]  lmask5;
    always_comb begin
        if (kmax5 < 0)                    lmask5 = W'(1) << (W - 1);
        else if (kmax5 > exp_t'(W - 1))   lmask5 = '0;
        else                              lmask5 = W'(1) << (W - 1 - kmax5);
    end

    ctx_t          c6;
    logic [W-1:0]  mag6, lmask6;
    logic          sign6, st6, tiny6;
    exp_t          btop6;
    always_ff @(posedge clk) begin
        c6     <= c5;
        mag6   <= mag5;
        lmask6 <= lmask5;
        sign6  <= sign5;
        st6    <= stc5;
        btop6  <= btop5;
        tiny6  <= (kmax5 < 0);
    end

    logic [LW-1:0] sh6;
    logic          zero6;
    fp_lzc #(.W(W)) u_lz (.x(mag6 | lmask6), .cnt(sh6));
    assign zero6 = (mag6 == '0) && !st6;

    ctx_t          c7;
    logic [W-1:0]  mag7;
    logic [LW-1:0] sh7;
    logic          sign7, st7, zero7, tiny7;
    exp_t          btop7;
    always_ff @(posedge clk) begin
        c7   <= c6;     mag7  <= mag6;   sh7   <= sh6;    sign7 <= sign6;
        st7  <= st6;    zero7 <= zero6;  tiny7 <= tiny6;  btop7 <= btop6;
    end

    logic [W-1:0]  norm7;
    logic [P+1:0]  keep7;
    logic          sty7;
    exp_t          er7;
    always_comb begin
        norm7 = mag7 << sh7;
        keep7 = norm7[W-1 -: P + 2];
        sty7  = st7 || (norm7[W-P-3:0] != '0);
        er7   = btop7 - exp_t'(sh7);
    end

    ctx_t          c8;
    logic [54:0]   k558;
    logic          sign8, sty8, zero8, tiny8;
    exp_t          er8;
    always_ff @(posedge clk) begin
        c8    <= c7;
        k558  <= 55'(keep7) << (55 - (P + 2));
        sign8 <= sign7;  sty8 <= sty7;  zero8 <= zero7;  tiny8 <= tiny7;
        er8   <= er7;
    end

    logic            lim8, by18;
    assign lim8 = !k558[54];
    assign by18 = !k558[54] && k558[53];

    logic [FLEN-1:0] rres;
    logic [4:0]      rfl;
    fp_round #(.FLEN(FLEN)) u_round (
        .d(c8.d), .rm(c8.rm), .sign(sign8), .er(er8), .k55(k558), .sty(sty8),
        .lim(lim8), .by1(by18), .result(rres), .flags(rfl));

    logic [FLEN-1:0] res8;
    logic [4:0]      flg8;
    always_comb begin
        flg8 = '0;
        if (c8.spec) begin
            res8        = c8.spec_res;
            flg8[FF_NV] = c8.spec_nv;
        end else if (zero8) begin
            res8 = pack(c8.d, c8.rm == RM_RDN, 11'd0, 52'd0);
        end else if (tiny8) begin
            res8 = pack(c8.d, sign8, 11'd0,
                        52'(((c8.rm == RM_RUP) && !sign8) || ((c8.rm == RM_RDN) && sign8)));
            flg8[FF_UF] = 1'b1;
            flg8[FF_NX] = 1'b1;
        end else begin
            res8 = rres;
            flg8 = rfl;
        end
    end

    always_ff @(posedge clk) begin
        out_result <= res8;
        out_flags  <= flg8;
    end

endmodule
