module csr_unit #(
    parameter int FPU = 0
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [4:0]  fp_flags,
    input  logic        fp_dirty,
    output logic [2:0]  frm_eff,
    output logic        fs_off,

    input  logic        csr_valid,
    input  logic [11:0] csr_addr,
    input  logic [11:0] csr_addr_next,
    input  logic        csr_addr_load,
    input  logic [1:0]  csr_op,
    input  logic        csr_writes,
    input  logic [31:0] csr_wdata,
    output logic [31:0] csr_rdata,
    output logic        csr_illegal,
    output logic        csr_bad,

    input  logic        trap_req,
    input  logic [31:0] trap_pc,
    input  logic [31:0] trap_cause,
    input  logic [31:0] trap_instr,
    input  logic        mret_req,
    output logic [31:0] mtvec_out,
    output logic [31:0] mepc_out,

    input  logic        irq_ext,
    output logic        irq_ready,
    output logic        trap_enabled,

    input  logic        instret_inc,
    input  logic        cycle_inc
);
    localparam logic [11:0] CSR_MISA      = 12'h301;
    localparam logic [11:0] CSR_MSTATUS   = 12'h300;
    localparam logic [11:0] CSR_MSCRATCH  = 12'h340;
    localparam logic [11:0] CSR_MVENDORID = 12'hF11;
    localparam logic [11:0] CSR_MARCHID   = 12'hF12;
    localparam logic [11:0] CSR_MIMPID    = 12'hF13;
    localparam logic [11:0] CSR_MHARTID   = 12'hF14;
    localparam logic [31:0] MISA_VALUE    = 32'h4000_1100 | ((FPU > 0) ? 32'h20 : 32'h0)
                                                          | ((FPU > 1) ? 32'h08 : 32'h0);
    localparam logic [11:0] CSR_FFLAGS    = 12'h001;
    localparam logic [11:0] CSR_FRM       = 12'h002;
    localparam logic [11:0] CSR_FCSR      = 12'h003;
    localparam logic [11:0] CSR_MIE       = 12'h304;
    localparam logic [11:0] CSR_MTVEC     = 12'h305;
    localparam logic [11:0] CSR_MEPC      = 12'h341;
    localparam logic [11:0] CSR_MCAUSE    = 12'h342;
    localparam logic [11:0] CSR_MIP       = 12'h344;
    localparam logic [11:0] CSR_MCYCLE    = 12'hB00;
    localparam logic [11:0] CSR_MINSTRET  = 12'hB02;
    localparam logic [11:0] CSR_MCYCLEH   = 12'hB80;
    localparam logic [11:0] CSR_MINSTRETH = 12'hB82;
    localparam logic [11:0] CSR_MTVAL        = 12'h343;
    localparam logic [11:0] CSR_MSTATUSH     = 12'h310;
    localparam logic [11:0] CSR_MCOUNTINHIBIT = 12'h320;
    localparam logic [11:0] CSR_MCONFIGPTR   = 12'hF15;

    localparam int R_MSTATUS = 0,  R_MIE = 1,      R_MISA = 2,     R_MSCRATCH = 3,
                   R_MTVEC = 4,    R_MEPC = 5,     R_MCAUSE = 6,   R_MIP = 7,
                   R_MCYCLE = 8,   R_MCYCLEH = 9,  R_MINSTRET = 10, R_MINSTRETH = 11,
                   R_MTVAL = 12,   R_FFLAGS = 13,  R_FRM = 14,      R_FCSR = 15,
                   NR = 16;
    localparam logic [NR-1:0] WRITABLE =
        (16'd1 << R_MSTATUS) | (16'd1 << R_MIE) | (16'd1 << R_MSCRATCH) |
        (16'd1 << R_MTVEC) | (16'd1 << R_MEPC) | (16'd1 << R_MCAUSE) |
        (16'd1 << R_MCYCLE) | (16'd1 << R_MCYCLEH) | (16'd1 << R_MINSTRET) |
        (16'd1 << R_MINSTRETH) | (16'd1 << R_MTVAL) |
        (16'd1 << R_FFLAGS) | (16'd1 << R_FRM) | (16'd1 << R_FCSR);

    function logic ro_zero(input logic [11:0] a);
        ro_zero = ((a[11:5] == 7'b1011000) && (a[4:0] >= 5'd3))
               || ((a[11:5] == 7'b1011100) && (a[4:0] >= 5'd3))
               || ((a[11:5] == 7'b0011001) && (a[4:0] >= 5'd3));
    endfunction

    function logic [NR+1:0] csr_decode(input logic [11:0] a);
        logic [NR-1:0] s;
        logic          ok;
        begin
            s  = '0;
            ok = 1'b1;
            case (a)
                CSR_MSTATUS:   s[R_MSTATUS]   = 1'b1;
                CSR_MIE:       s[R_MIE]       = 1'b1;
                CSR_MISA:      s[R_MISA]      = 1'b1;
                CSR_MSCRATCH:  s[R_MSCRATCH]  = 1'b1;
                CSR_MVENDORID, CSR_MARCHID, CSR_MIMPID, CSR_MHARTID: ;
                CSR_MTVEC:     s[R_MTVEC]     = 1'b1;
                CSR_MEPC:      s[R_MEPC]      = 1'b1;
                CSR_MCAUSE:    s[R_MCAUSE]    = 1'b1;
                CSR_MIP:       s[R_MIP]       = 1'b1;
                CSR_MCYCLE:    s[R_MCYCLE]    = 1'b1;
                CSR_MCYCLEH:   s[R_MCYCLEH]   = 1'b1;
                CSR_MINSTRET:  s[R_MINSTRET]  = 1'b1;
                CSR_MINSTRETH: s[R_MINSTRETH] = 1'b1;
                CSR_MTVAL:     s[R_MTVAL]     = 1'b1;
                CSR_MSTATUSH, CSR_MCOUNTINHIBIT, CSR_MCONFIGPTR: ;
                CSR_FFLAGS:    if (FPU > 0) s[R_FFLAGS] = 1'b1; else ok = 1'b0;
                CSR_FRM:       if (FPU > 0) s[R_FRM]    = 1'b1; else ok = 1'b0;
                CSR_FCSR:      if (FPU > 0) s[R_FCSR]   = 1'b1; else ok = 1'b0;
                default:       ok = ro_zero(a);
            endcase
            csr_decode = {(a == CSR_MIP) || (a[11:10] == 2'b11), ok, s};
        end
    endfunction

    function logic [11:0] r_addr(input int k);
        case (k)
            R_MSTATUS:   r_addr = CSR_MSTATUS;
            R_MIE:       r_addr = CSR_MIE;
            R_MISA:      r_addr = CSR_MISA;
            R_MSCRATCH:  r_addr = CSR_MSCRATCH;
            R_MTVEC:     r_addr = CSR_MTVEC;
            R_MEPC:      r_addr = CSR_MEPC;
            R_MCAUSE:    r_addr = CSR_MCAUSE;
            R_MIP:       r_addr = CSR_MIP;
            R_MCYCLE:    r_addr = CSR_MCYCLE;
            R_MCYCLEH:   r_addr = CSR_MCYCLEH;
            R_MINSTRET:  r_addr = CSR_MINSTRET;
            R_MINSTRETH: r_addr = CSR_MINSTRETH;
            R_FFLAGS:    r_addr = CSR_FFLAGS;
            R_FRM:       r_addr = CSR_FRM;
            R_FCSR:      r_addr = CSR_FCSR;
            default:     r_addr = CSR_MTVAL;
        endcase
    endfunction

    logic [NR-1:0] rsel_q;
    logic          addr_ok_q;
    logic          ro_q;
    logic [NR+1:0] dec_next;
    assign dec_next = csr_decode(csr_addr_next);
    always_ff @(posedge clk) begin
        if (csr_addr_load) {ro_q, addr_ok_q, rsel_q} <= dec_next;
    end

    logic        mstatus_mie, mstatus_mpie;
    logic        mie_meie;
    logic [31:0] mtvec, mepc, mcause, mscratch, mtval;
    logic [63:0] mcycle, minstret;
    logic [63:0] mcycle_p1, minstret_p1;
    logic [4:0]  fflags;
    logic [2:0]  frm;
    logic [1:0]  mstatus_fs;

    logic        we_q;
    logic [11:0] waddr_q;
    logic [31:0] wval_q;
    logic        trap_q, mret_q;
    logic        is_mtvec_q;
    logic [NR-1:0] wr_q;
    logic        mtvec_nz;
    logic [31:0] trap_pc_q, trap_cause_q, trap_instr_q;
    logic [31:0] trap_tval_q;
    assign trap_tval_q = (trap_cause_q == 32'd2) ? trap_instr_q : 32'h0;
    logic        inc_cyc_q, inc_ir_q;
    logic [4:0]  fpfl_q;
    logic        fpdirty_q;

    logic        eff_mie, eff_mpie, eff_meie;
    logic [31:0] eff_mtvec, eff_mepc, eff_mcause, eff_mscratch, eff_mtval;
    logic [63:0] eff_mcycle, eff_minstret;
    logic [4:0]  eff_fflags;
    logic [2:0]  eff_frm;
    logic [1:0]  eff_fs;
    always_comb begin
        eff_mie      = mstatus_mie;
        eff_mpie     = mstatus_mpie;
        eff_meie     = mie_meie;
        eff_mtvec    = mtvec;
        eff_mepc     = mepc;
        eff_mcause   = mcause;
        eff_mscratch = mscratch;
        eff_mtval    = mtval;
        eff_mcycle   = inc_cyc_q ? mcycle_p1   : mcycle;
        eff_minstret = inc_ir_q  ? minstret_p1 : minstret;
        if (trap_q) begin
            eff_mepc   = trap_pc_q;
            eff_mcause = trap_cause_q;
            eff_mtval  = trap_tval_q;
            eff_mpie   = mstatus_mie;
            eff_mie    = 1'b0;
        end else if (mret_q) begin
            eff_mie  = mstatus_mpie;
            eff_mpie = 1'b1;
        end else begin
            if (wr_q[R_MSTATUS]) begin
                eff_mie  = wval_q[3];
                eff_mpie = wval_q[7];
            end
            if (wr_q[R_MIE])       eff_meie     = wval_q[11];
            if (wr_q[R_MTVEC])     eff_mtvec    = wval_q;
            if (wr_q[R_MEPC])      eff_mepc     = wval_q;
            if (wr_q[R_MCAUSE])    eff_mcause   = wval_q;
            if (wr_q[R_MSCRATCH])  eff_mscratch = wval_q;
            if (wr_q[R_MTVAL])     eff_mtval    = wval_q;
            if (wr_q[R_MCYCLE])    eff_mcycle[31:0]    = wval_q;
            if (wr_q[R_MCYCLEH])   eff_mcycle[63:32]   = wval_q;
            if (wr_q[R_MINSTRET])  eff_minstret[31:0]  = wval_q;
            if (wr_q[R_MINSTRETH]) eff_minstret[63:32] = wval_q;
        end
    end

    always_comb begin
        eff_fflags = fflags;
        eff_frm    = frm;
        eff_fs     = mstatus_fs;
        if (!trap_q && !mret_q) begin
            if (wr_q[R_MSTATUS]) eff_fs     = wval_q[14:13];
            if (wr_q[R_FFLAGS])  eff_fflags = wval_q[4:0];
            if (wr_q[R_FRM])     eff_frm    = wval_q[2:0];
            if (wr_q[R_FCSR])  begin eff_fflags = wval_q[4:0]; eff_frm = wval_q[7:5]; end
            if (wr_q[R_FFLAGS] || wr_q[R_FRM] || wr_q[R_FCSR]) eff_fs = 2'b11;
        end
        eff_fflags = eff_fflags | fpfl_q;
        if (fpdirty_q || (fpfl_q != 5'd0)) eff_fs = 2'b11;
        if (FPU == 0) begin
            eff_fflags = 5'd0;
            eff_frm    = 3'd0;
            eff_fs     = 2'b00;
        end
    end
    assign frm_eff = eff_frm;
    assign fs_off  = (eff_fs == 2'b00);

    assign mtvec_out = {eff_mtvec[31:2], 2'b00};
    assign mepc_out  = {eff_mepc[31:1], 1'b0};

    logic [31:0] mip;
    always_comb begin
        mip = 32'h0;
        mip[11] = irq_ext;
    end

    assign irq_ready = eff_mie && eff_meie && irq_ext;

    assign trap_enabled = (!trap_q && !mret_q && is_mtvec_q) ? (wval_q != 32'h0) : mtvec_nz;
`ifndef SYNTHESIS
    always_ff @(posedge clk) if (rst_n) begin
        if (trap_enabled !== (eff_mtvec != 32'h0))
            $fatal(1, "SHADOW: trap_enabled (lever 12) diverged from eff_mtvec != 0");
        if (mtvec_nz !== (mtvec != 32'h0))
            $fatal(1, "SHADOW: mtvec_nz (lever 12) diverged from mtvec != 0");
    end
`endif

    logic addr_ok;
    assign addr_ok = addr_ok_q;
    always_comb begin
        csr_rdata = 32'h0;
        if (rsel_q[R_MSTATUS])   csr_rdata = csr_rdata | {(eff_fs == 2'b11), 16'b0, eff_fs, 2'b11, 3'b0,
                                                         eff_mpie, 3'b0, eff_mie, 3'b0};
        if (rsel_q[R_FFLAGS])    csr_rdata = csr_rdata | {27'b0, eff_fflags};
        if (rsel_q[R_FRM])       csr_rdata = csr_rdata | {29'b0, eff_frm};
        if (rsel_q[R_FCSR])      csr_rdata = csr_rdata | {24'b0, eff_frm, eff_fflags};
        if (rsel_q[R_MIE])       csr_rdata = csr_rdata | {20'b0, eff_meie, 11'b0};
        if (rsel_q[R_MISA])      csr_rdata = csr_rdata | MISA_VALUE;
        if (rsel_q[R_MSCRATCH])  csr_rdata = csr_rdata | eff_mscratch;
        if (rsel_q[R_MTVEC])     csr_rdata = csr_rdata | {eff_mtvec[31:2], 2'b00};
        if (rsel_q[R_MEPC])      csr_rdata = csr_rdata | {eff_mepc[31:1], 1'b0};
        if (rsel_q[R_MCAUSE])    csr_rdata = csr_rdata | eff_mcause;
        if (rsel_q[R_MIP])       csr_rdata = csr_rdata | mip;
        if (rsel_q[R_MCYCLE])    csr_rdata = csr_rdata | eff_mcycle[31:0];
        if (rsel_q[R_MCYCLEH])   csr_rdata = csr_rdata | eff_mcycle[63:32];
        if (rsel_q[R_MINSTRET])  csr_rdata = csr_rdata | eff_minstret[31:0];
        if (rsel_q[R_MINSTRETH]) csr_rdata = csr_rdata | eff_minstret[63:32];
        if (rsel_q[R_MTVAL])     csr_rdata = csr_rdata | eff_mtval;
    end

`ifndef SYNTHESIS
    logic [31:0] o_rdata;
    logic        o_ok;
    logic [63:0] o_mcycle, o_minstret;
    logic        o_ro_zero_bank;
    assign o_ro_zero_bank =
          ((csr_addr[11:5] == 7'b1011000) && (csr_addr[4:0] >= 5'd3))
       || ((csr_addr[11:5] == 7'b1011100) && (csr_addr[4:0] >= 5'd3))
       || ((csr_addr[11:5] == 7'b0011001) && (csr_addr[4:0] >= 5'd3));
    always_comb begin
        o_mcycle   = mcycle   + {63'b0, inc_cyc_q};
        o_minstret = minstret + {63'b0, inc_ir_q};
        if (!trap_q && !mret_q && we_q) begin
            case (waddr_q)
                CSR_MCYCLE:    o_mcycle[31:0]    = wval_q;
                CSR_MCYCLEH:   o_mcycle[63:32]   = wval_q;
                CSR_MINSTRET:  o_minstret[31:0]  = wval_q;
                CSR_MINSTRETH: o_minstret[63:32] = wval_q;
                default: ;
            endcase
        end
    end
    always_comb begin
        o_ok    = 1'b1;
        o_rdata = 32'h0;
        case (csr_addr)
            CSR_MSTATUS:   o_rdata = {(eff_fs == 2'b11), 16'b0, eff_fs, 2'b11, 3'b0,
                                        eff_mpie, 3'b0,
                                        eff_mie, 3'b0};
            CSR_FFLAGS:    if (FPU > 0) o_rdata = {27'b0, eff_fflags};        else o_ok = 1'b0;
            CSR_FRM:       if (FPU > 0) o_rdata = {29'b0, eff_frm};           else o_ok = 1'b0;
            CSR_FCSR:      if (FPU > 0) o_rdata = {24'b0, eff_frm, eff_fflags}; else o_ok = 1'b0;
            CSR_MIE:       o_rdata = {20'b0, eff_meie, 11'b0};
            CSR_MISA:      o_rdata = MISA_VALUE;
            CSR_MSCRATCH:  o_rdata = eff_mscratch;
            CSR_MVENDORID: o_rdata = 32'h0;
            CSR_MARCHID:   o_rdata = 32'h0;
            CSR_MIMPID:    o_rdata = 32'h0;
            CSR_MHARTID:   o_rdata = 32'h0;
            CSR_MTVEC:     o_rdata = {eff_mtvec[31:2], 2'b00};
            CSR_MEPC:      o_rdata = {eff_mepc[31:1], 1'b0};
            CSR_MCAUSE:    o_rdata = eff_mcause;
            CSR_MIP:       o_rdata = mip;
            CSR_MCYCLE:    o_rdata = eff_mcycle[31:0];
            CSR_MCYCLEH:   o_rdata = eff_mcycle[63:32];
            CSR_MINSTRET:  o_rdata = eff_minstret[31:0];
            CSR_MINSTRETH: o_rdata = eff_minstret[63:32];
            CSR_MTVAL:         o_rdata = eff_mtval;
            CSR_MSTATUSH:      o_rdata = 32'h0;
            CSR_MCOUNTINHIBIT: o_rdata = 32'h0;
            CSR_MCONFIGPTR:    o_rdata = 32'h0;
            default: begin
                if (o_ro_zero_bank) o_rdata = 32'h0;
                else                o_ok    = 1'b0;
            end
        endcase
    end
    logic seen_load;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)             seen_load <= 1'b0;
        else if (csr_addr_load) seen_load <= 1'b1;
    end
    always_ff @(posedge clk) if (rst_n && seen_load) begin
        if ({ro_q, addr_ok_q, rsel_q} !== csr_decode(csr_addr))
            $fatal(1, "SHADOW: CSR decode (lever 14) does not describe csr_addr %h", csr_addr);
        if ((csr_rdata !== o_rdata) || (addr_ok !== o_ok))
            $fatal(1, "SHADOW: CSR read (lever 13) %h vs %h for csr_addr %h", csr_rdata, o_rdata, csr_addr);
        if ((eff_mcycle !== o_mcycle) || (eff_minstret !== o_minstret))
            $fatal(1, "SHADOW: effective counters (lever 13) diverged");
    end
    always_ff @(posedge clk) if (rst_n) begin
        for (int k = 0; k < NR; k++)
            if (wr_q[k] !== (we_q && WRITABLE[k] && (waddr_q == r_addr(k))))
                $fatal(1, "SHADOW: pending-write flag %0d (lever 13) diverged", k);
        if ((mcycle_p1 !== mcycle + 64'd1) || (minstret_p1 !== minstret + 64'd1))
            $fatal(1, "SHADOW: +1 twin counters (lever 13) diverged");
    end
`endif

    assign csr_bad     = !addr_ok || (csr_writes && ro_q)
                      || ((rsel_q[R_FFLAGS] || rsel_q[R_FRM] || rsel_q[R_FCSR]) && fs_off);
    assign csr_illegal = csr_valid && csr_bad;

    logic [31:0] wval;
    always_comb begin
        case (csr_op)
            2'd1:    wval = csr_wdata;
            2'd2:    wval = csr_rdata |  csr_wdata;
            2'd3:    wval = csr_rdata & ~csr_wdata;
            default: wval = csr_rdata;
        endcase
    end
    logic csr_we;
    assign csr_we = csr_valid && addr_ok && csr_writes && !csr_illegal;

    logic sup_cyc, sup_ir;
    assign sup_cyc = csr_we && (rsel_q[R_MCYCLE]   || rsel_q[R_MCYCLEH]);
    assign sup_ir  = csr_we && (rsel_q[R_MINSTRET] || rsel_q[R_MINSTRETH]);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            we_q         <= 1'b0;
            waddr_q      <= 12'h0;
            wval_q       <= 32'h0;
            trap_q       <= 1'b0;
            mret_q       <= 1'b0;
            is_mtvec_q   <= 1'b0;
            wr_q         <= '0;
            trap_pc_q    <= 32'h0;
            trap_cause_q <= 32'h0;
            trap_instr_q <= 32'h0;
            inc_cyc_q    <= 1'b0;
            inc_ir_q     <= 1'b0;
            fpfl_q       <= 5'd0;
            fpdirty_q    <= 1'b0;
        end else begin
            fpfl_q       <= (FPU > 0) ? fp_flags : 5'd0;
            fpdirty_q    <= (FPU > 0) && fp_dirty;
            we_q         <= csr_we;
            waddr_q      <= csr_addr;
            wval_q       <= wval;
            trap_q       <= trap_req;
            mret_q       <= mret_req;
            is_mtvec_q   <= csr_we && rsel_q[R_MTVEC];
            wr_q         <= {NR{csr_we}} & rsel_q & WRITABLE;
            trap_pc_q    <= trap_pc;
            trap_cause_q <= trap_cause;
            trap_instr_q <= trap_instr;
            inc_cyc_q    <= cycle_inc   && !sup_cyc;
            inc_ir_q     <= instret_inc && !sup_ir;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mstatus_mie  <= 1'b0;
            mstatus_mpie <= 1'b0;
            mie_meie     <= 1'b0;
            mtvec        <= 32'h0;
            mtvec_nz     <= 1'b0;
            mepc         <= 32'h0;
            mcause       <= 32'h0;
            mscratch     <= 32'h0;
            mtval        <= 32'h0;
            mcycle       <= 64'h0;
            minstret     <= 64'h0;
            mcycle_p1    <= 64'h1;
            minstret_p1  <= 64'h1;
            fflags       <= 5'd0;
            frm          <= 3'd0;
            mstatus_fs   <= 2'b00;
        end else begin
            fflags      <= eff_fflags;
            frm         <= eff_frm;
            mstatus_fs  <= eff_fs;
            mcycle      <= eff_mcycle;
            minstret    <= eff_minstret;
            mcycle_p1   <= eff_mcycle   + 64'd1;
            minstret_p1 <= eff_minstret + 64'd1;

            if (trap_q) begin
                mepc         <= trap_pc_q;
                mcause       <= trap_cause_q;
                mtval        <= trap_tval_q;
                mstatus_mpie <= mstatus_mie;
                mstatus_mie  <= 1'b0;
            end else if (mret_q) begin
                mstatus_mie  <= mstatus_mpie;
                mstatus_mpie <= 1'b1;
            end else if (we_q) begin
                case (waddr_q)
                    CSR_MSTATUS: begin
                        mstatus_mie  <= wval_q[3];
                        mstatus_mpie <= wval_q[7];
                    end
                    CSR_MIE:      mie_meie <= wval_q[11];
                    CSR_MTVEC: begin
                        mtvec    <= wval_q;
                        mtvec_nz <= (wval_q != 32'h0);
                    end
                    CSR_MEPC:     mepc     <= wval_q;
                    CSR_MCAUSE:   mcause   <= wval_q;
                    CSR_MSCRATCH: mscratch <= wval_q;
                    CSR_MTVAL:    mtval    <= wval_q;
                    default: ;
                endcase
            end
        end
    end

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (rst_n && trap_req && mret_req)
            $fatal(1, "csr_unit: trap and mret in the same cycle");
        if (rst_n && trap_req && csr_we)
            $fatal(1, "csr_unit: a trapping instruction wrote a CSR");
    end
`endif
endmodule
