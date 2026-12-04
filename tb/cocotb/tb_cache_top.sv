`timescale 1ns/1ps

module tb_cache_top #(
    parameter int SETS = 128,
    parameter int WAYS = 1,
    parameter bit WRITE_BACK = 0,
    parameter int POLICY = 0,  // 0=LRU, 1=1b ... 6=SLRU (matches cache.sv)
    parameter bit PREREAD = 0
);
    initial $display("[tb_cache_top] config: SETS=%0d WAYS=%0d WB=%0d POLICY=%0d PREREAD=%0d", SETS, WAYS, WRITE_BACK, POLICY, PREREAD);
    logic clk = 0, rst_n;
    always #5 clk = ~clk;   // 100 MHz

    logic        cpu_req_valid, cpu_req_ready, cpu_req_we;
    logic [31:0] cpu_req_addr, cpu_req_wdata;
    logic [3:0]  cpu_req_wstrb;
    logic        cpu_resp_valid;
    logic [31:0] cpu_resp_rdata;
    logic        invalidate;

    logic        m_valid, m_ready, m_we, m_rvalid;
    logic [31:0] m_addr, m_wdata, m_rdata;
    logic [3:0]  m_wstrb;
    logic [7:0]  m_len;

    logic stat_hit, stat_miss, stat_writeback;

    cache #(.SETS(SETS), .WAYS(WAYS), .LINE_BYTES(32), .I_CACHE(0), .WRITE_BACK(WRITE_BACK), .POLICY(POLICY),
            .PREREAD(PREREAD)) u_cache (
        .clk(clk), .rst_n(rst_n),
        .cpu_req_valid(cpu_req_valid), .cpu_req_ready(cpu_req_ready),
        .cpu_req_addr(cpu_req_addr),   .cpu_req_we(cpu_req_we),
        .cpu_req_wdata(cpu_req_wdata), .cpu_req_wstrb(cpu_req_wstrb),
        .cpu_resp_valid(cpu_resp_valid), .cpu_resp_rdata(cpu_resp_rdata),
        .invalidate(invalidate),
        
        .cpu_pre_addr(cpu_req_addr[11:0]),
        .cpu_pre_load(!(cpu_req_valid && !cpu_req_ready)),
        .mem_req_valid(m_valid), .mem_req_ready(m_ready),
        .mem_req_addr(m_addr),   .mem_req_we(m_we),
        .mem_req_wdata(m_wdata), .mem_req_wstrb(m_wstrb),
        .mem_req_len(m_len),
        .mem_resp_valid(m_rvalid), .mem_resp_rdata(m_rdata),
        .stat_hit(stat_hit), .stat_miss(stat_miss), .stat_writeback(stat_writeback)
    );

    backing_mem #(.SIZE_KB(64), .LATENCY(30)) u_mem (
        .clk(clk), .rst_n(rst_n),
        .req_valid(m_valid), .req_ready(m_ready),
        .req_addr(m_addr),   .req_we(m_we),
        .req_wdata(m_wdata), .req_wstrb(m_wstrb), .req_len(m_len),
        .resp_valid(m_rvalid), .resp_rdata(m_rdata)
    );

    initial begin
        if ($test$plusargs("waves")) begin
            $dumpfile("waves_cache.vcd");
            $dumpvars(0, tb_cache_top);
        end
    end
endmodule
