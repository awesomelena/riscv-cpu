module control
  import riscv_pkg::*;
#(
  parameter int FPU = 0
) (
  input  logic [31:0] instr,

  output imm_sel_e    imm_sel,
  output alu_op_e     alu_op,
  output logic        alu_a_pc,
  output logic        alu_b_imm,
  output logic        reg_write,
  output logic        mem_read,
  output logic        mem_write,
  output wb_sel_e     wb_sel,
  output logic        is_branch,
  output logic        is_jal,
  output logic        is_jalr,
  output logic        is_ebreak,
  output logic        is_ecall,
  output logic        illegal,
  output logic        uses_rs1,
  output logic        uses_rs2,
  output logic        is_muldiv,
  output logic        is_csr,
  output logic [1:0]  csr_op,
  output logic        csr_imm,
  output logic        is_mret,
  output logic        is_zb,
  output zb_op_e      zb_op,
  output logic        is_fp,
  output fp_unit_e    fp_unit,
  output logic [3:0]  fp_op,
  output logic        fp_fmt,
  output logic        fp_rm_used,
  output logic        fp_rs1,
  output logic        fp_rs2,
  output logic        fp_rs3,
  output logic        fp_c_rs2,
  output logic        fp_rd
);

  logic [6:0] opcode;
  logic [2:0] funct3;
  logic [6:0] funct7;

  assign opcode = instr[6:0];
  assign funct3 = instr[14:12];
  assign funct7 = instr[31:25];

  logic fp_fmt_ok, fp_rm_ok;
  assign fp_fmt_ok = (instr[26:25] == 2'b00) || ((FPU > 1) && (instr[26:25] == 2'b01));
  assign fp_rm_ok  = (funct3 != 3'b101) && (funct3 != 3'b110);

  alu_op_e arith_op;
  always_comb begin
    case (funct3)
      3'b000:  arith_op = ALU_ADD;
      3'b001:  arith_op = ALU_SLL;
      3'b010:  arith_op = ALU_SLT;
      3'b011:  arith_op = ALU_SLTU;
      3'b100:  arith_op = ALU_XOR;
      3'b101:  if (funct7[5]) arith_op = ALU_SRA;
               else           arith_op = ALU_SRL;
      3'b110:  arith_op = ALU_OR;
      default: arith_op = ALU_AND;
    endcase
  end

  always_comb begin
    imm_sel   = IMM_I;
    alu_op    = ALU_ADD;
    alu_a_pc  = 1'b0;
    alu_b_imm = 1'b0;
    reg_write = 1'b0;
    mem_read  = 1'b0;
    mem_write = 1'b0;
    wb_sel    = WB_ALU;
    is_branch = 1'b0;
    is_jal    = 1'b0;
    is_jalr   = 1'b0;
    is_ebreak = 1'b0;
    is_ecall  = 1'b0;
    illegal   = 1'b0;
    is_muldiv  = 1'b0;
    is_csr    = 1'b0;
    csr_op    = 2'd0;
    csr_imm   = 1'b0;
    is_mret   = 1'b0;
    is_zb     = 1'b0;
    zb_op     = ZB_CLZ;
    is_fp      = 1'b0;
    fp_unit    = FPU_NONE;
    fp_op      = 4'd0;
    fp_fmt     = 1'b0;
    fp_rm_used = 1'b0;
    fp_rs1     = 1'b0;
    fp_rs2     = 1'b0;
    fp_rs3     = 1'b0;
    fp_c_rs2   = 1'b0;
    fp_rd      = 1'b0;

    case (opcode)
      OPC_LUI: begin
        imm_sel   = IMM_U;
        alu_op    = ALU_PASSB;
        alu_b_imm = 1'b1;
        reg_write = 1'b1;
      end

      OPC_AUIPC: begin
        imm_sel   = IMM_U;
        alu_a_pc  = 1'b1;
        alu_b_imm = 1'b1;
        reg_write = 1'b1;
      end

      OPC_JAL: begin
        imm_sel   = IMM_J;
        alu_a_pc  = 1'b1;
        alu_b_imm = 1'b1;
        is_jal    = 1'b1;
        reg_write = 1'b1;
        wb_sel    = WB_PC4;
      end

      OPC_JALR: begin
        imm_sel   = IMM_I;
        alu_b_imm = 1'b1;
        is_jalr   = 1'b1;
        reg_write = 1'b1;
        wb_sel    = WB_PC4;
        if (funct3 != 3'b000) begin
          illegal = 1'b1; is_jalr = 1'b0; reg_write = 1'b0;
        end
      end

      OPC_BRANCH: begin
        imm_sel   = IMM_B;
        alu_a_pc  = 1'b1;
        alu_b_imm = 1'b1;
        is_branch = 1'b1;
        if (funct3 == 3'b010 || funct3 == 3'b011) begin
          illegal = 1'b1; is_branch = 1'b0;
        end
      end

      OPC_LOAD: begin
        imm_sel   = IMM_I;
        alu_b_imm = 1'b1;
        mem_read  = 1'b1;
        reg_write = 1'b1;
        wb_sel    = WB_MEM;
        if (funct3 == 3'b011 || funct3 == 3'b110 || funct3 == 3'b111) begin
          illegal = 1'b1; mem_read = 1'b0; reg_write = 1'b0;
        end
      end

      OPC_STORE: begin
        imm_sel   = IMM_S;
        alu_b_imm = 1'b1;
        mem_write = 1'b1;
        if (funct3 > 3'b010) begin
          illegal = 1'b1; mem_write = 1'b0;
        end
      end

      OPC_OPIMM: begin
        alu_b_imm = 1'b1;
        reg_write = 1'b1;
        alu_op    = arith_op;
        if (funct3 == 3'b001 && funct7 != 7'b0000000) begin
          if      (HAS_ZB && instr[31:20] == 12'h600) begin is_zb = 1'b1; zb_op = ZB_CLZ;  end
          else if (HAS_ZB && instr[31:20] == 12'h601) begin is_zb = 1'b1; zb_op = ZB_CTZ;  end
          else if (HAS_ZB && instr[31:20] == 12'h602) begin is_zb = 1'b1; zb_op = ZB_CPOP; end
          else if (HAS_ZB && instr[31:20] == 12'h604) begin alu_op = ALU_SEXTB; zb_op = ZB_SEXTB; end
          else if (HAS_ZB && instr[31:20] == 12'h605) begin alu_op = ALU_SEXTH; zb_op = ZB_SEXTH; end
          else begin
            illegal = 1'b1; reg_write = 1'b0;
          end
        end
        if (funct3 == 3'b101 && funct7 != 7'b0000000 && funct7 != 7'b0100000) begin
          if      (HAS_ZB && funct7 == 7'b0110000)      begin is_zb = 1'b1; zb_op = ZB_ROR;  end
          else if (HAS_ZB && instr[31:20] == 12'h287) begin is_zb = 1'b1; zb_op = ZB_ORCB; end
          else if (HAS_ZB && instr[31:20] == 12'h698) begin is_zb = 1'b1; zb_op = ZB_REV8; end
          else begin
            illegal = 1'b1; reg_write = 1'b0;
          end
        end
      end

      OPC_OP: begin
        reg_write = 1'b1;
        if (funct7 == 7'b0000001) begin
          is_muldiv = 1'b1;
        end else begin
          if (funct3 == 3'b000 && funct7[5]) alu_op = ALU_SUB;
          else alu_op = arith_op;
        end
        if (!(funct7 == 7'b0000000 || funct7 == 7'b0000001 ||
              (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101)))) begin
          if (HAS_ZB && funct7 == 7'b0010000 && funct3 == 3'b010)      begin alu_op = ALU_SH1ADD; zb_op = ZB_SH1ADD; end
          else if (HAS_ZB && funct7 == 7'b0010000 && funct3 == 3'b100) begin alu_op = ALU_SH2ADD; zb_op = ZB_SH2ADD; end
          else if (HAS_ZB && funct7 == 7'b0010000 && funct3 == 3'b110) begin alu_op = ALU_SH3ADD; zb_op = ZB_SH3ADD; end
          else if (HAS_ZB && funct7 == 7'b0100000 && funct3 == 3'b111) begin is_zb = 1'b1; zb_op = ZB_ANDN; end
          else if (HAS_ZB && funct7 == 7'b0100000 && funct3 == 3'b110) begin is_zb = 1'b1; zb_op = ZB_ORN;  end
          else if (HAS_ZB && funct7 == 7'b0100000 && funct3 == 3'b100) begin is_zb = 1'b1; zb_op = ZB_XNOR; end
          else if (HAS_ZB && funct7 == 7'b0000101 && funct3 == 3'b100) begin is_zb = 1'b1; zb_op = ZB_MIN;  end
          else if (HAS_ZB && funct7 == 7'b0000101 && funct3 == 3'b101) begin is_zb = 1'b1; zb_op = ZB_MINU; end
          else if (HAS_ZB && funct7 == 7'b0000101 && funct3 == 3'b110) begin is_zb = 1'b1; zb_op = ZB_MAX;  end
          else if (HAS_ZB && funct7 == 7'b0000101 && funct3 == 3'b111) begin is_zb = 1'b1; zb_op = ZB_MAXU; end
          else if (HAS_ZB && funct7 == 7'b0110000 && funct3 == 3'b001) begin is_zb = 1'b1; zb_op = ZB_ROL;  end
          else if (HAS_ZB && funct7 == 7'b0110000 && funct3 == 3'b101) begin is_zb = 1'b1; zb_op = ZB_ROR;  end
          else if (HAS_ZB && funct7 == 7'b0000100 && funct3 == 3'b100 && instr[24:20] == 5'd0) begin
            alu_op = ALU_AND; alu_b_imm = 1'b1; imm_sel = IMM_ZH;
          end
          else begin
            illegal = 1'b1; reg_write = 1'b0; is_muldiv = 1'b0;
          end
        end
      end

      OPC_FENCE: begin
        if (funct3 != 3'b000 && funct3 != 3'b001) illegal = 1'b1;
      end

      OPC_SYSTEM: begin
        if (funct3 == 3'b000) begin
          if      (instr == 32'h0000_0073) is_ecall  = 1'b1;
          else if (instr == 32'h0010_0073) is_ebreak = 1'b1;
          else if (instr == 32'h3020_0073) is_mret   = 1'b1;
          else if (instr == 32'h1050_0073) ;
          else    illegal = 1'b1;
        end else if (funct3 == 3'b100) begin
          illegal = 1'b1;
        end else begin
          is_csr    = 1'b1;
          csr_op    = funct3[1:0];
          csr_imm   = funct3[2];
          reg_write = 1'b1;
          wb_sel    = WB_CSR;
        end
      end

      OPC_LOAD_FP, OPC_STORE_FP: begin
        if (FPU > 0 && (funct3 == 3'b010 || (FPU > 1 && funct3 == 3'b011))) begin
          alu_b_imm = 1'b1;
          is_fp     = 1'b1;
          fp_fmt    = funct3[0];
          if (opcode == OPC_LOAD_FP) begin
            imm_sel = IMM_I;  mem_read  = 1'b1;  fp_unit = FPU_LOAD;  fp_rd  = 1'b1;
            wb_sel  = WB_MEM;
          end else begin
            imm_sel = IMM_S;  mem_write = 1'b1;  fp_unit = FPU_STORE; fp_rs2 = 1'b1;
          end
        end else illegal = 1'b1;
      end

      OPC_MADD, OPC_MSUB, OPC_NMSUB, OPC_NMADD: begin
        if (FPU > 0 && fp_fmt_ok && fp_rm_ok) begin
          is_fp      = 1'b1;
          fp_unit    = FPU_FMA;
          fp_fmt     = instr[25];
          fp_rm_used = 1'b1;
          fp_rs1 = 1'b1;  fp_rs2 = 1'b1;  fp_rs3 = 1'b1;  fp_rd = 1'b1;
          case (opcode)
            OPC_MADD:  fp_op = FP_FMA_MADD;
            OPC_MSUB:  fp_op = FP_FMA_MSUB;
            OPC_NMSUB: fp_op = FP_FMA_NMSUB;
            default:   fp_op = FP_FMA_NMADD;
          endcase
        end else illegal = 1'b1;
      end

      OPC_OP_FP: begin
        if (FPU > 0 && fp_fmt_ok) begin
          is_fp  = 1'b1;
          fp_fmt = instr[25];
          case (instr[31:27])
            5'b00000, 5'b00001, 5'b00010: begin
              fp_unit    = FPU_FMA;
              fp_op      = (instr[28:27] == 2'b00) ? FP_FMA_ADD
                         : (instr[28:27] == 2'b01) ? FP_FMA_SUB : FP_FMA_MUL;
              fp_c_rs2   = (instr[28:27] != 2'b10);
              fp_rm_used = 1'b1;
              fp_rs1 = 1'b1;  fp_rs2 = 1'b1;  fp_rd = 1'b1;
              if (!fp_rm_ok) illegal = 1'b1;
            end
            5'b00011: begin
              fp_unit = FPU_DIV;  fp_op = FP_DIV_DIV;  fp_rm_used = 1'b1;
              fp_rs1 = 1'b1;  fp_rs2 = 1'b1;  fp_rd = 1'b1;
              if (!fp_rm_ok) illegal = 1'b1;
            end
            5'b01011: begin
              fp_unit = FPU_DIV;  fp_op = FP_DIV_SQRT;  fp_rm_used = 1'b1;
              fp_rs1 = 1'b1;  fp_rd = 1'b1;
              if (!fp_rm_ok || instr[24:20] != 5'd0) illegal = 1'b1;
            end
            5'b00100: begin
              fp_unit = FPU_MISC;
              fp_op   = (funct3 == 3'b000) ? FP_MISC_SGNJ
                      : (funct3 == 3'b001) ? FP_MISC_SGNJN : FP_MISC_SGNJX;
              fp_rs1 = 1'b1;  fp_rs2 = 1'b1;  fp_rd = 1'b1;
              if (funct3 > 3'b010) illegal = 1'b1;
            end
            5'b00101: begin
              fp_unit = FPU_MISC;
              fp_op   = funct3[0] ? FP_MISC_MAX : FP_MISC_MIN;
              fp_rs1 = 1'b1;  fp_rs2 = 1'b1;  fp_rd = 1'b1;
              if (funct3 > 3'b001) illegal = 1'b1;
            end
            5'b01000: begin
              fp_unit = FPU_MISC;  fp_op = FP_MISC_CVTFF;  fp_rm_used = 1'b1;
              fp_rs1 = 1'b1;  fp_rd = 1'b1;
              if (!(FPU > 1 && ((instr[26:25] == 2'b00 && instr[24:20] == 5'd1) ||
                                (instr[26:25] == 2'b01 && instr[24:20] == 5'd0))) || !fp_rm_ok)
                illegal = 1'b1;
            end
            5'b10100: begin
              fp_unit   = FPU_MISC;
              fp_op     = (funct3 == 3'b000) ? FP_MISC_LE
                        : (funct3 == 3'b001) ? FP_MISC_LT : FP_MISC_EQ;
              fp_rs1 = 1'b1;  fp_rs2 = 1'b1;  reg_write = 1'b1;
              if (funct3 > 3'b010) illegal = 1'b1;
            end
            5'b11100: begin
              fp_unit   = FPU_MISC;
              fp_op     = funct3[0] ? FP_MISC_CLASS : FP_MISC_MVXW;
              fp_rs1 = 1'b1;  reg_write = 1'b1;
              if (funct3 > 3'b001 || instr[24:20] != 5'd0 || (funct3 == 3'b000 && instr[26:25] != 2'b00))
                illegal = 1'b1;
            end
            5'b11000: begin
              fp_unit    = FPU_MISC;
              fp_op      = instr[20] ? FP_MISC_CVTWU : FP_MISC_CVTW;
              fp_rm_used = 1'b1;
              fp_rs1 = 1'b1;  reg_write = 1'b1;
              if (instr[24:21] != 4'd0 || !fp_rm_ok) illegal = 1'b1;
            end
            5'b11010: begin
              fp_unit    = FPU_MISC;
              fp_op      = instr[20] ? FP_MISC_CVTFWU : FP_MISC_CVTFW;
              fp_rm_used = 1'b1;
              fp_rd      = 1'b1;
              if (instr[24:21] != 4'd0 || !fp_rm_ok) illegal = 1'b1;
            end
            5'b11110: begin
              fp_unit = FPU_MISC;  fp_op = FP_MISC_MVWX;  fp_rd = 1'b1;
              if (funct3 != 3'b000 || instr[24:20] != 5'd0 || instr[26:25] != 2'b00) illegal = 1'b1;
            end
            default: illegal = 1'b1;
          endcase
        end else illegal = 1'b1;
      end

      default: illegal = 1'b1;
    endcase

    if (illegal) begin
      is_fp      = 1'b0;
      fp_unit    = FPU_NONE;
      fp_rm_used = 1'b0;
      fp_rs1     = 1'b0;
      fp_rs2     = 1'b0;
      fp_rs3     = 1'b0;
      fp_rd      = 1'b0;
      reg_write  = 1'b0;
      mem_read   = 1'b0;
      mem_write  = 1'b0;
    end
  end

  always_comb begin
    case (opcode)
      OPC_OPIMM, OPC_LOAD, OPC_JALR:           begin uses_rs1 = 1'b1; uses_rs2 = 1'b0; end
      OPC_OP, OPC_BRANCH, OPC_STORE:           begin uses_rs1 = 1'b1; uses_rs2 = 1'b1; end
      OPC_SYSTEM:                              begin uses_rs1 = (funct3 != 3'b000) && !funct3[2];
                                                     uses_rs2 = 1'b0; end
      OPC_LOAD_FP, OPC_STORE_FP:               begin uses_rs1 = (FPU > 0); uses_rs2 = 1'b0; end
      OPC_OP_FP:                               begin uses_rs1 = (FPU > 0) && ((instr[31:27] == 5'b11010) ||
                                                                              (instr[31:27] == 5'b11110));
                                                     uses_rs2 = 1'b0; end
      default:                                 begin uses_rs1 = 1'b0; uses_rs2 = 1'b0; end
    endcase
  end

endmodule
