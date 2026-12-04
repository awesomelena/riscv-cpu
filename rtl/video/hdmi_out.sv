module hdmi_out #(
    parameter FONT_MEM = "font8x16.mem"
) (
    input  logic        clk_pix,
    input  logic        rst_n_pix,
    output logic [9:0]  tmds_ch0,
    output logic [9:0]  tmds_ch1,
    output logic [9:0]  tmds_ch2,
    output logic        de_dbg,
    output logic        hsync_dbg,
    output logic        vsync_dbg,
    input  logic [1:0]  test_mode,
    input  logic [23:0] fg_rgb,
    input  logic [23:0] bg_rgb,
    input  logic        clk_cpu,
    input  logic        char_we,
    input  logic [11:0] char_waddr,
    input  logic [7:0]  char_wdata
);
    logic [9:0] x, y;
    logic       de, hsync, vsync;

    video_timing u_vt (
        .clk        (clk_pix),
        .rst_n      (rst_n_pix),
        .x(x), .y(y), .de(de), .hsync(hsync), .vsync(vsync),
        .frame_start()
    );

    logic [11:0] char_addr;
    logic [4:0]  text_row;
    assign text_row  = y[8:4];
    assign char_addr = {text_row, 6'b0} + {2'b0, text_row, 4'b0}
                     + {5'b0, x[9:3]};

    logic [7:0] char_code;
    char_buffer u_cb (
        .clk_cpu (clk_cpu),
        .we      (char_we),
        .waddr   (char_waddr),
        .wdata   (char_wdata),
        .clk_pix (clk_pix),
        .raddr   (char_addr),
        .rdata   (char_code)
    );

    logic [3:0] yrow_d1;
    logic [2:0] xbit_d1, xbit_d2;
    logic       de_d1, de_d2, hs_d1, hs_d2, vs_d1, vs_d2;
    logic [9:0] x_d1, y_d1;
    logic [9:0] x_d2, y_d2;
    always_ff @(posedge clk_pix or negedge rst_n_pix) begin
        if (!rst_n_pix) begin
            yrow_d1 <= '0; xbit_d1 <= '0; xbit_d2 <= '0;
            de_d1 <= 1'b0; de_d2 <= 1'b0;
            hs_d1 <= 1'b1; hs_d2 <= 1'b1;
            vs_d1 <= 1'b1; vs_d2 <= 1'b1;
            x_d1 <= '0; x_d2 <= '0; y_d1 <= '0; y_d2 <= '0;
        end else begin
            yrow_d1 <= y[3:0];
            xbit_d1 <= x[2:0];   xbit_d2 <= xbit_d1;
            de_d1   <= de;       de_d2   <= de_d1;
            hs_d1   <= hsync;    hs_d2   <= hs_d1;
            vs_d1   <= vsync;    vs_d2   <= vs_d1;
            x_d1    <= x;        x_d2    <= x_d1;
            y_d1    <= y;        y_d2    <= y_d1;
        end
    end

    logic [7:0] glyph_bits;
    font_rom #(.FONT_MEM(FONT_MEM)) u_font (
        .clk       (clk_pix),
        .char_code (char_code),
        .row       (yrow_d1),
        .bits      (glyph_bits)
    );

    logic pix_on;
    assign pix_on = glyph_bits[3'd7 - xbit_d2];

    logic [23:0] rgb;
    always_comb begin
        unique case (test_mode)
            2'b01:   rgb = 24'h808080;
            2'b10:   rgb = {x_d2[7:0], y_d2[7:0],
                            {x_d2[9:6], y_d2[9:6]}};
            default: rgb = pix_on ? fg_rgb : bg_rgb;
        endcase
    end

    tmds_encoder u_enc_b (
        .clk(clk_pix), .rst_n(rst_n_pix),
        .din(rgb[7:0]),   .ctrl({vs_d2, hs_d2}),
        .de(de_d2), .dout(tmds_ch0)
    );
    tmds_encoder u_enc_g (
        .clk(clk_pix), .rst_n(rst_n_pix),
        .din(rgb[15:8]),  .ctrl(2'b00), .de(de_d2), .dout(tmds_ch1)
    );
    tmds_encoder u_enc_r (
        .clk(clk_pix), .rst_n(rst_n_pix),
        .din(rgb[23:16]), .ctrl(2'b00), .de(de_d2), .dout(tmds_ch2)
    );

    assign de_dbg    = de_d2;
    assign hsync_dbg = hs_d2;
    assign vsync_dbg = vs_d2;
endmodule
