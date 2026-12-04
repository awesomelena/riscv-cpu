module fp_misc
    import fpu_pkg::*;
#(
    parameter int FLEN = 64,
    parameter int TAGW = 8
) (
    input  logic            clk,
    input  logic            rst_n,
    input  logic            in_valid,
    input  logic [3:0]      in_op,
    input  logic            in_fmt,
    input  logic [2:0]      in_rm,
    input  logic [FLEN-1:0] in_a,
    input  logic [FLEN-1:0] in_b,
    input  logic [31:0]     in_x,
    input  logic [TAGW-1:0] in_tag,
    output logic            out_int_valid,
    output logic [31:0]     out_int,
    output logic [4:0]      out_int_flags,
    output logic [31:0]     out_int_d,
    output logic [4:0]      out_int_flags_d,
    output logic [TAGW-1:0] out_int_tag,
    output logic            out_fp_valid,
    output logic [FLEN-1:0] out_fp,
    output logic [4:0]      out_fp_flags,
    output logic [TAGW-1:0] out_fp_tag
);
    localparam bit HAS_D = (FLEN == 64);
    localparam int P  = HAS_D ? 53 : 24;
    localparam int XW = 14;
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

    function automatic logic [FLEN-1:0] as_fmt(input logic [FLEN-1:0] x, input logic fmt_d);
        if (HAS_D && !fmt_d && !(&x[FLEN-1:32])) return canonical_nan(1'b0);
        return x;
    endfunction

    logic [2:0]      v_pipe;
    logic [3:0]      op_q1, op_q2, op_q3;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) v_pipe <= '0;
        else        v_pipe <= {v_pipe[1:0], in_valid};
    end
    logic [TAGW-1:0] tag1, tag2, tag3;
    always_ff @(posedge clk) begin
        tag1 <= in_tag;  tag2 <= tag1;  tag3 <= tag2;
        op_q1 <= in_op;  op_q2 <= op_q1;
    end
    assign out_int_valid = v_pipe[1] &&  misc_int_result(op_q2);
    assign out_int_tag   = tag2;
    assign out_fp_valid  = v_pipe[2] && !misc_int_result(op_q3);
    assign out_fp_tag    = tag3;
    always_ff @(posedge clk) op_q3 <= op_q2;

    logic            fd;
    logic            srcd;
    unp_t            ua, ub;
    logic [FLEN-1:0] av, bv;
    logic            any_nan, any_snan, both_zero, a_lt_b, a_eq_b;
    logic [62:0]     maga, magb;
    always_comb begin
        fd   = HAS_D && in_fmt;
        srcd = HAS_D && (in_op == MISC_CVTFF) && !in_fmt;
        ua   = unpack(in_a, (in_op == MISC_CVTFF) ? srcd : fd);
        ub   = unpack(in_b, fd);
        av   = as_fmt(in_a, fd);
        bv   = as_fmt(in_b, fd);
        any_nan   = ua.nan || ub.nan;
        any_snan  = ua.snan || ub.snan;
        both_zero = ua.zero && ub.zero;
        maga = fd ? 63'(av[FLEN-2:0]) : 63'(av[30:0]);
        magb = fd ? 63'(bv[FLEN-2:0]) : 63'(bv[30:0]);
        a_eq_b = both_zero || (ua.s == ub.s && maga == magb);
        if (ua.s != ub.s) a_lt_b = ua.s && !both_zero;
        else              a_lt_b = ua.s ? (maga > magb) : (maga < magb);
    end

    logic [31:0]     int1;
    logic [FLEN-1:0] fp1;
    logic [4:0]      fl1;
    logic [9:0]      cls;
    logic            sgn;
    always_comb begin
        int1 = '0;
        fp1  = '0;
        fl1  = '0;
        cls  = '0;
        cls[0] = ua.s && ua.inf;
        cls[1] = ua.s && !ua.zero && !ua.sub && !ua.inf && !ua.nan;
        cls[2] = ua.s && ua.sub;
        cls[3] = ua.s && ua.zero;
        cls[4] = !ua.s && ua.zero;
        cls[5] = !ua.s && ua.sub;
        cls[6] = !ua.s && !ua.zero && !ua.sub && !ua.inf && !ua.nan;
        cls[7] = !ua.s && ua.inf;
        cls[8] = ua.snan;
        cls[9] = ua.nan && !ua.snan;
        if (ua.nan) cls[7:0] = '0;
        case (in_op)
            MISC_SGNJ, MISC_SGNJN, MISC_SGNJX: begin
                sgn = (in_op == MISC_SGNJ)  ?  (fd ? bv[63 % FLEN] : bv[31])
                    : (in_op == MISC_SGNJN) ? !(fd ? bv[63 % FLEN] : bv[31])
                    :  ((fd ? av[63 % FLEN] : av[31]) ^ (fd ? bv[63 % FLEN] : bv[31]));
                fp1 = av;
                if (fd) fp1[FLEN-1] = sgn;
                else    fp1[31]     = sgn;
            end
            MISC_MIN, MISC_MAX: begin
                fl1[FF_NV] = any_snan;
            end
            MISC_EQ: fl1[FF_NV] = any_snan;
            MISC_LT: fl1[FF_NV] = any_nan;
            MISC_LE: fl1[FF_NV] = any_nan;
            MISC_CLASS: int1 = 32'(cls);
            MISC_MVXW:  int1 = in_a[31:0];
            MISC_MVWX:  fp1  = {{(FLEN-32){1'b1}}, in_x};
            default: ;
        endcase
    end

    logic [34:0]     v1;
    logic [32:0]     ip1;
    logic            g1, st1, big1, small1;
    logic            sto1;
    logic [$clog2(P+1)-1:0] tza1;
    fp_lzc #(.W(P), .REVERSE(1)) u_tza (.x(ua.sig), .cnt(tza1));
    always_comb big1 = (ua.e > exp_t'(32)) && !ua.nan && !ua.inf && !ua.zero;
    generate if (HAS_D) begin : g_cvi_d
        logic [63:0] xa;
        logic [5:0]  e6, k1, rsh1;
        logic [87:0] wsh;
        always_comb begin
            xa     = {{(64-FLEN){1'b1}}, in_a};
            e6     = fd ? xa[57:52] : xa[28:23];
            k1     = e6 + 6'd3;
            rsh1   = 6'd49 - e6;
            wsh    = 88'(ua.sig) << k1;
            v1     = wsh[86:52];
            sto1   = (rsh1 > 6'(tza1)) && !ua.zero;
            small1 = fd ? (xa[62:52] < 11'd1021) : (xa[30:23] < 8'd125);
        end
    end else begin : g_cvi_s
        logic [P-1:0] vr;
        exp_t         rs1;
        always_comb begin
            small1 = (ua.e < exp_t'(-2));
            rs1    = exp_t'(P - 3) - ua.e;
            if (rs1 >= 0) begin
                vr   = ua.sig >> rs1;
                v1   = 35'(vr);
                sto1 = (rs1 > exp_t'(tza1)) && !ua.zero;
            end else begin
                vr   = '0;
                v1   = 35'(ua.sig) << (-rs1);
                sto1 = 1'b0;
            end
        end
    end endgenerate
    always_comb begin
        ip1 = v1[34:2];
        g1  = v1[1];
        st1 = sto1 || v1[0];
        if (small1) begin
            ip1 = '0;
            g1  = 1'b0;
            st1 = !ua.zero;
        end
    end
`ifndef SYNTHESIS
    logic [32:0] ip_ref;
    logic        g_ref, st_ref;
    always_comb begin : lever27_ref
        exp_t        r;
        logic [34:0] v;
        logic        s;
        r = exp_t'(P - 3) - ua.e;
        if (r >= 0) begin v = 35'(ua.sig >> r); s = (r > exp_t'(tza1)) && !ua.zero; end
        else        begin v = 35'(ua.sig) << (-r); s = 1'b0; end
        ip_ref = v[34:2];  g_ref = v[1];  st_ref = s || v[0];
        if (ua.e < exp_t'(-2)) begin ip_ref = '0; g_ref = 1'b0; st_ref = !ua.zero; end
    end
    always_ff @(posedge clk)
        if (rst_n && in_valid && (in_op == MISC_CVTW || in_op == MISC_CVTWU)
            && !ua.nan && !ua.inf && !big1 && {ip1, g1, st1} !== {ip_ref, g_ref, st_ref})
            $fatal(1, "SHADOW: lever 27 FCVT-to-integer stage 1: %h %b %b, the old formula %h %b %b",
                   ip1, g1, st1, ip_ref, g_ref, st_ref);
`endif

    logic        xneg1;
    logic [31:0] xmag1;
    always_comb begin
        xneg1 = (in_op == MISC_CVTFW) && in_x[31];
        xmag1 = xneg1 ? (~in_x + 32'd1) : in_x;
    end

    logic            fd2, srcd2;
    logic [2:0]      rm2;
    logic [31:0]     int2;
    logic [FLEN-1:0] fp2;
    logic [4:0]      fl2;
    unp_t            ua2;
    logic            ubnan2, pick_a2, lt2, eq2;
    logic [FLEN-1:0] av2, bv2;
    logic [32:0]     ip2;
    logic            g2, st2, big2, xneg2;
    logic [$clog2(P+1)-1:0] tza2;
    logic [31:0]     xmag2;
    always_ff @(posedge clk) begin
        fd2 <= fd;   srcd2 <= srcd;  rm2 <= in_rm;
        int2 <= int1; fp2 <= fp1;    fl2 <= fl1;
        ua2 <= ua;
        ubnan2 <= ub.nan;
        av2 <= av;   bv2 <= bv;
        pick_a2 <= (in_op == MISC_MIN) == (a_lt_b || (both_zero && ua.s));
        lt2 <= a_lt_b;  eq2 <= a_eq_b;
        ip2 <= ip1;  g2 <= g1;  st2 <= st1;  big2 <= big1;  tza2 <= tza1;
        xneg2 <= xneg1;  xmag2 <= xmag1;
    end

    logic        inc2, unsg2, inv2, ovf_s, ovf_u;
    logic [31:0] cvi2, addend;
    logic [4:0]  cvf2;
    always_comb begin
        unsg2 = (op_q1 == MISC_CVTWU);
        inc2  = round_up(rm2, ua2.s, ip2[0], g2, st2);
        if (!ua2.s) ovf_s = ip2[32] || ip2[31] || ((ip2[30:0] == '1) && inc2);
        else        ovf_s = ip2[32] || (ip2[31] && ((ip2[30:0] != '0) || inc2));
        if (!ua2.s) ovf_u = ip2[32] || ((ip2[31:0] == '1) && inc2);
        else        ovf_u = (ip2 != '0) || inc2;
        inv2  = ua2.nan || ua2.inf || big2 || (unsg2 ? ovf_u : ovf_s);
        addend = ua2.s ? 32'(!inc2) : 32'(inc2);
        cvf2   = '0;
        if (inv2) begin
            cvf2[FF_NV] = 1'b1;
            if (unsg2) cvi2 = (ua2.s && !ua2.nan) ? 32'd0 : 32'hFFFF_FFFF;
            else       cvi2 = (ua2.s && !ua2.nan) ? 32'h8000_0000 : 32'h7FFF_FFFF;
        end else begin
            cvi2 = (ua2.s ? ~ip2[31:0] : ip2[31:0]) + addend;
            cvf2[FF_NX] = g2 || st2;
        end
    end

    logic [5:0]  xlz2;
    fp_lzc #(.W(32)) u_xlz (.x(xmag2), .cnt(xlz2));
    logic [5:0]  slz2;
    fp_lzc #(.W(P)) u_slz (.x(ua2.sig), .cnt(slz2));

    logic        sty2, lim2, by12, cspec2;
    exp_t        er2;
    logic [FLEN-1:0] cres2;
    logic [4:0]  cfl2;
    exp_t        emin2, sh2;
    always_comb begin
        sty2   = 1'b0;
        lim2   = 1'b0;
        by12   = 1'b0;
        er2    = '0;
        cspec2 = 1'b0;
        cres2  = '0;
        cfl2   = '0;
        emin2  = fd2 ? exp_t'(-1022) : exp_t'(-126);
        sh2    = '0;
        if (op_q1 == MISC_CVTFW || op_q1 == MISC_CVTFWU) begin
            if (xmag2 == '0) begin
                cspec2 = 1'b1;
                cres2  = pack(fd2, 1'b0, 11'd0, 52'd0);
            end
            er2  = exp_t'(31) - exp_t'(xlz2);
        end else begin
            if (ua2.nan) begin
                cspec2 = 1'b1;
                cres2  = canonical_nan(fd2);
                cfl2[FF_NV] = ua2.snan;
            end else if (ua2.inf || ua2.zero) begin
                cspec2 = 1'b1;
                cres2  = pack(fd2, ua2.s, ua2.inf ? (fd2 ? 11'h7FF : 11'h0FF) : 11'd0, 52'd0);
            end
            if (fd2) begin
                er2  = ua2.e - exp_t'(slz2);
            end else begin
                er2  = ua2.e;
                if (ua2.e < emin2) begin
                    sh2  = emin2 - ua2.e;
                    lim2 = 1'b1;
                    by12 = (sh2 == exp_t'(1));
                    er2  = emin2;
                end
            end
        end
    end

    logic [54:0] kint2, ks2d2, kd2s2;
    always_comb begin
        kint2 = {xmag2 << xlz2, 23'd0};
        ks2d2 = 55'({ua2.sig << slz2, 2'b00}) << (55 - (P + 2));
        kd2s2 = 55'({ua2.sig, 2'b00}) << (55 - (P + 2));
    end

    logic [FLEN-1:0] mm2;
    always_comb begin
        if (ua2.nan && ubnan2) mm2 = canonical_nan(fd2);
        else if (ua2.nan)      mm2 = bv2;
        else if (ubnan2)       mm2 = av2;
        else                   mm2 = pick_a2 ? av2 : bv2;
    end

    logic [31:0]     int3;
    logic [4:0]      ifl3;
    logic            fd3, sign3, sty3, lim3, by13, cspec3, conv3;
    logic [2:0]      rm3;
    logic [54:0]     k553;
    exp_t            er3;
    logic [FLEN-1:0] fp3, cres3;
    logic [4:0]      fl3, cfl3;
    logic        cmp2;
    logic [31:0] int2e;
    always_comb begin
        cmp2  = !(ua2.nan || ubnan2) && ((op_q1 == MISC_EQ) ? eq2
                                       : (op_q1 == MISC_LT) ? lt2 : (lt2 || eq2));
        int2e = (op_q1 == MISC_EQ || op_q1 == MISC_LT || op_q1 == MISC_LE) ? 32'(cmp2) : int2;
    end
`ifndef SYNTHESIS
    logic [31:0] int2_ref;
    always_ff @(posedge clk)
        case (in_op)
            MISC_EQ: int2_ref <= 32'(!any_nan && a_eq_b);
            MISC_LT: int2_ref <= 32'(!any_nan && a_lt_b);
            MISC_LE: int2_ref <= 32'(!any_nan && (a_lt_b || a_eq_b));
            default: int2_ref <= int1;
        endcase
    always_ff @(posedge clk)
        if (rst_n && v_pipe[0] && int2e !== int2_ref)
            $fatal(1, "SHADOW: lever 31 FEQ/FLT/FLE result %h, the old formula %h", int2e, int2_ref);
`endif
    always_ff @(posedge clk) begin
        int3   <= (op_q1 == MISC_CVTW || op_q1 == MISC_CVTWU) ? cvi2 : int2e;
        ifl3   <= (op_q1 == MISC_CVTW || op_q1 == MISC_CVTWU) ? cvf2 : fl2;
        fd3    <= fd2;
        rm3    <= rm2;
        sign3  <= (op_q1 == MISC_CVTFF) ? ua2.s : xneg2;
        if (op_q1 != MISC_CVTFF) k553 <= kint2;
        else if (fd2)            k553 <= ks2d2;
        else                     k553 <= (sh2 > exp_t'(55)) ? 55'd0 : (kd2s2 >> sh2);
        sty3   <= (sh2 != '0) && (sh2 > exp_t'(tza2) + exp_t'(2));
        lim3   <= lim2;
        by13   <= by12;
        er3    <= er2;
        cspec3 <= cspec2;
        cres3  <= cres2;
        cfl3   <= cfl2;
        fp3    <= (op_q1 == MISC_MIN || op_q1 == MISC_MAX) ? mm2 : fp2;
        fl3    <= fl2;
        conv3  <= (op_q1 == MISC_CVTFW || op_q1 == MISC_CVTFWU || op_q1 == MISC_CVTFF);
    end
    assign out_int       = int3;
    assign out_int_flags = ifl3;
    assign out_int_d       = (op_q1 == MISC_CVTW || op_q1 == MISC_CVTWU) ? cvi2 : int2e;
    assign out_int_flags_d = (op_q1 == MISC_CVTW || op_q1 == MISC_CVTWU) ? cvf2 : fl2;

    logic [FLEN-1:0] rres;
    logic [4:0]      rfl;
    fp_round #(.FLEN(FLEN)) u_round (
        .d(fd3), .rm(rm3), .sign(sign3), .er(er3), .k55(k553), .sty(sty3),
        .lim(lim3), .by1(by13), .result(rres), .flags(rfl));

    always_ff @(posedge clk) begin
        if (conv3) begin
            out_fp       <= cspec3 ? cres3 : rres;
            out_fp_flags <= cspec3 ? cfl3  : rfl;
        end else begin
            out_fp       <= fp3;
            out_fp_flags <= fl3;
        end
    end

endmodule
