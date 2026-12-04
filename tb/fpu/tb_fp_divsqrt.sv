`timescale 1ns/1ps

module tb_fp_divsqrt #(parameter int FLEN = 64);
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic            in_valid = 0, in_ready, in_sqrt = 0, in_fmt = 0;
    logic [2:0]      in_rm = 0;
    logic [FLEN-1:0] in_a = 0, in_b = 0;
    logic [7:0]      in_tag = 0;
    logic            out_valid;
    logic [FLEN-1:0] out_result;
    logic [4:0]      out_flags;
    logic [7:0]      out_tag;

    fp_divsqrt #(.FLEN(FLEN), .TAGW(8)) dut (
        .clk, .rst_n, .in_valid, .in_ready, .in_sqrt, .in_fmt, .in_rm, .in_a, .in_b,
        .in_tag, .out_valid, .out_result, .out_flags, .out_tag);

    int errors = 0, checked = 0, nv = 0, dz = 0, inexact = 0, uflow = 0, oflow = 0, lat_err = 0;
    int lat_seen [2] = '{-1, -1};

    initial begin
        string fn;
        int fd, n, cyc, want_lat;
        logic [31:0] op, fmt, rm, fl;
        logic [63:0] a, b, c, r;
        logic [FLEN-1:0] exp_r;
        if (!$value$plusargs("vec=%s", fn)) begin
            $display("DIV RESULT: FAIL (no +vec=)");
            $finish;
        end
        fd = $fopen(fn, "r");
        if (fd == 0) begin
            $display("DIV RESULT: FAIL (cannot open %s)", fn);
            $finish;
        end
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);
        forever begin
            n = $fscanf(fd, "%h %h %h %h %h %h %h %h\n", op, fmt, rm, a, b, c, r, fl);
            if (n != 8) break;
            while (!in_ready) @(posedge clk);
            in_valid <= 1'b1;
            in_sqrt  <= op[0];
            in_fmt   <= fmt[0];
            in_rm    <= rm[2:0];
            in_a     <= a[FLEN-1:0];
            in_b     <= b[FLEN-1:0];
            in_tag   <= in_tag + 8'd1;
            @(posedge clk);                       // the accepting edge
            in_valid <= 1'b0;
            cyc = 0;
            while (!out_valid) begin @(posedge clk); cyc++; end
            // fixed latency per format: the first one seen is printed
            want_lat = fmt[0];
            if (lat_seen[want_lat] < 0) lat_seen[want_lat] = cyc;
            else if (cyc != lat_seen[want_lat]) lat_err++;
            exp_r = r[FLEN-1:0];
            checked++;
            if (fl[4]) nv++;
            if (fl[3]) dz++;
            if (fl[0]) inexact++;
            if (fl[1]) uflow++;
            if (fl[2]) oflow++;
            if (out_result !== exp_r || out_flags !== fl[4:0]) begin
                errors++;
                if (errors <= 25)
                    $display("MISMATCH %s fmt %0d rm %0d  a %h b %h | got %h fl %b | exp %h fl %b",
                             op[0] ? "sqrt" : "div", fmt[0], rm[2:0], a[FLEN-1:0], b[FLEN-1:0],
                             out_result, out_flags, exp_r, fl[4:0]);
            end
        end
        $fclose(fd);
        $display("checked %0d (NV %0d, DZ %0d, inexact %0d, underflow %0d, overflow %0d), latency S %0d D %0d, latency errors %0d",
                 checked, nv, dz, inexact, uflow, oflow, lat_seen[0], lat_seen[1], lat_err);
        if (errors == 0 && lat_err == 0 && checked > 0)
            $display("DIV RESULT: PASS %0d", checked);
        else
            $display("DIV RESULT: FAIL %0d errors, %0d latency errors, %0d checked", errors, lat_err, checked);
        $finish;
    end
endmodule
