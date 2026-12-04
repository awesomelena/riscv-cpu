`timescale 1ns/1ps
module tb_mul_pipe;
  import riscv_pkg::*;
  logic clk = 1'b0;
  always #5 clk = ~clk;

  logic        load = 1'b0, zb = 1'b0;
  logic [2:0]  funct3 = 3'b000;
  zb_op_e      zb_op = ZB_CLZ;
  logic [31:0] a = 32'h0, b = 32'h0;
  logic [31:0] result, plo, phi, zr;
  logic        ih, iz;

  mul_pipe dut (.clk(clk), .load(load), .funct3(funct3), .zb(zb), .zb_op(zb_op), .a(a), .b(b),
                .result(result), .prod_lo(plo), .prod_hi(phi), .zb_res(zr), .is_hi(ih), .is_zb(iz));

  function [31:0] golden(input [2:0] f3, input [31:0] x, input [31:0] y);
    reg [63:0] p;
    begin
      case (f3)
        3'b000:  p = x * y;
        3'b001:  p = $signed({{32{x[31]}}, x}) * $signed({{32{y[31]}}, y});
        3'b010:  p = $signed({{32{x[31]}}, x}) * $signed({32'b0, y});
        default: p = {32'b0, x} * {32'b0, y};
      endcase
      golden = (f3 == 3'b000) ? p[31:0] : p[63:32];
    end
  endfunction

  logic [31:0] corner [0:15];
  initial begin
    corner[0]  = 32'h0000_0000; corner[1]  = 32'h0000_0001; corner[2]  = 32'hFFFF_FFFF;
    corner[3]  = 32'h8000_0000; corner[4]  = 32'h7FFF_FFFF; corner[5]  = 32'h00FF_FFFF;
    corner[6]  = 32'h0100_0000; corner[7]  = 32'hFF00_0000; corner[8]  = 32'h0001_FFFF;
    corner[9]  = 32'h0002_0000; corner[10] = 32'hFFFE_0000; corner[11] = 32'h80FF_FFFF;
    corner[12] = 32'h7F00_0001; corner[13] = 32'hAAAA_AAAA; corner[14] = 32'h5555_5555;
    corner[15] = 32'hFFFF_F000;
  end

  integer i, n, errors;
  reg [31:0] r1, r2;
  initial begin
    errors = 0;
    n = 0;
    for (i = 0; i < 400000; i = i + 1) begin
      r1 = $random; r2 = $random;
      a      = (r1[3:0] < 4) ? corner[r2[3:0]] : $random;
      b      = (r1[7:4] < 4) ? corner[r2[7:4]] : $random;
      funct3 = {1'b0, r1[9:8]};
      load   = 1'b1;
      @(posedge clk); #1;
      n = n + 1;
      if (result !== golden(funct3, a, b)) begin
        errors = errors + 1;
        if (errors <= 10)
          $display("MISMATCH f3=%b a=%08h b=%08h: got %08h, want %08h", funct3, a, b, result, golden(funct3, a, b));
      end
    end
    if (errors == 0) $display("ALL %0d MULTIPLIES PASSED", n);
    else             $display("RESULT: FAIL - %0d of %0d multiplies wrong", errors, n);
    $finish;
  end
endmodule
