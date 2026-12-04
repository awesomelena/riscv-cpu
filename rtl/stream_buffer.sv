`timescale 1ns/1ps
module stream_buffer #(
    parameter int MODE       = 1,
    parameter int LINE_BYTES = 32
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        up_req_valid,
    output logic        up_req_ready,
    input  logic [31:0] up_req_addr,
    input  logic        up_req_we,
    input  logic [31:0] up_req_wdata,
    input  logic [3:0]  up_req_wstrb,
    input  logic [7:0]  up_req_len,
    output logic        up_resp_valid,
    output logic [31:0] up_resp_rdata,
    input  logic        up_refill_ready,

    output logic        dn_req_valid,
    input  logic        dn_req_ready,
    output logic [31:0] dn_req_addr,
    output logic        dn_req_we,
    output logic [31:0] dn_req_wdata,
    output logic [3:0]  dn_req_wstrb,
    output logic [7:0]  dn_req_len,
    input  logic        dn_resp_valid,
    input  logic [31:0] dn_resp_rdata,

    output logic [31:0] dbg_hits,
    output logic [31:0] dbg_hit_wait_cycles,
    output logic [31:0] dbg_pf_issued,
    output logic [31:0] dbg_pf_unused
);
    localparam int WORDS = LINE_BYTES / 4;
    localparam int OFF   = $clog2(LINE_BYTES);
    localparam int LW    = 32 - OFF;
    localparam int BW    = $clog2(WORDS);
    localparam int NS    = 2;
    localparam logic [7:0]    LEN_LINE  = WORDS;
    localparam logic [BW-1:0] LAST_BEAT = WORDS - 1;

    localparam logic [2:0] S_EMPTY = 3'd0, S_PEND = 3'd1, S_FULL = 3'd2,
                           S_SERVE = 3'd3, S_DEAD = 3'd4;

    logic [2:0]    st   [0:NS-1];
    logic [LW-1:0] line [0:NS-1];
    logic          first_q;
    logic [NS-1:0] live;
    logic [NS-1:0] is_empty;
    always_comb begin
        for (int s = 0; s < NS; s++) begin
            live[s]     = (st[s] == S_PEND) || (st[s] == S_FULL);
            is_empty[s] = (st[s] == S_EMPTY);
        end
    end

    logic          in_valid_q;
    logic [31:0]   in_addr_q;
    logic          in_we_q;
    logic [7:0]    in_len_q;
    logic          in_line_rd_q;
    logic [NS-1:0] in_match_q;
    logic [LW-1:0] in_line;
    assign in_line      = in_addr_q[31:OFF];
    assign up_req_ready = !in_valid_q;

    logic up_accept;
    assign up_accept = up_req_valid && !in_valid_q;

    logic [NS-1:0] hit_vec;
    logic          in_hit, demand_go;
    assign hit_vec   = {NS{in_valid_q && in_line_rd_q}} & in_match_q & live;
    assign in_hit    = |hit_vec;
    assign demand_go = in_valid_q && !in_hit;

    logic          serving_q;
    logic          serve_slot_q;
    logic [BW-1:0] serve_beat_q;
    logic          hit_start;
    logic          hit_slot;
    assign hit_slot  = hit_vec[1];
    assign hit_start = in_hit && !serving_q && (st[hit_slot] == S_FULL);

    logic serve_beat, serve_done;
    assign serve_beat = serving_q && up_refill_ready;
    assign serve_done = serve_beat && (serve_beat_q == LAST_BEAT);

    logic          stream_on_q;
    logic [LW-1:0] pf_line_q;
    logic [LW-1:0] last_miss_q;
    logic          last_miss_v_q;

    logic          dq_pf   [0:1];
    logic          dq_slot [0:1];
    logic [7:0]    dq_len  [0:1];
    logic          dq_head, dq_tail;
    logic [1:0]    dq_count;
    logic [7:0]    dq_beats;
    logic          dq_head_pf;
    assign dq_head_pf = dq_pf[dq_head];

    logic          pf_go, pf_slot;
    assign pf_slot = !is_empty[0];
    assign pf_go   = !demand_go && stream_on_q && (|is_empty) && (dq_count != 2'd2);
    assign dn_req_valid = demand_go || pf_go;
    assign dn_req_addr  = demand_go ? in_addr_q : {pf_line_q, {OFF{1'b0}}};
    assign dn_req_we    = demand_go && in_we_q;
    assign dn_req_len   = demand_go ? in_len_q  : LEN_LINE;
    assign dn_req_wdata = up_req_wdata;
    assign dn_req_wstrb = up_req_wstrb;

    logic dn_fire, fwd_fire, pf_fire;
    assign dn_fire  = dn_req_valid && dn_req_ready;
    assign fwd_fire = dn_fire && demand_go;
    assign pf_fire  = dn_fire && !demand_go;

    logic fwd_refill, fwd_write, restart;
    assign fwd_refill = fwd_fire && in_line_rd_q;
    assign fwd_write  = fwd_fire && in_we_q;
    assign restart    = fwd_refill &&
                        ((MODE == 1) || (last_miss_v_q && (in_line == last_miss_q + 1'b1)));

    logic          sb_rvalid_q;
    logic [31:0]   sb_rdata_q;
    logic          fwd_resp;
    assign fwd_resp      = dn_resp_valid && !dq_head_pf;
    assign up_resp_valid = sb_rvalid_q || fwd_resp;
    assign up_resp_rdata = sb_rvalid_q ? sb_rdata_q : dn_resp_rdata;

    logic          pfw_valid_q, pfw_last_q, pfw_slot_q;
    logic [BW:0]   pfw_addr_q;
    logic [31:0]   pfw_data_q;

    logic [31:0] sb_mem [0:NS*WORDS-1];
    always_ff @(posedge clk) begin
        if (pfw_valid_q) sb_mem[pfw_addr_q] <= pfw_data_q;
    end
    logic [31:0] sb_rd;
    assign sb_rd = sb_mem[{serve_slot_q, serve_beat_q}];
    initial for (int i = 0; i < NS*WORDS; i++) sb_mem[i] = 32'h0;

    logic [2:0] st_n [0:NS-1];
    logic       kill [0:NS-1];
    always_comb begin
        for (int s = 0; s < NS; s++) begin
            st_n[s] = st[s];
            if (pfw_valid_q && pfw_last_q && (pfw_slot_q == s))
                st_n[s] = (st[s] == S_PEND) ? S_FULL : S_EMPTY;
            kill[s] = restart
                   || (fwd_write && in_match_q[s])
                   || (hit_start && (hit_slot != s) && live[s] && (first_q == s));
            if (kill[s]) begin
                if (st_n[s] == S_FULL) st_n[s] = S_EMPTY;
                if (st_n[s] == S_PEND) st_n[s] = S_DEAD;
            end
            if (pf_fire && (pf_slot == s))          st_n[s] = S_PEND;
            if (hit_start && (hit_slot == s))       st_n[s] = S_SERVE;
            if (serve_done && (serve_slot_q == s))  st_n[s] = S_EMPTY;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int s = 0; s < NS; s++) begin
                st[s]   <= S_EMPTY;
                line[s] <= '0;
            end
            first_q       <= 1'b0;
            in_valid_q    <= 1'b0;
            serving_q     <= 1'b0;
            serve_slot_q  <= 1'b0;
            serve_beat_q  <= '0;
            stream_on_q   <= 1'b0;
            pf_line_q     <= '0;
            last_miss_q   <= '0;
            last_miss_v_q <= 1'b0;
            dq_head       <= 1'b0;
            dq_tail       <= 1'b0;
            dq_count      <= 2'd0;
            dq_beats      <= 8'd0;
            for (int e = 0; e < 2; e++) begin
                dq_pf[e]   <= 1'b0;
                dq_slot[e] <= 1'b0;
                dq_len[e]  <= 8'd0;
            end
            sb_rvalid_q   <= 1'b0;
            pfw_valid_q   <= 1'b0;
            pfw_last_q    <= 1'b0;
            pfw_slot_q    <= 1'b0;
        end else begin
            for (int s = 0; s < NS; s++) st[s] <= st_n[s];

            if (up_accept)                    in_valid_q <= 1'b1;
            else if (fwd_fire || hit_start)   in_valid_q <= 1'b0;

            if (pf_fire) begin
                line[pf_slot] <= pf_line_q;
                pf_line_q     <= pf_line_q + 1'b1;
                first_q       <= live[!pf_slot] ? !pf_slot : pf_slot;
            end
            if (restart) begin
                stream_on_q <= 1'b1;
                pf_line_q   <= in_line + 1'b1;
            end
            if (fwd_refill) begin
                last_miss_q   <= in_line;
                last_miss_v_q <= 1'b1;
            end

            if (hit_start) begin
                serving_q    <= 1'b1;
                serve_slot_q <= hit_slot;
                serve_beat_q <= '0;
            end else if (serve_beat) begin
                serve_beat_q <= serve_beat_q + 1'b1;
                if (serve_done) serving_q <= 1'b0;
            end
            sb_rvalid_q <= serve_beat;

            if (dn_fire) begin
                dq_pf  [dq_tail] <= pf_fire;
                dq_slot[dq_tail] <= pf_slot;
                dq_len [dq_tail] <= (dn_req_len <= 8'd1) ? 8'd1 : dn_req_len;
                dq_tail          <= ~dq_tail;
            end
            if (dn_resp_valid) begin
                if (dq_beats == dq_len[dq_head] - 8'd1) begin
                    dq_beats <= 8'd0;
                    dq_head  <= ~dq_head;
                end else begin
                    dq_beats <= dq_beats + 8'd1;
                end
            end
            case ({dn_fire, dn_resp_valid && (dq_beats == dq_len[dq_head] - 8'd1)})
                2'b10:   dq_count <= dq_count + 2'd1;
                2'b01:   dq_count <= dq_count - 2'd1;
                default: dq_count <= dq_count;
            endcase

            pfw_valid_q <= dn_resp_valid && dq_head_pf;
            pfw_last_q  <= (dq_beats == LEN_LINE - 8'd1);
            pfw_slot_q  <= dq_slot[dq_head];
        end
    end

    always_ff @(posedge clk) begin
        if (!in_valid_q) begin
            in_addr_q    <= up_req_addr;
            in_we_q      <= up_req_we;
            in_len_q     <= up_req_len;
            in_line_rd_q <= !up_req_we && (up_req_len == LEN_LINE);
        end
        for (int s = 0; s < NS; s++) begin
            if (!in_valid_q)
                in_match_q[s] <= (pf_fire && (pf_slot == s))
                               ? (up_req_addr[31:OFF] == pf_line_q)
                               : (up_req_addr[31:OFF] == line[s]);
            else if (pf_fire && (pf_slot == s))
                in_match_q[s] <= (in_line == pf_line_q);
        end
        sb_rdata_q <= sb_rd;
        pfw_data_q <= dn_resp_rdata;
        pfw_addr_q <= {dq_slot[dq_head], dq_beats[BW-1:0]};
    end

    logic [1:0] n_unused;
    always_comb begin
        n_unused = 2'd0;
        for (int s = 0; s < NS; s++) begin
            if (st[s] == S_FULL && st_n[s] == S_EMPTY)          n_unused = n_unused + 2'd1;
            else if (st[s] == S_DEAD && st_n[s] == S_EMPTY)     n_unused = n_unused + 2'd1;
        end
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dbg_hits            <= '0;
            dbg_hit_wait_cycles <= '0;
            dbg_pf_issued       <= '0;
            dbg_pf_unused       <= '0;
        end else begin
            if (hit_start)                    dbg_hits            <= dbg_hits + 32'd1;
            if (in_hit && !hit_start)         dbg_hit_wait_cycles <= dbg_hit_wait_cycles + 32'd1;
            if (pf_fire)                      dbg_pf_issued       <= dbg_pf_issued + 32'd1;
            dbg_pf_unused <= dbg_pf_unused + {30'd0, n_unused};
        end
    end

`ifndef SYNTHESIS
    logic [31:0] sh_wdata;
    logic [3:0]  sh_wstrb;
    always_ff @(posedge clk) if (up_accept) begin
        sh_wdata <= up_req_wdata;
        sh_wstrb <= up_req_wstrb;
    end
    always_ff @(posedge clk) if (rst_n) begin
        if (fwd_fire && in_we_q && (in_len_q <= 8'd1) &&
            ({dn_req_wdata, dn_req_wstrb} !== {sh_wdata, sh_wstrb}))
            $fatal(1, "stream_buffer: single-write data changed between our accept and the arbiter's");
        if (hit_start && (dq_count != 2'd0) &&
            (!dq_pf[dq_head] || (dq_count == 2'd2 && !dq_pf[~dq_head])))
            $fatal(1, "stream_buffer: hit while a forwarded D$ transaction is outstanding");
        if (sb_rvalid_q && fwd_resp)
            $fatal(1, "stream_buffer: buffer beat and memory beat in the same cycle");
        if (dn_resp_valid && dq_count == 2'd0)
            $fatal(1, "stream_buffer: response with nothing outstanding");
        if (dn_fire && dq_count == 2'd2 && !(dn_resp_valid && dq_beats == dq_len[dq_head] - 8'd1))
            $fatal(1, "stream_buffer: more than two transactions outstanding");
        if (live[0] && live[1] && line[0] == line[1])
            $fatal(1, "stream_buffer: two live slots hold line %h", line[0]);
        if (fwd_write && serving_q && (in_line == line[serve_slot_q]))
            $fatal(1, "stream_buffer: write to the line being served");
        if (pfw_valid_q && !(st[pfw_slot_q] == S_PEND || st[pfw_slot_q] == S_DEAD))
            $fatal(1, "stream_buffer: prefetch data for slot %0d in state %0d", pfw_slot_q, st[pfw_slot_q]);
    end
    logic [31:0] sv_addr_q;
    always_ff @(posedge clk) sv_addr_q <= {line[serve_slot_q], serve_beat_q, 2'b00};
`endif
endmodule
