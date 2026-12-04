module hdmi_serializer (
    input  logic       clk_pix,
    input  logic       clk_5x,
    input  logic       rst,
    input  logic [9:0] ch0,
    input  logic [9:0] ch1,
    input  logic [9:0] ch2,
    output logic [2:0] tmds_data_p,
    output logic [2:0] tmds_data_n,
    output logic       tmds_clk_p,
    output logic       tmds_clk_n
);
    logic [9:0] symbols [4];
    assign symbols[0] = ch0;
    assign symbols[1] = ch1;
    assign symbols[2] = ch2;
    assign symbols[3] = 10'b0000011111;

    logic [3:0] ser_out;

    generate
        for (genvar ch = 0; ch < 4; ch++) begin : g_ser
            logic shift1, shift2;
            OSERDESE2 #(
                .DATA_RATE_OQ  ("DDR"),
                .DATA_RATE_TQ  ("SDR"),
                .DATA_WIDTH    (10),
                .SERDES_MODE   ("MASTER"),
                .TRISTATE_WIDTH(1)
            ) u_master (
                .OQ        (ser_out[ch]),
                .CLK       (clk_5x),
                .CLKDIV    (clk_pix),
                .RST       (rst),
                .OCE       (1'b1),
                .D1(symbols[ch][0]), .D2(symbols[ch][1]),
                .D3(symbols[ch][2]), .D4(symbols[ch][3]),
                .D5(symbols[ch][4]), .D6(symbols[ch][5]),
                .D7(symbols[ch][6]), .D8(symbols[ch][7]),
                .SHIFTIN1  (shift1), .SHIFTIN2(shift2),
                .SHIFTOUT1 (), .SHIFTOUT2(),
                .OFB(), .TQ(), .TBYTEOUT(),
                .TCE(1'b0), .TBYTEIN(1'b0),
                .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0)
            );
            OSERDESE2 #(
                .DATA_RATE_OQ  ("DDR"),
                .DATA_RATE_TQ  ("SDR"),
                .DATA_WIDTH    (10),
                .SERDES_MODE   ("SLAVE"),
                .TRISTATE_WIDTH(1)
            ) u_slave (
                .OQ        (),
                .CLK       (clk_5x),
                .CLKDIV    (clk_pix),
                .RST       (rst),
                .OCE       (1'b1),
                .D1(1'b0), .D2(1'b0),
                .D3(symbols[ch][8]), .D4(symbols[ch][9]),
                .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
                .SHIFTIN1  (1'b0), .SHIFTIN2(1'b0),
                .SHIFTOUT1 (shift1), .SHIFTOUT2(shift2),
                .OFB(), .TQ(), .TBYTEOUT(),
                .TCE(1'b0), .TBYTEIN(1'b0),
                .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0)
            );
        end
    endgenerate

    OBUFDS u_buf0 (.I(ser_out[0]), .O(tmds_data_p[0]), .OB(tmds_data_n[0]));
    OBUFDS u_buf1 (.I(ser_out[1]), .O(tmds_data_p[1]), .OB(tmds_data_n[1]));
    OBUFDS u_buf2 (.I(ser_out[2]), .O(tmds_data_p[2]), .OB(tmds_data_n[2]));
    OBUFDS u_bufc (.I(ser_out[3]), .O(tmds_clk_p),     .OB(tmds_clk_n));
endmodule
