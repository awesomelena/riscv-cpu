`timescale 1ns/1ps

module tb_core #(parameter bit WB = 0);

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic halted;

  soc_top #(.PROGRAM_HEX("program.hex"), .DCACHE_WB(WB)) u_soc (
    .clk    (clk),
    .rst_n  (rst_n),
    .irq_ext(1'b0), 
    .btn(4'b0), .sw(2'b0), 
    .halted (halted)
  );

  // 100 MHz clock
  always #5 clk = ~clk;

  always @(posedge clk) begin
    if (rst_n && !halted && !u_soc.u_core.flush_d)
      $display("[%0t] pc=%08h instr=%08h", $time,
               u_soc.u_core.pc_id, u_soc.u_core.instr_id);
  end

  int errors = 0;

  task check_reg(input int idx, input logic [31:0] expect_val);
    if (u_soc.u_core.u_rf.regs[idx] !== expect_val) begin
      $display("FAIL: x%0d = 0x%08h, expected 0x%08h",
               idx, u_soc.u_core.u_rf.regs[idx], expect_val);
      errors++;
    end else
      $display("PASS: x%0d = 0x%08h", idx, expect_val);
  endtask

  task check_mem(input int word_idx, input logic [31:0] expect_val);
    if (u_soc.u_mem.mem[word_idx] !== expect_val) begin
      $display("FAIL: dmem[%0d] = 0x%08h, expected 0x%08h",
               word_idx, u_soc.u_mem.mem[word_idx], expect_val);
      errors++;
    end else
      $display("PASS: dmem[%0d] = 0x%08h", word_idx, expect_val);
  endtask

  initial begin
    $dumpfile("waves.vcd");
    $dumpvars(0, tb_core);

    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    wait (halted);
    repeat (2) @(posedge clk);

    $display("--- core halted, checking results ---");
    // expectations for sw/test.S:
    check_reg(3, 32'd12);          // x3 = 5 + 7
    check_reg(5, 32'd12);          // x5 = loaded back from memory
    check_reg(6, 32'd50);          // x6 = loop accumulator 5*10
    check_reg(7, 32'hfffffff4);    // x7 = 0 - 12 (sub test)
    if (WB) $display("(WB config: dmem[8256] backing check skipped - line legitimately dirty; x5 covers it)");
    else check_mem(8256, 32'd12);       // "result" word at 0x80008100
    check_mem(8192, 32'd1);        // tohost = 1 (success report)

    if (errors == 0) $display("=== ALL CHECKS PASSED ===");
    else             $display("=== %0d CHECK(S) FAILED ===", errors);

    $display("traffic: mem_rd_words=%0d mem_wr_words=%0d writebacks=%0d",
             u_soc.mem_rd_words, u_soc.mem_wr_words, u_soc.dcache_writebacks);
    $display("I$: hits=%0d misses=%0d   D$: hits=%0d misses=%0d",
             u_soc.icache_hits, u_soc.icache_misses,
             u_soc.dcache_hits, u_soc.dcache_misses);
    $display("stalls: cache=%0d hazard=%0d muldiv=%0d",
             u_soc.u_core.dbg_stall_cache, u_soc.u_core.dbg_stall_hazard,
             u_soc.u_core.dbg_stall_muldiv);
    $display("cycles=%0d  instructions=%0d  CPI=%0d.%02d",
             u_soc.u_core.dbg_cycles, u_soc.u_core.dbg_instret,
             u_soc.u_core.dbg_cycles / u_soc.u_core.dbg_instret,
             (u_soc.u_core.dbg_cycles * 100 / u_soc.u_core.dbg_instret) % 100);
    $finish;
  end

  // safety net
  initial begin
    #200000;
    $display("TIMEOUT: core never halted - check PC/branch logic");
    $finish;
  end

endmodule
