package fpu_pkg;

    localparam logic [2:0] FMA_ADD   = 3'd0;
    localparam logic [2:0] FMA_SUB   = 3'd1;
    localparam logic [2:0] FMA_MUL   = 3'd2;
    localparam logic [2:0] FMA_MADD  = 3'd3;
    localparam logic [2:0] FMA_MSUB  = 3'd4;
    localparam logic [2:0] FMA_NMSUB = 3'd5;
    localparam logic [2:0] FMA_NMADD = 3'd6;

    localparam logic [3:0] MISC_SGNJ   = 4'd0;
    localparam logic [3:0] MISC_SGNJN  = 4'd1;
    localparam logic [3:0] MISC_SGNJX  = 4'd2;
    localparam logic [3:0] MISC_MIN    = 4'd3;
    localparam logic [3:0] MISC_MAX    = 4'd4;
    localparam logic [3:0] MISC_EQ     = 4'd5;
    localparam logic [3:0] MISC_LT     = 4'd6;
    localparam logic [3:0] MISC_LE     = 4'd7;
    localparam logic [3:0] MISC_CLASS  = 4'd8;
    localparam logic [3:0] MISC_MVXW   = 4'd9;
    localparam logic [3:0] MISC_MVWX   = 4'd10;
    localparam logic [3:0] MISC_CVTW   = 4'd11;
    localparam logic [3:0] MISC_CVTWU  = 4'd12;
    localparam logic [3:0] MISC_CVTFW  = 4'd13;
    localparam logic [3:0] MISC_CVTFWU = 4'd14;
    localparam logic [3:0] MISC_CVTFF  = 4'd15;

    function automatic logic misc_int_result(input logic [3:0] op);
        return (op >= MISC_EQ && op <= MISC_MVXW) || op == MISC_CVTW || op == MISC_CVTWU;
    endfunction

    localparam logic [2:0] RM_RNE = 3'd0;
    localparam logic [2:0] RM_RTZ = 3'd1;
    localparam logic [2:0] RM_RDN = 3'd2;
    localparam logic [2:0] RM_RUP = 3'd3;
    localparam logic [2:0] RM_RMM = 3'd4;

    localparam int FF_NX = 0;
    localparam int FF_UF = 1;
    localparam int FF_OF = 2;
    localparam int FF_DZ = 3;
    localparam int FF_NV = 4;

    function automatic logic round_up(input logic [2:0] rm, input logic sign,
                                      input logic lsb, input logic g, input logic rest);
        case (rm)
            RM_RNE:  round_up = g & (rest | lsb);
            RM_RTZ:  round_up = 1'b0;
            RM_RDN:  round_up = sign & (g | rest);
            RM_RUP:  round_up = !sign & (g | rest);
            RM_RMM:  round_up = g;
            default: round_up = 1'b0;
        endcase
    endfunction

endpackage
