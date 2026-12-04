`timescale 1ns/1ps

module tb_mem;
  logic clk=0, rst_n=0;
  always #5 clk = ~clk;

  logic        i_v=0, i_r, i_we=0, i_rv;  logic [31:0] i_a=0, i_wd=0, i_rd;
  logic [3:0]  i_ws=0; logic [7:0] i_len=0;
  logic        d_v=0, d_r, d_we=0, d_rv;  logic [31:0] d_a=0, d_wd=0, d_rd;
  logic [3:0]  d_ws=0; logic [7:0] d_len=0;
  logic        m_v, m_r, m_we, m_rv; logic [31:0] m_a, m_wd, m_rd;
  logic [3:0]  m_ws; logic [7:0] m_len;

  mem_arbiter u_arb (.clk(clk), .rst_n(rst_n),
    .i_req_valid(i_v), .i_req_ready(i_r), .i_req_addr(i_a), .i_req_we(i_we),
    .i_req_wdata(i_wd), .i_req_wstrb(i_ws), .i_req_len(i_len),
    .i_resp_valid(i_rv), .i_resp_rdata(i_rd),
    .d_req_valid(d_v), .d_req_ready(d_r), .d_pair(1'b0), .d_req_addr(d_a), .d_req_we(d_we),
    .d_req_wdata(d_wd), .d_req_wstrb(d_ws), .d_req_len(d_len),
    .d_resp_valid(d_rv), .d_resp_rdata(d_rd),
    .mem_req_valid(m_v), .mem_req_ready(m_r), .mem_req_addr(m_a),
    .mem_req_we(m_we), .mem_req_wdata(m_wd), .mem_req_wstrb(m_ws),
    .mem_req_len(m_len), .mem_resp_valid(m_rv), .mem_resp_rdata(m_rd),
    .dbg_i_starve_cycles(), .dbg_both_outstanding());

  backing_mem #(.SIZE_KB(64), .LATENCY(10)) u_mem (.clk(clk), .rst_n(rst_n),
    .req_valid(m_v), .req_ready(m_r), .req_addr(m_a), .req_we(m_we),
    .req_wdata(m_wd), .req_wstrb(m_ws), .req_len(m_len),
    .resp_valid(m_rv), .resp_rdata(m_rd));

  int i_beats=0, d_beats=0, errors=0, w=0;
  logic [31:0] i_got[$], d_got[$];
  always_ff @(posedge clk) if (rst_n) begin
    if (i_rv) begin i_beats++; i_got.push_back(i_rd); end
    if (d_rv) begin d_beats++; d_got.push_back(d_rd); end
  end

  task automatic seed();
    for (int k=0;k<64;k++) u_mem.mem[k] = 32'hA000_0000 + k;
  endtask

  task automatic wait_idle(int n=200); repeat(n) @(posedge clk); endtask

  initial begin
    repeat(4) @(posedge clk); rst_n=1; seed(); @(posedge clk);

    d_a=0; d_len=8; d_we=0; d_v=1;
    wait(d_r); @(posedge clk); d_v=0;
    wait_idle(60);
    $display("T1 single burst read : d_beats=%0d (expect 8)", d_beats);
    if (d_beats!=8) errors++;
    for (int k=0;k<d_got.size() && k<8;k++)
      if (d_got[k] !== 32'hA000_0000+k) begin
        $display("   T1 DATA MISMATCH beat %0d got %h", k, d_got[k]); errors++;
      end

    d_beats=0; i_beats=0; d_got.delete(); i_got.delete();
    d_a=32'd0;  d_len=8; d_we=0; d_v=1;
    i_a=32'd128; i_len=8; i_we=0; i_v=1;   // word 32 -> A0000020
    wait(d_r); @(posedge clk); d_v=0;
    wait(i_r); @(posedge clk); i_v=0;
    wait_idle(120);
    $display("T2 two outstanding   : d_beats=%0d i_beats=%0d (expect 8 and 8)",
             d_beats, i_beats);
    if (d_beats!=8 || i_beats!=8) errors++;
    for (int k=0;k<i_got.size() && k<8;k++)
      if (i_got[k] !== 32'hA000_0020+k) begin
        $display("   T2 I$ MISROUTE/MISMATCH beat %0d got %h (want %h)",
                 k, i_got[k], 32'hA000_0020+k); errors++;
      end
    for (int k=0;k<d_got.size() && k<8;k++)
      if (d_got[k] !== 32'hA000_0000+k) begin
        $display("   T2 D$ MISMATCH beat %0d got %h", k, d_got[k]); errors++;
      end

    d_beats=0; i_beats=0; d_got.delete(); i_got.delete();
    d_a=32'd256; d_len=8; d_we=1; d_ws=4'hF; d_wd=32'hBEEF_0000; d_v=1;
    wait(d_r); @(posedge clk); d_v=0;
    // stream words 1..7 live, advancing on each observed d_resp_valid
    fork
      begin
        w = 0;
        while (w < 8) begin
          @(posedge clk);
          if (d_rv) begin w = w + 1; d_wd <= 32'hBEEF_0000 + w; end
        end
      end
      begin
        repeat(6) @(posedge clk);
        i_a=32'd0; i_len=8; i_we=0; i_v=1;
        wait(i_r); @(posedge clk); i_v=0;
      end
    join_any
    wait_idle(160);
    $display("T3 wr burst + rd     : d_beats=%0d i_beats=%0d (expect 8 and 8)",
             d_beats, i_beats);
    if (d_beats!=8 || i_beats!=8) errors++;
    for (int k=0;k<8;k++)
      if (u_mem.mem[64+k] !== 32'hBEEF_0000+k) begin
        $display("   T3 WRITE CORRUPT word %0d = %h (want %h)",
                 k, u_mem.mem[64+k], 32'hBEEF_0000+k); errors++;
      end

    $display("\n==== errors = %0d ====", errors);
    $finish;
  end

  initial begin #20000; $display("TIMEOUT"); $finish; end
endmodule
