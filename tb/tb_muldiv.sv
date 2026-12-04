`timescale 1ns/1ps

module tb_muldiv;

  logic        clk = 0;
  logic        rst_n = 0;
  logic        start;
  logic [2:0]  funct3;
  logic [31:0] a, b;
  logic        busy, done;
  logic [31:0] result;

  muldiv dut (
    .clk    (clk),
    .rst_n  (rst_n),
    .start  (start),
    .funct3 (funct3),
    .a      (a),
    .b      (b),
    .busy   (busy),
    .done   (done),
    .result (result)
  );

  always #5 clk = ~clk;

  function automatic logic [31:0] ref_muldiv
      (input logic [2:0] f3, input logic [31:0] x, input logic [31:0] y);
    logic signed [63:0] ss, su;
    logic        [63:0] uu;
    logic signed [31:0] sx, sy;
    begin
      ss = $signed({{32{x[31]}}, x}) * $signed({{32{y[31]}}, y});
      su = $signed({{32{x[31]}}, x}) * $signed({32'h0, y});
      uu = {32'h0, x} * {32'h0, y};
      sx = x;  sy = y;
      case (f3)
        3'b000:  ref_muldiv = ss[31:0];                       // MUL
        3'b001:  ref_muldiv = ss[63:32];                      // MULH
        3'b010:  ref_muldiv = su[63:32];                      // MULHSU
        3'b011:  ref_muldiv = uu[63:32];                      // MULHU
        3'b100:  ref_muldiv = (y == 0) ? 32'hFFFF_FFFF :      // DIV
                  (x == 32'h8000_0000 && y == 32'hFFFF_FFFF) ? 32'h8000_0000 :
                  $unsigned(sx / sy);
        3'b101:  ref_muldiv = (y == 0) ? 32'hFFFF_FFFF :      // DIVU
                  x / y;
        3'b110:  ref_muldiv = (y == 0) ? x :                  // REM
                  (x == 32'h8000_0000 && y == 32'hFFFF_FFFF) ? 32'h0 :
                  $unsigned(sx % sy);
        default: ref_muldiv = (y == 0) ? x :                  // REMU
                  x % y;
      endcase
    end
  endfunction

  int errors = 0;
  int n_ops  = 0;
  int max_cycles = 0;
  int n_div = 0;
  int div_cycles = 0;
  function automatic int lz32(input logic [31:0] v);
    int r;
    begin
      r = 32;
      for (int i = 0; i < 32; i++) if (v[i]) r = 31 - i;
      lz32 = r;
    end
  endfunction
  function automatic int div_latency(input logic [2:0] f3, input logic [31:0] x, input logic [31:0] y);
    logic [31:0] ux, uy;
    int n;
    begin
      ux = (!f3[0] && x[31]) ? -x : x;
      uy = (!f3[0] && y[31]) ? -y : y;
      if (y == 0 || (!f3[0] && x == 32'h8000_0000 && y == 32'hFFFF_FFFF) || ux < uy)
        div_latency = 2;
      else begin
        n = lz32(uy) - lz32(ux);
        div_latency = 4 + (n / 2);
      end
    end
  endfunction

  function automatic string opname(input logic [2:0] f3);
    case (f3)
      3'b000: opname = "mul";    3'b001: opname = "mulh";
      3'b010: opname = "mulhsu"; 3'b011: opname = "mulhu";
      3'b100: opname = "div";    3'b101: opname = "divu";
      3'b110: opname = "rem";    default: opname = "remu";
    endcase
  endfunction

  task automatic run_op(input logic [2:0] f3,
                        input logic [31:0] x, input logic [31:0] y);
    logic [31:0] expected;
    int cyc;
    begin
      expected = ref_muldiv(f3, x, y);
      @(negedge clk);
      funct3 = f3;  a = x;  b = y;  start = 1'b1;
      @(negedge clk);
      start = 1'b0;
      cyc = 0;
      while (!done && cyc < 100) begin
        @(negedge clk);
        cyc++;
      end
      n_ops++;
      if (cyc > max_cycles) max_cycles = cyc;
      if (!done) begin
        $display("FAIL %s(%08h, %08h): TIMEOUT - done never asserted",
                 opname(f3), x, y);
        errors++;
      end else if (result !== expected) begin
        $display("FAIL %s(%08h, %08h): got %08h, expected %08h",
                 opname(f3), x, y, result, expected);
        errors++;
      end else if (f3[2] && cyc != div_latency(f3, x, y)) begin
        $display("FAIL %s(%08h, %08h): latency %0d, model %0d",
                 opname(f3), x, y, cyc, div_latency(f3, x, y));
        errors++;
      end
      if (f3[2]) begin n_div++; div_cycles += cyc; end
      @(negedge clk);
    end
  endtask

  logic [31:0] pa [0:13];
  logic [31:0] pb [0:13];

  task automatic fill_pairs;
    pa[0]=32'd6;          pb[0]=32'd7;
    pa[1]=32'h0001_0000;  pb[1]=32'h0001_0000;  // low-bits-only product
    pa[2]=32'hFFFF_FFFF;  pb[2]=32'hFFFF_FFFF;  // -1*-1 / all-ones
    pa[3]=32'd7;          pb[3]=32'd2;
    pa[4]=-32'd7;         pb[4]=32'd2;          // the four sign quadrants
    pa[5]=32'd7;          pb[5]=-32'd2;
    pa[6]=-32'd7;         pb[6]=-32'd2;
    pa[7]=32'd5;          pb[7]=32'd0;          // divide by zero
    pa[8]=32'd0;          pb[8]=32'd5;          // zero dividend
    pa[9]=32'h8000_0000;  pb[9]=32'hFFFF_FFFF;  // overflow case
    pa[10]=32'h8000_0000; pb[10]=32'd1;
    pa[11]=32'h8000_0000; pb[11]=32'd2;
    pa[12]=32'h7FFF_FFFF; pb[12]=32'h7FFF_FFFF;
    pa[13]=32'd0;         pb[13]=32'd0;
  endtask

  initial begin
    $dumpfile("waves_md.vcd");
    $dumpvars(0, tb_muldiv);
    start = 0;  funct3 = 0;  a = 0;  b = 0;

    repeat (4) @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(negedge clk);

    // directed: all 8 ops x all pairs
    fill_pairs();
    for (int p = 0; p < 14; p++)
      for (int f = 0; f < 8; f++)
        run_op(f[2:0], pa[p], pb[p]);

    // random
    for (int i = 0; i < 200; i++)
      run_op($urandom_range(0,7), $urandom(), $urandom());

    for (int i = 0; i < 3000; i++)
      run_op(3'b100 | 3'($urandom_range(0,3)), $urandom(), $urandom() >> $urandom_range(0,31));
    // exhaustive small operands, all four divide ops
    for (int x = -40; x <= 40; x++)
      for (int y = -40; y <= 40; y++)
        for (int f = 4; f < 8; f++)
          run_op(f[2:0], x, y);

    if (errors == 0)
      $display("=== ALL %0d OPERATIONS PASSED (max latency %0d cycles; %0d divides, average %0d.%02d cycles) ===",
               n_ops, max_cycles, n_div, div_cycles / n_div, (100 * div_cycles / n_div) % 100);
    else
      $display("=== %0d/%0d OPERATIONS FAILED ===", errors, n_ops);
    $finish;
  end

  initial begin
    #20_000_000;
    $display("GLOBAL TIMEOUT - testbench hung");
    $finish;
  end

endmodule
