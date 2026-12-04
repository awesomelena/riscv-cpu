module fp_lzc #(
    parameter int W       = 53,
    parameter bit REVERSE = 1'b0
) (
    input  logic [W-1:0]           x,
    output logic [$clog2(W+1)-1:0] cnt
);
    localparam int L = (W <= 1) ? 1 : $clog2(W);
    localparam int M = 1 << L;

    logic [M-1:0] v;
    logic [L:0]   c [M];
    logic         z [M];
    always_comb begin
        for (int i = 0; i < W; i++) v[M-1-i] = REVERSE ? x[i] : x[W-1-i];
        for (int i = W; i < M; i++) v[M-1-i] = 1'b1;
        for (int j = 0; j < M; j++) begin
            z[j] = !v[M-1-j];
            c[j] = '0;
        end
        for (int k = 1; k <= L; k++)
            for (int j = 0; j < (M >> k); j++) begin
                c[j] = z[2*j] ? ((L+1)'(1) << (k-1)) | c[2*j+1] : c[2*j];
                z[j] = z[2*j] && z[2*j+1];
            end
        cnt = z[0] ? ($clog2(W+1))'(W) : ($clog2(W+1))'(c[0]);
    end
endmodule
