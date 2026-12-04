module char_buffer #(
    parameter int COLS = 80,
    parameter int ROWS = 30
) (
    input  logic        clk_cpu,
    input  logic        we,
    input  logic [11:0] waddr,
    input  logic [7:0]  wdata,
    input  logic        clk_pix,
    input  logic [11:0] raddr,
    output logic [7:0]  rdata
);
    localparam int DEPTH = COLS * ROWS;

    (* ram_style = "block" *)
    logic [7:0] mem [0:DEPTH-1];

`ifndef SYNTHESIS
    initial for (int i = 0; i < DEPTH; i++) mem[i] = 8'h20;
`endif

    always_ff @(posedge clk_cpu) begin
        if (we && (waddr < DEPTH[11:0]))
            mem[waddr] <= wdata;
    end

    always_ff @(posedge clk_pix) begin
        rdata <= (raddr < DEPTH[11:0]) ? mem[raddr] : 8'h20;
    end
endmodule
