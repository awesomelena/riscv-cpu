module clk_gen (
    input  logic clk_125,
    input  logic rst_n_ext,

    output logic clk_cpu,
    output logic clk_pix,
    output logic clk_5x,
    output logic rst_n_cpu,
    output logic rst_n_pix,
    output logic locked
);
    logic clk_125_buf;
    IBUF u_ibuf (.I(clk_125), .O(clk_125_buf));

    logic mmcm_fb, out_cpu, out_pix, out_5x, mmcm_locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD   (8.000),
        .DIVCLK_DIVIDE   (1),
        .CLKFBOUT_MULT_F (8.000),
        .CLKOUT0_DIVIDE_F(10.000),
        .CLKOUT1_DIVIDE  (40),
        .CLKOUT2_DIVIDE  (8)
    ) u_mmcm (
        .CLKIN1(clk_125_buf), .CLKFBIN(mmcm_fb), .CLKFBOUT(mmcm_fb),
        .CLKOUT0(out_cpu), .CLKOUT1(out_pix), .CLKOUT2(out_5x),
        .LOCKED(mmcm_locked),
        .RST(~rst_n_ext), .PWRDWN(1'b0),
        .CLKOUT3(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .CLKOUT0B(), .CLKOUT1B(), .CLKOUT2B(), .CLKOUT3B(),
        .CLKFBOUTB()
    );
    BUFG u_bufg_cpu (.I(out_cpu), .O(clk_cpu));
    BUFG u_bufg_pix (.I(out_pix), .O(clk_pix));
    BUFG u_bufg_5x  (.I(out_5x),  .O(clk_5x));

    assign locked = mmcm_locked;

    logic [1:0] sync_cpu, sync_pix;
    always_ff @(posedge clk_cpu or negedge locked) begin
        if (!locked) sync_cpu <= 2'b00;
        else         sync_cpu <= {sync_cpu[0], 1'b1};
    end
    always_ff @(posedge clk_pix or negedge locked) begin
        if (!locked) sync_pix <= 2'b00;
        else         sync_pix <= {sync_pix[0], 1'b1};
    end
    assign rst_n_cpu = sync_cpu[1];
    assign rst_n_pix = sync_pix[1];
endmodule
