`timescale 1ns/1ps

module tb_demo_irq;

  localparam logic [31:0] TOHOST_ADDR = 32'h8000_8000;
  localparam int DEB = 20;   // shortened debounce window

  logic clk = 0, rst_n = 0, halted;
  logic [3:0] btn = 4'b0;
  logic [1:0] sw  = 2'b0;
  logic        char_we;
  logic [11:0] char_waddr;
  logic [7:0]  char_wdata;
  logic [23:0] fg_rgb;

  soc_top #(.PROGRAM_HEX(""), .IRQ_DEBOUNCE(DEB)) u_soc (
    .clk(clk), .rst_n(rst_n),
    .irq_ext(1'b0), .btn(btn), .sw(sw),
    .uart_txd(), .led(),
    .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata),
    .fg_rgb(fg_rgb), .bg_rgb(),
    .halted(halted)
  );

  always #5 clk = ~clk;

  logic [7:0] shadow [0:2399];
  initial for (integer i = 0; i < 2400; i = i + 1) shadow[i] = 8'h00;
  always @(posedge clk) if (char_we) shadow[char_waddr] <= char_wdata;

  task automatic press(input integer b);
    begin
      btn[b] = 1'b1;
      repeat (DEB * 3) @(posedge clk);   // > sync + debounce window
      btn[b] = 1'b0;
      repeat (DEB * 3) @(posedge clk);
      repeat (20_000) @(posedge clk);    // handler + repaint headroom
    end
  endtask

  initial begin
    #1;
    $readmemh("../sw/demo/demo_irq_sim.hex", u_soc.u_mem.mem);
    repeat (4) @(posedge clk);
    rst_n = 1'b1;

    repeat (60_000) @(posedge clk);      // boot + first paint

    press(0);                            // white -> green
    press(0);                            // green -> yellow
    press(1);                            // log line #1
    // program exits once traps >= 3
  end

  always @(posedge clk) begin
    if (rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready
              && u_soc.mem_req_we && (u_soc.mem_req_addr == TOHOST_ADDR)) begin : done
      integer errors, i;
      reg [8*17-1:0] es;
      errors = 0;

      if (u_soc.mem_req_wdata != 32'd1) begin
        $display("RESULT: FAIL (exit code %0d)", u_soc.mem_req_wdata >> 1);
        $finish;
      end
      if (fg_rgb !== 24'hFFFF00) begin
        $display("FG after 2x BTN0: %h, expected FFFF00", fg_rgb);
        errors = errors + 1;
      end
      if (u_soc.u_core.dbg_traps !== 32'd3) begin
        $display("dbg_traps = %0d, expected 3", u_soc.u_core.dbg_traps);
        errors = errors + 1;
      end
      if (u_soc.u_core.dbg_flushes !==
          (2*u_soc.u_core.dbg_br_mispredicts + u_soc.u_core.dbg_late_mp + 4*u_soc.u_core.dbg_traps)) begin
        $display("BOOKS BROKEN: flushes=%0d mispredicts=%0d traps=%0d",
                 u_soc.u_core.dbg_flushes,
                 u_soc.u_core.dbg_br_mispredicts, u_soc.u_core.dbg_traps);
        errors = errors + 1;
      end
      es = "BUTTON 1 PRESS #1";
      for (i = 0; i < 17; i = i + 1)
        if (shadow[10*80 + i] !== es[8*(16-i) +: 8]) begin
          errors = errors + 1;
          if (errors < 6)
            $display("LOG ROW(%0d): got %02h exp '%c'",
                     i, shadow[10*80+i], es[8*(16-i) +: 8]);
        end

      if (errors == 0) $display("RESULT: PASS");
      else             $display("RESULT: FAIL (%0d errors)", errors);
      $finish;
    end
  end

  initial begin
    repeat (4_000_000) @(posedge clk);
    $display("RESULT: FAIL (timeout, pc=%08h traps=%0d)",
             u_soc.u_core.pc, u_soc.u_core.dbg_traps);
    $finish;
  end
endmodule
