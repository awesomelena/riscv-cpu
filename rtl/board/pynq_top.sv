module pynq_top #(
    parameter int BRINGUP_MODE = 0,
    parameter     DEMO_HEX     = "launcher.hex",
    parameter int PREDICTOR    = 5,
    parameter int BTB_ENTRIES  = 256,
    parameter int CACHE_POLICY = 5,
    parameter int DCACHE_WAYS  = 4,
    parameter bit DCACHE_WB    = 1,
    parameter int PREFETCH     = 2,
    parameter int ICACHE_KB    = 16,
    parameter int DCACHE_KB    = 8,
    parameter int FPU          = 2
) (
    input  logic       clk_125,
    input  logic [3:0] btn,
    input  logic [1:0] sw,
    output logic [3:0] led,
    output logic       uart_txd,
    output logic [2:0] tmds_data_p,
    output logic [2:0] tmds_data_n,
    output logic       tmds_clk_p,
    output logic       tmds_clk_n
);
    logic clk_cpu, clk_pix, clk_5x;
    logic rst_n_cpu, rst_n_pix, locked;

    clk_gen u_clk (
        .clk_125   (clk_125),
        .rst_n_ext (~btn[3]),
        .clk_cpu   (clk_cpu),
        .clk_pix   (clk_pix),
        .clk_5x    (clk_5x),
        .rst_n_cpu (rst_n_cpu),
        .rst_n_pix (rst_n_pix),
        .locked    (locked)
    );

    logic        halted;
    logic [3:0]  led_sw;
    logic        char_we;
    logic [11:0] char_waddr;
    logic [7:0]  char_wdata;
    logic [23:0] fg_rgb, bg_rgb;

    soc_top #(
        .PROGRAM_HEX(DEMO_HEX),
        .DCACHE_WB(DCACHE_WB), .CACHE_POLICY(CACHE_POLICY),
        .DCACHE_SETS(DCACHE_KB * 32 / DCACHE_WAYS), .DCACHE_WAYS(DCACHE_WAYS),
        .PREDICTOR(PREDICTOR), .BTB_ENTRIES(BTB_ENTRIES),
        .PREFETCH(PREFETCH),
        .ICACHE_SETS(ICACHE_KB * 32), .ICACHE_WAYS(1),
        .FPU(FPU)
    ) u_soc (
        .clk    (clk_cpu),
        .rst_n  (rst_n_cpu),
        .irq_ext(1'b0),
        .btn    ({1'b0, btn[2:0]}),
        .sw     (sw),
        .uart_txd(uart_txd),
        .led    (led_sw),
        .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata),
        .fg_rgb(fg_rgb), .bg_rgb(bg_rgb),
        .halted (halted)
    );

    logic [26:0] heartbeat;
    always_ff @(posedge clk_cpu or negedge rst_n_cpu) begin
        if (!rst_n_cpu) heartbeat <= '0;
        else            heartbeat <= heartbeat + 27'd1;
    end
    assign led[0]   = heartbeat[26];
    assign led[1]   = halted;
    assign led[3:2] = led_sw[3:2];

    logic [9:0] ch0, ch1, ch2;

    hdmi_out #(.FONT_MEM("font8x16.mem")) u_hdmi (
        .clk_pix   (clk_pix),
        .rst_n_pix (rst_n_pix),
        .tmds_ch0(ch0), .tmds_ch1(ch1), .tmds_ch2(ch2),
        .de_dbg(), .hsync_dbg(), .vsync_dbg(),
        .test_mode (2'(BRINGUP_MODE)),
        .fg_rgb(fg_rgb), .bg_rgb(bg_rgb),
        .clk_cpu   (clk_cpu),
        .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata)
    );

    hdmi_serializer u_ser (
        .clk_pix (clk_pix),
        .clk_5x  (clk_5x),
        .rst     (~rst_n_pix),
        .ch0(ch0), .ch1(ch1), .ch2(ch2),
        .tmds_data_p(tmds_data_p), .tmds_data_n(tmds_data_n),
        .tmds_clk_p(tmds_clk_p),   .tmds_clk_n(tmds_clk_n)
    );
endmodule
