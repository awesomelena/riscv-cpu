module mmio_block #(
    parameter int IRQ_DEBOUNCE = 100_000
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        req_valid,
    output logic        req_ready,
    input  logic        req_we,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [3:0]  req_wstrb,
    output logic        resp_valid,
    output logic [31:0] resp_rdata,

    input  logic [3:0]  btn,
    input  logic [1:0]  sw,
    output logic        uart_txd,
    output logic [3:0]  led,

    output logic        char_we,
    output logic [11:0] char_waddr,
    output logic [7:0]  char_wdata,
    output logic [23:0] fg_rgb,
    output logic [23:0] bg_rgb,

    output logic        irq_ext
);
    logic is_uart, is_irq, is_led, is_fg, is_bg, is_char;
    assign is_char = req_addr[12];
    assign is_uart = !req_addr[12] && (req_addr[4:2] == 3'd0);
    assign is_irq  = !req_addr[12] && (req_addr[4:2] == 3'd1);
    assign is_led  = !req_addr[12] && (req_addr[4:2] == 3'd2);
    assign is_fg   = !req_addr[12] && (req_addr[4:2] == 3'd3);
    assign is_bg   = !req_addr[12] && (req_addr[4:2] == 3'd4);

    logic accept;
    assign accept = req_valid && req_ready;

    logic uart_ready;
    assign req_ready = !(req_we && is_uart && !uart_ready);

    uart_tx u_uart (
        .clk   (clk),
        .rst_n (rst_n),
        .data  (req_wdata[7:0]),
        .valid (accept && req_we && is_uart),
        .ready (uart_ready),
        .tx    (uart_txd)
    );

    logic [31:0] irq_rdata;
    irq_ctrl #(.DEBOUNCE_CYCLES(IRQ_DEBOUNCE)) u_irq (
        .clk      (clk),
        .rst_n    (rst_n),
        .btn      (btn),
        .sw       (sw),
        .reg_we   (accept && req_we && is_irq),
        .reg_wdata(req_wdata),
        .reg_rdata(irq_rdata),
        .irq_ext  (irq_ext)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            led    <= 4'h0;
            fg_rgb <= 24'hFFFFFF;
            bg_rgb <= 24'h000040;
        end else if (accept && req_we) begin
            if (is_led) led    <= req_wdata[3:0];
            if (is_fg)  fg_rgb <= req_wdata[23:0];
            if (is_bg)  bg_rgb <= req_wdata[23:0];
        end
    end

    logic [1:0] lane;
    always_comb begin
        lane = 2'd0;
        if      (req_wstrb[0]) lane = 2'd0;
        else if (req_wstrb[1]) lane = 2'd1;
        else if (req_wstrb[2]) lane = 2'd2;
        else if (req_wstrb[3]) lane = 2'd3;
    end
    assign char_we    = accept && req_we && is_char;
    assign char_waddr = {req_addr[11:2], lane};
    assign char_wdata = req_wdata[8*lane +: 8];

    logic [31:0] rdata_c;
    always_comb begin
        rdata_c = 32'h0;
        if (is_uart) rdata_c = {31'b0, uart_ready};
        if (is_irq)  rdata_c = irq_rdata;
        if (is_led)  rdata_c = {28'b0, led};
        if (is_fg)   rdata_c = {8'b0, fg_rgb};
        if (is_bg)   rdata_c = {8'b0, bg_rgb};
        if (is_char) rdata_c = 32'h0;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            resp_valid <= 1'b0;
            resp_rdata <= 32'h0;
        end else begin
            resp_valid <= accept;
            resp_rdata <= rdata_c;
        end
    end
endmodule
