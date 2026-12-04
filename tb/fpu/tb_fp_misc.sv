`timescale 1ns/1ps

module tb_fp_misc #(parameter int FLEN = 64);
    import fpu_pkg::*;
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic            in_valid = 0, in_fmt = 0;
    logic [3:0]      in_op = 0;
    logic [2:0]      in_rm = 0;
    logic [FLEN-1:0] in_a = 0, in_b = 0;
    logic [31:0]     in_x = 0, in_tag = 0;
    logic            oiv, ofv;
    logic [31:0]     oi, oit, oft;
    logic [FLEN-1:0] of;
    logic [4:0]      oifl, offl;

    fp_misc #(.FLEN(FLEN), .TAGW(32)) dut (
        .clk, .rst_n, .in_valid, .in_op, .in_fmt, .in_rm, .in_a, .in_b, .in_x, .in_tag,
        .out_int_valid(oiv), .out_int(oi), .out_int_flags(oifl), .out_int_tag(oit),
        .out_fp_valid(ofv), .out_fp(of), .out_fp_flags(offl), .out_fp_tag(oft));

    localparam int MAXV = 1_000_000;
    logic [3:0]  v_op [MAXV];
    logic        v_fmt[MAXV];
    logic [2:0]  v_rm [MAXV];
    logic [63:0] v_a  [MAXV], v_b[MAXV], v_c[MAXV], v_r[MAXV];
    logic [4:0]  v_fl [MAXV];
    logic        v_seen[MAXV];
    int          nvec = 0, errors = 0, checked = 0, nv = 0, nx = 0;

    task automatic check(input int k, input logic is_int, input logic [63:0] got, input logic [4:0] gfl);
        logic [63:0] want;
        want = is_int ? {32'd0, v_r[k][31:0]} : 64'(v_r[k][FLEN-1:0]);
        checked++;
        if (v_fl[k][4]) nv++;
        if (v_fl[k][0]) nx++;
        if (v_seen[k] || misc_int_result(v_op[k]) != is_int || got !== want || gfl !== v_fl[k]) begin
            errors++;
            if (errors <= 25)
                $display("MISMATCH #%0d op %0d fmt %0d rm %0d a %h b %h x %h | got %h fl %b (%s port%s) | exp %h fl %b",
                         k, v_op[k], v_fmt[k], v_rm[k], v_a[k][FLEN-1:0], v_b[k][FLEN-1:0],
                         v_c[k][31:0], got, gfl, is_int ? "int" : "fp", v_seen[k] ? ", twice" : "",
                         want, v_fl[k]);
        end
        v_seen[k] = 1'b1;
    endtask

    always @(posedge clk) begin
        if (oiv) check(int'(oit), 1'b1, {32'd0, oi}, oifl);
        if (ofv) check(int'(oft), 1'b0, 64'(of), offl);
    end

    initial begin
        string fn;
        int fd, n;
        logic [31:0] op, fmt, rm, fl;
        logic [63:0] a, b, c, r;
        if (!$value$plusargs("vec=%s", fn)) begin $display("MISC RESULT: FAIL (no +vec=)"); $finish; end
        fd = $fopen(fn, "r");
        if (fd == 0) begin $display("MISC RESULT: FAIL (cannot open %s)", fn); $finish; end
        while (nvec < MAXV) begin
            n = $fscanf(fd, "%h %h %h %h %h %h %h %h\n", op, fmt, rm, a, b, c, r, fl);
            if (n != 8) break;
            v_op[nvec] = op[3:0];  v_fmt[nvec] = fmt[0];  v_rm[nvec] = rm[2:0];
            v_a[nvec]  = a;        v_b[nvec]   = b;       v_c[nvec]  = c;
            v_r[nvec]  = r;        v_fl[nvec]  = fl[4:0]; v_seen[nvec] = 1'b0;
            nvec++;
        end
        $fclose(fd);
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);
        for (int i = 0; i < nvec; i++) begin
            in_valid <= 1'b1;
            in_op    <= v_op[i];
            in_fmt   <= v_fmt[i];
            in_rm    <= v_rm[i];
            in_a     <= v_a[i][FLEN-1:0];
            in_b     <= v_b[i][FLEN-1:0];
            in_x     <= v_c[i][31:0];
            in_tag   <= i;
            @(posedge clk);
        end
        in_valid <= 1'b0;
        repeat (10) @(posedge clk);
        $display("checked %0d of %0d (NV %0d, inexact %0d)", checked, nvec, nv, nx);
        if (errors == 0 && checked == nvec && nvec > 0) $display("MISC RESULT: PASS %0d", checked);
        else $display("MISC RESULT: FAIL %0d errors, %0d of %0d checked", errors, checked, nvec);
        $finish;
    end
endmodule
