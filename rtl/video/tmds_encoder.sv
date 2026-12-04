module tmds_encoder (
    input  logic       clk,
    input  logic       rst_n,
    input  logic [7:0] din,
    input  logic [1:0] ctrl,
    input  logic       de,
    output logic [9:0] dout
);
    logic [3:0] n1_din;
    always_comb begin
        n1_din = 4'd0;
        for (int i = 0; i < 8; i++) n1_din += {3'b0, din[i]};
    end

    logic use_xnor;
    assign use_xnor = (n1_din > 4'd4) || ((n1_din == 4'd4) && (din[0] == 1'b0));

    logic [8:0] q_m;
    always_comb begin
        q_m[0] = din[0];
        for (int i = 1; i < 8; i++)
            q_m[i] = use_xnor ? ~(q_m[i-1] ^ din[i])
                              :  (q_m[i-1] ^ din[i]);
        q_m[8] = ~use_xnor;
    end

    logic [3:0] n1_qm, n0_qm;
    always_comb begin
        n1_qm = 4'd0;
        for (int i = 0; i < 8; i++) n1_qm += {3'b0, q_m[i]};
        n0_qm = 4'd8 - n1_qm;
    end

    logic signed [5:0] cnt;

    logic [9:0] dout_c;
    logic signed [5:0] cnt_c;
    always_comb begin
        if ((cnt == 0) || (n1_qm == n0_qm)) begin
            dout_c[9]   = ~q_m[8];
            dout_c[8]   =  q_m[8];
            dout_c[7:0] =  q_m[8] ? q_m[7:0] : ~q_m[7:0];
            cnt_c = q_m[8] ? (cnt + {2'b0, n1_qm} - {2'b0, n0_qm})
                           : (cnt + {2'b0, n0_qm} - {2'b0, n1_qm});
        end else if (((cnt > 0) && (n1_qm > n0_qm)) ||
                     ((cnt < 0) && (n0_qm > n1_qm))) begin
            dout_c[9]   = 1'b1;
            dout_c[8]   = q_m[8];
            dout_c[7:0] = ~q_m[7:0];
            cnt_c = cnt + {4'b0, q_m[8], 1'b0}
                        + {2'b0, n0_qm} - {2'b0, n1_qm};
        end else begin
            dout_c[9]   = 1'b0;
            dout_c[8]   = q_m[8];
            dout_c[7:0] = q_m[7:0];
            cnt_c = cnt - {4'b0, ~q_m[8], 1'b0}
                        + {2'b0, n1_qm} - {2'b0, n0_qm};
        end
    end

    logic [9:0] ctrl_sym;
    always_comb begin
        case (ctrl)
            2'b00:   ctrl_sym = 10'b1101010100;
            2'b01:   ctrl_sym = 10'b0010101011;
            2'b10:   ctrl_sym = 10'b0101010100;
            default: ctrl_sym = 10'b1010101011;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dout <= 10'b1101010100;
            cnt  <= '0;
        end else if (de) begin
            dout <= dout_c;
            cnt  <= cnt_c;
        end else begin
            dout <= ctrl_sym;
            cnt  <= '0;
        end
    end

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (rst_n && (cnt > 6'sd16 || cnt < -6'sd16))
            $fatal(1, "tmds: running disparity out of bounds (%0d)", cnt);
    end
`endif
endmodule
