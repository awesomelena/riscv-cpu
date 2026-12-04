module uart_tx #(
    parameter int CLK_HZ = 100_000_000,
    parameter int BAUD   = 115_200
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic [7:0] data,
    input  logic       valid,
    output logic       ready,
    output logic       tx
);
    localparam int DIVISOR = CLK_HZ / BAUD;
    localparam int DW      = $clog2(DIVISOR);

    typedef enum logic [1:0] { IDLE, START, DATA, STOP } state_e;
    state_e state;

    logic [DW-1:0] tick;
    logic [2:0]    bit_idx;
    logic [7:0]    shreg;

    assign ready = (state == IDLE);

    logic tick_done;
    assign tick_done = (tick == DIVISOR-1);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= IDLE;
            tick    <= '0;
            bit_idx <= 3'd0;
            shreg   <= 8'h00;
            tx      <= 1'b1;
        end else begin
            if (state != IDLE)
                tick <= tick_done ? '0 : tick + 1'b1;

            case (state)
                IDLE: begin
                    tx <= 1'b1;
                    if (valid) begin
                        shreg   <= data;
                        state   <= START;
                        tick    <= '0;
                        bit_idx <= 3'd0;
                    end
                end
                START: begin
                    tx <= 1'b0;
                    if (tick_done) state <= DATA;
                end
                DATA: begin
                    tx <= shreg[bit_idx];
                    if (tick_done) begin
                        if (bit_idx == 3'd7) state <= STOP;
                        else                 bit_idx <= bit_idx + 3'd1;
                    end
                end
                STOP: begin
                    tx <= 1'b1;
                    if (tick_done) state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
