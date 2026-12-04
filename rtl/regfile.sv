module regfile (
  input  logic        clk,
  input  logic [4:0]  rs1_addr,
  input  logic [4:0]  rs2_addr,
  input  logic [4:0]  rd_addr,
  input  logic        rd_we,
  input  logic [31:0] rd_wdata,
  output logic [31:0] rs1_data,
  output logic [31:0] rs2_data
);

  logic [31:0] regs [31:0];

  always_comb begin
    if (rs1_addr == 5'd0)                       rs1_data = 32'h0;
    else if (rd_we && rd_addr == rs1_addr)      rs1_data = rd_wdata;
    else                                        rs1_data = regs[rs1_addr];
  end

  always_comb begin
    if (rs2_addr == 5'd0)                       rs2_data = 32'h0;
    else if (rd_we && rd_addr == rs2_addr)      rs2_data = rd_wdata;
    else                                        rs2_data = regs[rs2_addr];
  end

  always_ff @(posedge clk) begin
    if (rd_we && rd_addr != 5'd0)
      regs[rd_addr] <= rd_wdata;
  end

  initial begin
    for (int i = 0; i < 32; i++) regs[i] = 32'h0;
  end

endmodule
