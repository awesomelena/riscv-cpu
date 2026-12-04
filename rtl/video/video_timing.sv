module video_timing #(
    parameter int H_VIS   = 640,
    parameter int H_FRONT = 16,
    parameter int H_SYNC  = 96,
    parameter int H_BACK  = 48,
    parameter int V_VIS   = 480,
    parameter int V_FRONT = 10,
    parameter int V_SYNC  = 2,
    parameter int V_BACK  = 33
) (
    input  logic       clk,
    input  logic       rst_n,
    output logic [9:0] x,
    output logic [9:0] y,
    output logic       de,
    output logic       hsync,
    output logic       vsync,
    output logic       frame_start
);
    localparam int H_TOTAL = H_VIS + H_FRONT + H_SYNC + H_BACK;
    localparam int V_TOTAL = V_VIS + V_FRONT + V_SYNC + V_BACK;
    localparam int H_SYNC_ON  = H_VIS + H_FRONT;
    localparam int H_SYNC_OFF = H_VIS + H_FRONT + H_SYNC;
    localparam int V_SYNC_ON  = V_VIS + V_FRONT;
    localparam int V_SYNC_OFF = V_VIS + V_FRONT + V_SYNC;

    logic [9:0] hcnt, vcnt;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hcnt <= 10'd0;
            vcnt <= 10'd0;
        end else begin
            if (hcnt == H_TOTAL-1) begin
                hcnt <= 10'd0;
                vcnt <= (vcnt == V_TOTAL-1) ? 10'd0 : vcnt + 10'd1;
            end else begin
                hcnt <= hcnt + 10'd1;
            end
        end
    end

    assign x           = hcnt;
    assign y           = vcnt;
    assign de          = (hcnt < H_VIS) && (vcnt < V_VIS);
    assign hsync       = ~((hcnt >= H_SYNC_ON) && (hcnt < H_SYNC_OFF));
    assign vsync       = ~((vcnt >= V_SYNC_ON) && (vcnt < V_SYNC_OFF));
    assign frame_start = (hcnt == 10'd0) && (vcnt == 10'd0);
endmodule
