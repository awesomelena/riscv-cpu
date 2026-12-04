`timescale 1ns/1ps

module tb_fp_lzc;
    logic [161:0] x162;  logic [7:0] l162, t162;
    logic [74:0]  x75;   logic [6:0] l75,  t75;
    logic [52:0]  x53;   logic [5:0] l53,  t53;
    logic [23:0]  x24;   logic [4:0] l24,  t24;
    fp_lzc #(.W(162))              u0 (.x(x162), .cnt(l162));
    fp_lzc #(.W(162), .REVERSE(1)) u1 (.x(x162), .cnt(t162));
    fp_lzc #(.W(75))               u2 (.x(x75),  .cnt(l75));
    fp_lzc #(.W(75),  .REVERSE(1)) u3 (.x(x75),  .cnt(t75));
    fp_lzc #(.W(53))               u4 (.x(x53),  .cnt(l53));
    fp_lzc #(.W(53),  .REVERSE(1)) u5 (.x(x53),  .cnt(t53));
    fp_lzc #(.W(24))               u6 (.x(x24),  .cnt(l24));
    fp_lzc #(.W(24),  .REVERSE(1)) u7 (.x(x24),  .cnt(t24));

    function automatic int ref_lz(input logic [161:0] v, input int w);
        for (int i = w - 1; i >= 0; i--) if (v[i]) return w - 1 - i;
        return w;
    endfunction
    function automatic int ref_tz(input logic [161:0] v, input int w);
        for (int i = 0; i < w; i++) if (v[i]) return i;
        return w;
    endfunction

    int errors = 0, n = 0;
    logic [191:0] r;
    initial begin
        for (int it = 0; it < 200000; it++) begin
            r = {$urandom, $urandom, $urandom, $urandom, $urandom, $urandom};
            case (it % 6)
                0: r = '0;
                1: r = '1;
                2: r = 192'd1 << ($urandom % 192);
                3: r = r >> ($urandom % 192);            // low bits only
                4: r = r << ($urandom % 192);            // high bits only
                default: ;
            endcase
            x162 = r[161:0]; x75 = r[74:0]; x53 = r[52:0]; x24 = r[23:0];
            #1;
            n++;
            if (l162 != ref_lz(162'(x162), 162) || t162 != ref_tz(162'(x162), 162) ||
                l75  != ref_lz(162'(x75), 75)   || t75  != ref_tz(162'(x75), 75)   ||
                l53  != ref_lz(162'(x53), 53)   || t53  != ref_tz(162'(x53), 53)   ||
                l24  != ref_lz(162'(x24), 24)   || t24  != ref_tz(162'(x24), 24)) begin
                errors++;
                if (errors <= 10)
                    $display("MISMATCH x162 %h: lz %0d/%0d tz %0d/%0d; x53 %h: lz %0d/%0d tz %0d/%0d",
                             x162, l162, ref_lz(162'(x162), 162), t162, ref_tz(162'(x162), 162),
                             x53, l53, ref_lz(162'(x53), 53), t53, ref_tz(162'(x53), 53));
            end
        end
        if (errors == 0) $display("LZC RESULT: PASS %0d", n);
        else             $display("LZC RESULT: FAIL %0d of %0d", errors, n);
        $finish;
    end
endmodule
