`timescale 1ns/1ps

module cache #(
    parameter int SETS       = 128,   // unused here - port compatibility
    parameter int WAYS       = 1,
    parameter int LINE_BYTES = 32,
    parameter bit I_CACHE    = 0,
    parameter bit WRITE_BACK = 0,     // ignored - parameter-list parity with the real cache
    parameter int POLICY = 0,         // ignored - same parity reason
    parameter logic [31:0] UNCACHED_HOLE = 32'h8000_8000, // ignored likewise
    parameter bit PREREAD = 0         // ignored likewise
) (
    input  logic        clk,
    input  logic        rst_n,

    // CPU side
    input  logic        cpu_req_valid,
    output logic        cpu_req_ready,
    input  logic [31:0] cpu_req_addr,
    input  logic        cpu_req_we,
    input  logic [31:0] cpu_req_wdata,
    input  logic [3:0]  cpu_req_wstrb,
    output logic        cpu_resp_valid,
    output logic [31:0] cpu_resp_rdata,

    input  logic        invalidate,
    input  logic [11:0] cpu_pre_addr,   // parity with the real cache (unused)
    input  logic        cpu_pre_load,

    // stat ports
    output logic        stat_hit,
    output logic        stat_miss,
    output logic        stat_writeback,
    output logic        busy,   // FENCE.I (nothing to invalidate here)

    // memory side
    output logic        mem_req_valid,
    input  logic        mem_req_ready,
    output logic [31:0] mem_req_addr,
    output logic        mem_req_we,
    output logic [31:0] mem_req_wdata,
    output logic [3:0]  mem_req_wstrb,
    output logic [7:0]  mem_req_len,
    input  logic        mem_resp_valid,
    input  logic [31:0] mem_resp_rdata
);

    typedef enum logic [1:0] { P_IDLE, P_MEM, P_ACCEPT, P_RESP } state_e;
    state_e state;

    logic [31:0] rdata_q;
    logic        was_read_q;

    // CPU handshake outputs
    assign cpu_req_ready  = (state == P_ACCEPT);
    assign cpu_resp_valid = (state == P_RESP);
    assign cpu_resp_rdata = rdata_q;

    // memory request: forwarded verbatim, single word
    assign mem_req_valid = (state == P_IDLE) && cpu_req_valid;
    assign mem_req_addr  = {cpu_req_addr[31:2], 2'b00};
    assign mem_req_we    = cpu_req_we;
    assign mem_req_wdata = cpu_req_wdata;
    assign mem_req_wstrb = cpu_req_wstrb;
    assign mem_req_len   = 8'd1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= P_IDLE;
        end else begin
            case (state)
                // request seen: launch it toward memory
                P_IDLE: if (cpu_req_valid && mem_req_ready) begin
                    was_read_q <= !cpu_req_we;
                    state      <= P_MEM;
                end

                // wait for memory completion (read data / write ack)
                P_MEM: if (mem_resp_valid) begin
                    rdata_q <= mem_resp_rdata;
                    state   <= P_ACCEPT;
                end

                P_ACCEPT: state <= was_read_q ? P_RESP : P_IDLE;

                P_RESP: state <= P_IDLE;
            endcase
        end
    end

    assign busy           = 1'b0;   // parity; no miss state here
    assign stat_hit       = 1'b0;
    assign stat_miss      = cpu_req_valid && cpu_req_ready;  // every accepted access missed (there is no cache)
    assign stat_writeback = 1'b0;

endmodule
