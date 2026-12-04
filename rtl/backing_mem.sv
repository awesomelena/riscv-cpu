`timescale 1ns/1ps
module backing_mem #(
    parameter int    SIZE_KB   = 64,
    parameter int    LATENCY   = 30,
    parameter INIT_FILE = ""
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        req_valid,
    output logic        req_ready,
    input  logic [31:0] req_addr,
    input  logic        req_we,
    input  logic [31:0] req_wdata,
    input  logic [3:0]  req_wstrb,
    input  logic [7:0]  req_len,
    output logic        resp_valid,
    output logic [31:0] resp_rdata
);
    localparam int WORDS = SIZE_KB * 1024 / 4;
    localparam int AW    = $clog2(WORDS);
    localparam int DW    = $clog2(LATENCY+1);

    logic [31:0] mem [0:WORDS-1];

    initial begin
        for (int i = 0; i < WORDS; i++) mem[i] = 32'h0;
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    logic [31:0]  q_addr  [0:1];
    logic         q_we    [0:1];
    logic [31:0]  q_wdata [0:1];
    logic [3:0]   q_wstrb [0:1];
    logic [7:0]   q_len   [0:1];
    logic [DW:0]  q_delay [0:1];
    logic         q_valid [0:1];

    logic         head_ptr, tail_ptr;
    logic [1:0]   q_count;

    logic         fifo_push, fifo_pop;

    assign req_ready = (q_count < 2'd2);
    assign fifo_push = req_valid && req_ready;

    typedef enum logic { WAIT, STREAM } state_e;
    state_e state;

    logic [7:0]    beat_q;
    logic [AW-1:0] stream_addr_q;
    logic [AW-1:0] wr_idx_q;
    logic [AW-1:0] head_word_idx;
    assign head_word_idx = q_addr[head_ptr][2 +: AW];

    logic last_beat;
    always_comb begin
        last_beat = 1'b0;
        if (state == STREAM) begin
            if (q_we[head_ptr] && q_len[head_ptr] <= 8'd1) last_beat = 1'b1;
            else if (beat_q == q_len[head_ptr] - 8'd1)     last_beat = 1'b1;
        end
    end
    assign fifo_pop = last_beat;

    integer z;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (z = 0; z < 2; z = z + 1) q_valid[z] <= 1'b0;
            head_ptr   <= 1'b0;
            tail_ptr   <= 1'b0;
            q_count    <= 2'd0;
            state      <= WAIT;
            resp_valid <= 1'b0;
            beat_q     <= 8'd0;
        end else begin
            resp_valid <= 1'b0;

            if (!q_valid[tail_ptr]) begin
                q_addr [tail_ptr] <= req_addr;
                q_we   [tail_ptr] <= req_we;
                q_wdata[tail_ptr] <= req_wdata;
                q_wstrb[tail_ptr] <= req_wstrb;
                q_len  [tail_ptr] <= (req_len <= 8'd1) ? 8'd1 : req_len;
                q_delay[tail_ptr] <= LATENCY[DW:0];
            end
            if (fifo_push) begin
                q_valid[tail_ptr] <= 1'b1;
                tail_ptr          <= ~tail_ptr;
            end

            if (fifo_pop) begin
                q_valid[head_ptr] <= 1'b0;
                head_ptr          <= ~head_ptr;
            end

            case ({fifo_push, fifo_pop})
                2'b10:   q_count <= q_count + 2'd1;
                2'b01:   q_count <= q_count - 2'd1;
                default: q_count <= q_count;
            endcase

            for (z = 0; z < 2; z = z + 1)
                if (q_valid[z] && q_delay[z] != '0)
                    q_delay[z] <= q_delay[z] - 1'b1;

            case (state)
                WAIT: begin
                    if (q_valid[head_ptr] && q_delay[head_ptr] <= {{DW{1'b0}}, 1'b1}) begin
                        state         <= STREAM;
                        stream_addr_q <= head_word_idx;
                        beat_q        <= 8'd0;
                    end
                end
                STREAM: begin
                    resp_valid <= 1'b1;
                    if (last_beat) begin
                        state  <= WAIT;
                        beat_q <= 8'd0;
                    end else begin
                        stream_addr_q <= stream_addr_q + 1'b1;
                        beat_q        <= beat_q + 8'd1;
                    end
                end
                default: state <= WAIT;
            endcase
        end
    end

    logic          mem_wr_en;
    logic [31:0]   mem_wr_data;
    logic [3:0]    mem_wr_strb;
    logic [AW-1:0] mem_wr_idx;

    logic wr_burst_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) wr_burst_q <= 1'b0;
        else        wr_burst_q <= q_valid[head_ptr] && q_we[head_ptr]
                                  && (q_len[head_ptr] > 8'd1);
    end

    always_comb begin
        if (wr_burst_q) begin
            mem_wr_en   = resp_valid;
            mem_wr_idx  = wr_idx_q;
            mem_wr_data = req_wdata;
            mem_wr_strb = req_wstrb;
        end else begin
            mem_wr_en   = (state == STREAM) && q_we[head_ptr];
            mem_wr_idx  = stream_addr_q;
            mem_wr_data = q_wdata[head_ptr];
            mem_wr_strb = q_wstrb[head_ptr];
        end
    end

    always_ff @(posedge clk) wr_idx_q <= stream_addr_q;

    always_ff @(posedge clk) begin
        if (mem_wr_en) begin
            if (mem_wr_strb[0]) mem[mem_wr_idx][7:0]   <= mem_wr_data[7:0];
            if (mem_wr_strb[1]) mem[mem_wr_idx][15:8]  <= mem_wr_data[15:8];
            if (mem_wr_strb[2]) mem[mem_wr_idx][23:16] <= mem_wr_data[23:16];
            if (mem_wr_strb[3]) mem[mem_wr_idx][31:24] <= mem_wr_data[31:24];
        end
        if (state == STREAM && !q_we[head_ptr])
            resp_rdata <= mem[stream_addr_q];
    end

`ifndef SYNTHESIS
    logic [31:0] sh_addr [0:1];
    logic        sh_we   [0:1];
    logic [31:0] sh_wdata[0:1];
    logic [3:0]  sh_wstrb[0:1];
    logic [7:0]  sh_len  [0:1];
    always_ff @(posedge clk) if (rst_n && fifo_push) begin
        sh_addr [tail_ptr] <= req_addr;
        sh_we   [tail_ptr] <= req_we;
        sh_wdata[tail_ptr] <= req_wdata;
        sh_wstrb[tail_ptr] <= req_wstrb;
        sh_len  [tail_ptr] <= (req_len <= 8'd1) ? 8'd1 : req_len;
    end
    always_ff @(posedge clk) if (rst_n) begin
        for (int s = 0; s < 2; s++)
            if (q_valid[s] && ({q_addr[s], q_we[s], q_wdata[s], q_wstrb[s], q_len[s]}
                            !== {sh_addr[s], sh_we[s], sh_wdata[s], sh_wstrb[s], sh_len[s]}))
                $fatal(1, "SHADOW: backing_mem queue payload (lever 11) diverged in slot %0d", s);
    end

    always_ff @(posedge clk) begin
        if (rst_n && q_valid[0] && q_valid[1] && q_we[0] && q_we[1])
            $fatal(1, "backing_mem: two writes outstanding - wdata channel is ambiguous");
    end
`endif
endmodule
