package riscv_pkg;

  localparam logic [6:0] OPC_LUI    = 7'b0110111;
  localparam logic [6:0] OPC_AUIPC  = 7'b0010111;
  localparam logic [6:0] OPC_JAL    = 7'b1101111;
  localparam logic [6:0] OPC_JALR   = 7'b1100111;
  localparam logic [6:0] OPC_BRANCH = 7'b1100011;
  localparam logic [6:0] OPC_LOAD   = 7'b0000011;
  localparam logic [6:0] OPC_STORE  = 7'b0100011;
  localparam logic [6:0] OPC_OPIMM  = 7'b0010011;
  localparam logic [6:0] OPC_OP     = 7'b0110011;
  localparam logic [6:0] OPC_FENCE  = 7'b0001111;
  localparam logic [6:0] OPC_SYSTEM = 7'b1110011;

  localparam logic [6:0] OPC_LOAD_FP  = 7'b0000111;
  localparam logic [6:0] OPC_STORE_FP = 7'b0100111;
  localparam logic [6:0] OPC_MADD     = 7'b1000011;
  localparam logic [6:0] OPC_MSUB     = 7'b1000111;
  localparam logic [6:0] OPC_NMSUB    = 7'b1001011;
  localparam logic [6:0] OPC_NMADD    = 7'b1001111;
  localparam logic [6:0] OPC_OP_FP    = 7'b1010011;
  typedef enum logic [2:0] {
    FPU_NONE, FPU_FMA, FPU_DIV, FPU_MISC, FPU_LOAD, FPU_STORE
  } fp_unit_e;
  localparam logic [3:0] FP_FMA_ADD   = 4'd0,  FP_FMA_SUB    = 4'd1,  FP_FMA_MUL   = 4'd2,
                         FP_FMA_MADD  = 4'd3,  FP_FMA_MSUB   = 4'd4,  FP_FMA_NMSUB = 4'd5,
                         FP_FMA_NMADD = 4'd6;
  localparam logic [3:0] FP_MISC_SGNJ = 4'd0,  FP_MISC_SGNJN = 4'd1,  FP_MISC_SGNJX = 4'd2,
                         FP_MISC_MIN  = 4'd3,  FP_MISC_MAX   = 4'd4,  FP_MISC_EQ    = 4'd5,
                         FP_MISC_LT   = 4'd6,  FP_MISC_LE    = 4'd7,  FP_MISC_CLASS = 4'd8,
                         FP_MISC_MVXW = 4'd9,  FP_MISC_MVWX  = 4'd10, FP_MISC_CVTW  = 4'd11,
                         FP_MISC_CVTWU = 4'd12, FP_MISC_CVTFW = 4'd13, FP_MISC_CVTFWU = 4'd14,
                         FP_MISC_CVTFF = 4'd15;
  localparam logic [3:0] FP_DIV_DIV   = 4'd0,  FP_DIV_SQRT   = 4'd1;

  localparam bit HAS_ZB = 1'b1;

  typedef enum logic [3:0] {
    ALU_ADD,
    ALU_SUB,
    ALU_AND,
    ALU_OR,
    ALU_XOR,
    ALU_SLL,
    ALU_SRL,
    ALU_SRA,
    ALU_SLT,
    ALU_SLTU,
    ALU_PASSB,
    ALU_SEXTB,
    ALU_SEXTH,
    ALU_SH1ADD,
    ALU_SH2ADD,
    ALU_SH3ADD
  } alu_op_e;

  typedef enum logic [4:0] {
    ZB_CLZ, ZB_CTZ, ZB_CPOP,
    ZB_MIN, ZB_MINU, ZB_MAX, ZB_MAXU,
    ZB_ROL, ZB_ROR,
    ZB_ORCB, ZB_REV8,
    ZB_ANDN, ZB_ORN, ZB_XNOR,
    ZB_SH1ADD, ZB_SH2ADD, ZB_SH3ADD, ZB_SEXTB, ZB_SEXTH
  } zb_op_e;

  typedef enum logic [2:0] {
    IMM_I,
    IMM_S,
    IMM_B,
    IMM_U,
    IMM_J,
    IMM_ZH
  } imm_sel_e;

  typedef enum logic [1:0] {
    WB_ALU,
    WB_MEM,
    WB_PC4,
    WB_CSR
  } wb_sel_e;

  localparam logic [31:0] CAUSE_ILLEGAL   = 32'd2;
  localparam logic [31:0] CAUSE_BREAK     = 32'd3;
  localparam logic [31:0] CAUSE_ECALL_M   = 32'd11;
  localparam logic [31:0] CAUSE_IRQ_EXT_M = 32'h8000_000B;

endpackage
