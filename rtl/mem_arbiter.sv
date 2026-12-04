`timescale 1ns/1ps
module mem_arbiter (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        i_req_valid,
    output logic        i_req_ready,
    input  logic [31:0] i_req_addr,
    input  logic        i_req_we,
    input  logic [31:0] i_req_wdata,
    input  logic [3:0]  i_req_wstrb,
    input  logic [7:0]  i_req_len,
    output logic        i_resp_valid,
    output logic [31:0] i_resp_rdata,

    input  logic        d_req_valid,
    input  logic        d_pair,
    output logic        d_req_ready,
    input  logic [31:0] d_req_addr,
    input  logic        d_req_we,
    input  logic [31:0] d_req_wdata,
    input  logic [3:0]  d_req_wstrb,
    input  logic [7:0]  d_req_len,
    output logic        d_resp_valid,
    output logic [31:0] d_resp_rdata,

    output logic        mem_req_valid,
    input  logic        mem_req_ready,
    output logic [31:0] mem_req_addr,
    output logic        mem_req_we,
    output logic [31:0] mem_req_wdata,
    output logic [3:0]  mem_req_wstrb,
    output logic [7:0]  mem_req_len,
    input  logic        mem_resp_valid,
    input  logic [31:0] mem_resp_rdata,

    output logic [31:0] dbg_i_starve_cycles,
    output logic [31:0] dbg_both_outstanding
);
    localparam bit OWN_D = 1'b0;
    localparam bit OWN_I = 1'b1;

    logic       owner_q [0:1];
    logic [7:0] len_q   [0:1];
    logic       we_q    [0:1];
    logic       head_ptr, tail_ptr;
    logic [1:0] q_count;
    logic [7:0] beats_seen;

    logic       fifo_push, fifo_pop, current_owner;
    logic       wr_outstanding;

    logic i_grant, d_grant, slot_free;
    assign slot_free = mem_req_ready && (q_count < 2'd2);
    assign d_grant   = slot_free &&  d_req_valid && !(d_req_we && wr_outstanding)
                                 && !(d_pair && !d_req_we && (q_count != 2'd0));
    assign i_grant   = slot_free && !d_grant && i_req_valid
                                 && !(i_req_we && wr_outstanding) && !d_pair;

    assign d_req_ready   = d_grant;
    assign i_req_ready   = i_grant;
    assign fifo_push     = d_grant || i_grant;
    assign current_owner = d_grant ? OWN_D : OWN_I;

    assign mem_req_valid = fifo_push;
    assign mem_req_addr  = d_grant ? d_req_addr : i_req_addr;
    assign mem_req_we    = d_grant ? d_req_we   : i_req_we;
    assign mem_req_len   = d_grant ? d_req_len  : i_req_len;

    logic head_is_write, head_is_write_q;
    assign head_is_write = (q_count != 2'd0) && we_q[head_ptr];
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) head_is_write_q <= 1'b0;
        else        head_is_write_q <= head_is_write;
    end

    logic wdata_from_head;
    assign wdata_from_head = head_is_write || head_is_write_q;

    assign mem_req_wdata = d_req_wdata;
    assign mem_req_wstrb = d_req_wstrb;

`ifndef SYNTHESIS
    logic [35:0] old_w;
    always_comb begin
        if (wdata_from_head)
            old_w = (owner_q[head_ptr] == OWN_I) ? {i_req_wdata, i_req_wstrb} : {d_req_wdata, d_req_wstrb};
        else
            old_w = d_grant ? {d_req_wdata, d_req_wstrb} : {i_req_wdata, i_req_wstrb};
    end
    always_ff @(posedge clk) if (rst_n) begin
        if (i_req_valid && i_req_we)
            $fatal(1, "arbiter: the I$ requested a WRITE - lever 17's premise is gone");
        if ((fifo_push && mem_req_we && !wdata_from_head) || (head_is_write && mem_resp_valid))
            if ({mem_req_wdata, mem_req_wstrb} !== old_w)
                $fatal(1, "SHADOW: arbiter write data (lever 17) diverged from the old select");
        if (fifo_push && mem_req_we && wdata_from_head)
            $fatal(1, "arbiter: a write accepted inside another write's data window");
    end
`endif

    always_comb begin
        fifo_pop = 1'b0;
        if ((q_count != 2'd0) && mem_resp_valid &&
            (beats_seen == len_q[head_ptr] - 8'd1))
            fifo_pop = 1'b1;
    end

    always_comb begin
        i_resp_valid = 1'b0;
        d_resp_valid = 1'b0;
        i_resp_rdata = mem_resp_rdata;
        d_resp_rdata = mem_resp_rdata;
        if ((q_count != 2'd0) && mem_resp_valid) begin
            if (owner_q[head_ptr] == OWN_I) i_resp_valid = 1'b1;
            else                            d_resp_valid = 1'b1;
        end
    end

    integer z;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            head_ptr   <= 1'b0;
            tail_ptr   <= 1'b0;
            q_count    <= 2'd0;
            beats_seen <= 8'd0;
            for (z = 0; z < 2; z = z + 1) begin
                owner_q[z] <= OWN_D;
                len_q[z]   <= 8'd0;
                we_q[z]    <= 1'b0;
            end
        end else begin
            if (fifo_push) begin
                owner_q[tail_ptr] <= current_owner;
                we_q   [tail_ptr] <= mem_req_we;
                len_q  [tail_ptr] <= (mem_req_len <= 8'd1) ? 8'd1 : mem_req_len;
                tail_ptr          <= ~tail_ptr;
            end

            if ((q_count != 2'd0) && mem_resp_valid) begin
                if (fifo_pop) begin
                    head_ptr   <= ~head_ptr;
                    beats_seen <= 8'd0;
                end else begin
                    beats_seen <= beats_seen + 8'd1;
                end
            end

            case ({fifo_push, fifo_pop})
                2'b10:   q_count <= q_count + 2'd1;
                2'b01:   q_count <= q_count - 2'd1;
                default: q_count <= q_count;
            endcase
        end
    end

    always_comb begin
        wr_outstanding = 1'b0;
        if (q_count != 2'd0) begin
            if (we_q[head_ptr]) wr_outstanding = 1'b1;
            if ((q_count == 2'd2) && we_q[~head_ptr]) wr_outstanding = 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dbg_i_starve_cycles  <= 32'd0;
            dbg_both_outstanding <= 32'd0;
        end else begin
            if (i_req_valid && !i_req_ready)
                dbg_i_starve_cycles <= dbg_i_starve_cycles + 32'd1;
            if (q_count == 2'd2)
                dbg_both_outstanding <= dbg_both_outstanding + 32'd1;
        end
    end
endmodule
