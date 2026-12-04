`timescale 1ns/1ps

module tb_fp_fma #(parameter int FLEN = 64);
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic            in_valid = 0;
    logic [2:0]      in_op = 0, in_rm = 0;
    logic            in_fmt = 0;
    logic [FLEN-1:0] in_a = 0, in_b = 0, in_c = 0;
    logic [31:0]     in_tag = 0;
    logic            out_valid;
    logic [FLEN-1:0] out_result;
    logic [4:0]      out_flags;
    logic [31:0]     out_tag;

    fp_fma #(.FLEN(FLEN), .TAGW(32)) dut (
        .clk, .rst_n, .in_valid, .in_op, .in_fmt, .in_rm, .in_a, .in_b, .in_c,
        .in_tag, .out_valid, .out_result, .out_flags, .out_tag);

    // the vectors, all in memory
    localparam int MAXV = 1_000_000;
    logic [2:0]  v_op [MAXV];
    logic        v_fmt[MAXV];
    logic [2:0]  v_rm [MAXV];
    logic [63:0] v_a  [MAXV], v_b[MAXV], v_c[MAXV], v_r[MAXV];
    logic [4:0]  v_fl [MAXV];
    int          nvec = 0;

    int errors = 0, checked = 0, nan_res = 0, inexact = 0, uflow = 0, oflow = 0;
    logic [FLEN-1:0] exp_r;

    // compare as the results come out (in order: fixed latency)
    always @(posedge clk) begin
        if (out_valid) begin
            int k;
            k     = int'(out_tag);
            exp_r = v_r[k][FLEN-1:0];
            checked++;
            if (v_fl[k][4]) nan_res++;
            if (v_fl[k][0]) inexact++;
            if (v_fl[k][1]) uflow++;
            if (v_fl[k][2]) oflow++;
            if (out_result !== exp_r || out_flags !== v_fl[k]) begin
                errors++;
                if (errors <= 25)
                    $display("MISMATCH #%0d op %0d fmt %0d rm %0d  a %h b %h c %h | got %h fl %b | exp %h fl %b",
                             k, v_op[k], v_fmt[k], v_rm[k], v_a[k][FLEN-1:0], v_b[k][FLEN-1:0],
                             v_c[k][FLEN-1:0], out_result, out_flags, exp_r, v_fl[k]);
            end
        end
    end

    initial begin
        string fn;
        int fd, n;
        logic [31:0] op, fmt, rm, fl;
        logic [63:0] a, b, c, r;
        if (!$value$plusargs("vec=%s", fn)) begin
            $display("FMA RESULT: FAIL (no +vec=)");
            $finish;
        end
        fd = $fopen(fn, "r");
        if (fd == 0) begin
            $display("FMA RESULT: FAIL (cannot open %s)", fn);
            $finish;
        end
        while (nvec < MAXV) begin
            n = $fscanf(fd, "%h %h %h %h %h %h %h %h\n", op, fmt, rm, a, b, c, r, fl);
            if (n != 8) break;
            v_op[nvec] = op[2:0];  v_fmt[nvec] = fmt[0];  v_rm[nvec] = rm[2:0];
            v_a[nvec]  = a;        v_b[nvec]   = b;       v_c[nvec]  = c;
            v_r[nvec]  = r;        v_fl[nvec]  = fl[4:0];
            nvec++;
        end
        $fclose(fd);
        $display("read %0d vectors from %s", nvec, fn);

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
            in_c     <= v_c[i][FLEN-1:0];
            in_tag   <= i;
            @(posedge clk);
        end
        in_valid <= 1'b0;
        repeat (20) @(posedge clk);
        $display("checked %0d (NV %0d, inexact %0d, underflow %0d, overflow %0d)",
                 checked, nan_res, inexact, uflow, oflow);
        if (errors == 0 && checked == nvec && nvec > 0)
            $display("FMA RESULT: PASS %0d", checked);
        else
            $display("FMA RESULT: FAIL %0d errors, %0d of %0d checked", errors, checked, nvec);
        $finish;
    end
endmodule
