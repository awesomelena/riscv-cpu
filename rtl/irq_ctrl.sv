module irq_ctrl #(
    parameter int DEBOUNCE_CYCLES = 100_000
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic [3:0] btn,
    input  logic [1:0] sw,
    input  logic       reg_we,
    input  logic [31:0] reg_wdata,
    output logic [31:0] reg_rdata,
    output logic       irq_ext
);
    localparam int NSRC = 6;
    localparam int DW = $clog2(DEBOUNCE_CYCLES);

    logic [NSRC-1:0] raw;
    assign raw = {sw, btn};

    logic [NSRC-1:0] sync_0, sync_1;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync_0 <= '0;
            sync_1 <= '0;
        end else begin
            sync_0 <= raw;
            sync_1 <= sync_0;
        end
    end

    logic [NSRC-1:0] debounced;
    logic [DW-1:0]   cnt [NSRC];
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            debounced <= '0;
            for (int i = 0; i < NSRC; i++) cnt[i] <= '0;
        end else begin
            for (int i = 0; i < NSRC; i++) begin
                if (sync_1[i] == debounced[i]) begin
                    cnt[i] <= '0;
                end else if (cnt[i] == DW'(DEBOUNCE_CYCLES-1)) begin
                    debounced[i] <= sync_1[i];
                    cnt[i] <= '0;
                end else begin
                    cnt[i] <= cnt[i] + 1'b1;
                end
            end
        end
    end

    localparam int ARM_CYCLES = DEBOUNCE_CYCLES + 4;
    localparam int ARMW       = $clog2(ARM_CYCLES + 1);
    logic [ARMW-1:0] arm_cnt;
    logic            armed;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            arm_cnt <= '0;
            armed   <= 1'b0;
        end else if (!armed) begin
            if (arm_cnt == ARMW'(ARM_CYCLES)) armed <= 1'b1;
            else                              arm_cnt <= arm_cnt + 1'b1;
        end
    end

    logic [NSRC-1:0] debounced_q, pending;
    logic [NSRC-1:0] set_mask;
    always_comb begin
        set_mask[3:0] = debounced[3:0] & ~debounced_q[3:0];
        set_mask[5:4] = debounced[5:4] ^  debounced_q[5:4];
        if (!armed) set_mask = '0;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            debounced_q <= '0;
            pending     <= '0;
        end else begin
            debounced_q <= debounced;
            pending <= (pending & ~(reg_we ? reg_wdata[NSRC-1:0] : '0)) | set_mask;
        end
    end

    assign irq_ext   = |pending;
    assign reg_rdata = {14'b0, debounced, 6'b0, pending};
endmodule
