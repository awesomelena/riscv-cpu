module sum_eq #(
    parameter bit IGNORE_LSB = 0
) (
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [31:0] p,
    output logic        eq
);
    logic [31:0] cin;
    logic [31:0] ok;
    always_comb begin
        cin[0] = 1'b0;
        for (int i = 1; i < 32; i++)
            cin[i] = (a[i-1] == b[i-1]) ? a[i-1] : !p[i-1];
        if (IGNORE_LSB) cin[1] = a[0] & b[0];
        for (int i = 0; i < 32; i++)
            ok[i] = ((a[i] ^ b[i] ^ cin[i]) == p[i]);
        if (IGNORE_LSB) ok[0] = !p[0];
    end
    assign eq = &ok;
endmodule
