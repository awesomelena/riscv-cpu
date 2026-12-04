module alu
  import riscv_pkg::*;
(
  input  alu_op_e     op,
  input  logic [31:0] a,
  input  logic [31:0] b,
  output logic [31:0] y
);

  always_comb begin
    case (op)
      ALU_ADD:   y = a + b;
      ALU_SUB:   y = a - b;
      ALU_AND:   y = a & b;
      ALU_OR:    y = a | b;
      ALU_XOR:   y = a ^ b;
      ALU_SLL:   y = a << b[4:0];
      ALU_SRL:   y = a >> b[4:0];
      ALU_SRA:   y = $signed(a) >>> b[4:0];
      ALU_SLT:   y = {31'h0, $signed(a) < $signed(b)};
      ALU_SLTU:  y = {31'h0, a < b};
      ALU_PASSB: y = b;
      default:   y = 32'h0;
    endcase
  end

endmodule
