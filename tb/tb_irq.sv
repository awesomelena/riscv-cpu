`timescale 1ns/1ps

module tb_irq;

  localparam logic [31:0] TOHOST_ADDR = 32'h8000_8000;
  localparam logic [31:0] ACK_ADDR    = 32'h4000_8010;
  localparam int          TIMEOUT_CYCLES = 2_000_000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic halted;
  logic irq_ext = 1'b0;

  soc_top #(.PROGRAM_HEX("")) u_soc (
    .clk    (clk),
    .rst_n  (rst_n),
    .irq_ext(irq_ext),
    .btn(4'b0), .sw(2'b0),   // this bench drives irq_ext directly
    .halted (halted)
  );

  always #5 clk = ~clk;

  initial begin
    #1;
    $readmemh("../sw/irq_test.hex", u_soc.u_mem.mem);
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
  end

  // the tb-side "interrupt controller"
  always @(posedge clk) begin
    if (rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready
              && u_soc.mem_req_we && (u_soc.mem_req_addr == ACK_ADDR)) begin
      irq_ext <= (u_soc.mem_req_wdata != 32'h0);
    end
  end

  // result watching (tohost convention) + the books
  always @(posedge clk) begin
    if (rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready
              && u_soc.mem_req_we && (u_soc.mem_req_addr == TOHOST_ADDR)) begin
      if (u_soc.mem_req_wdata == 32'd1) begin
        if (u_soc.u_core.dbg_traps != 32'd5) begin
          $display("RESULT: FAIL (dbg_traps=%0d, expected 5)",
                   u_soc.u_core.dbg_traps);
        end else if (u_soc.u_core.dbg_flushes !==
                     (2*u_soc.u_core.dbg_br_mispredicts + u_soc.u_core.dbg_late_mp
                      + 4*u_soc.u_core.dbg_traps)) begin
          $display("RESULT: FAIL (books: flushes=%0d mispredicts=%0d traps=%0d)",
                   u_soc.u_core.dbg_flushes,
                   u_soc.u_core.dbg_br_mispredicts,
                   u_soc.u_core.dbg_traps);
        end else begin
          $display("books: flushes=%0d = 2x%0d mispredicts + 4x%0d traps",
                   u_soc.u_core.dbg_flushes,
                   u_soc.u_core.dbg_br_mispredicts,
                   u_soc.u_core.dbg_traps);
          $display("RESULT: PASS");
        end
      end else begin
        $display("RESULT: FAIL (sub-test %0d)", u_soc.mem_req_wdata >> 1);
      end
      repeat (4) @(posedge clk);
      $finish;
    end
  end

  initial begin
    repeat (TIMEOUT_CYCLES) @(posedge clk);
    $display("RESULT: FAIL (timeout, pc=%08h, count(tp)=%0d)",
             u_soc.u_core.pc, u_soc.u_core.u_rf.regs[4]);
    $finish;
  end
endmodule
