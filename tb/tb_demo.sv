`timescale 1ns/1ps

module tb_demo;

  localparam logic [31:0] TOHOST_ADDR = 32'h8000_8000;
  localparam int          TIMEOUT_CYCLES = 4_000_000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic halted;
  logic uart_txd;
  logic [3:0] led;
  logic        char_we;
  logic [11:0] char_waddr;
  logic [7:0]  char_wdata;

  soc_top #(.PROGRAM_HEX("")) u_soc (
    .clk(clk), .rst_n(rst_n),
    .irq_ext(1'b0), .btn(4'b0), .sw(2'b0),
    .uart_txd(uart_txd), .led(led),
    .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata),
    .fg_rgb(), .bg_rgb(),
    .halted(halted)
  );

  always #5 clk = ~clk;

  initial begin
    #1;
    $readmemh("../sw/demo/hello_sim.hex", u_soc.u_mem.mem);
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
  end

  // shadow screen
  logic [7:0] shadow [0:2399];
  initial for (integer i = 0; i < 2400; i = i + 1) shadow[i] = 8'h00;
  always @(posedge clk)
    if (char_we) shadow[char_waddr] <= char_wdata;

  // 115200 8N1 decoder (10416... ~868 clk per bit at 10ns clk)
  localparam int BITCLKS = 868;
  logic [7:0] uart_str [0:127];
  integer uart_len = 0;
  initial begin : uart_rx
    integer b;
    logic [7:0] ch;
    forever begin
      @(negedge uart_txd);              // start bit edge
      if (rst_n) begin            
        repeat (BITCLKS + BITCLKS/2) @(posedge clk);  // centre of bit 0
        ch = 8'h0;
        for (b = 0; b < 8; b = b + 1) begin
          ch[b] = uart_txd;
          if (b != 7) repeat (BITCLKS) @(posedge clk);
        end
        if (uart_len < 128) begin
          uart_str[uart_len] = ch;
          uart_len = uart_len + 1;
        end
        repeat (BITCLKS) @(posedge clk);  // stop bit
      end
    end
  end

  task automatic check_row(input integer row, input [8*40-1:0] s,
                           input integer len, inout integer errors);
    integer i;
    begin
      for (i = 0; i < len; i = i + 1) begin
        if (shadow[row*80 + i] !== s[8*(len-1-i) +: 8]) begin
          errors = errors + 1;
          $display("SCREEN(%0d,%0d): got %02h ('%c') exp '%c'",
                   row, i, shadow[row*80+i], shadow[row*80+i],
                   s[8*(len-1-i) +: 8]);
        end
      end
    end
  endtask

  always @(posedge clk) begin
    if (rst_n && u_soc.mem_req_valid && u_soc.mem_req_ready
              && u_soc.mem_req_we && (u_soc.mem_req_addr == TOHOST_ADDR)) begin : finish_blk
      integer errors;
      integer i, cpi100_sw;
      errors = 0;

      if (u_soc.mem_req_wdata != 32'd1) begin
        $display("RESULT: FAIL (program exit code %0d)", u_soc.mem_req_wdata >> 1);
        $finish;
      end

      check_row(0, "HELLO FROM LENAS CPU", 20, errors);
      check_row(1, "RV32IM 5-STAGE @ 100 MHZ", 24, errors);
      check_row(3, "CPI = ", 6, errors);

      // parse the CPI the software drew: "CPI = D.DD"
      cpi100_sw = (shadow[3*80+6] - "0") * 100
                + (shadow[3*80+8] - "0") * 10
                + (shadow[3*80+9] - "0");
      if (cpi100_sw < 100 || cpi100_sw > 400) begin
        $display("SELF-MEASURED CPI IMPLAUSIBLE: %0d/100", cpi100_sw);
        errors = errors + 1;
      end else begin
        $display("self-measured CPI = %0d.%02d", cpi100_sw/100, cpi100_sw%100);
      end

      if (led !== 4'h3) begin
        $display("LED = %h, expected 3", led);
        errors = errors + 1;
      end

      // uart must have spelled the banner prefix
      begin : uart_check
        reg [8*23-1:0] es;
        es = "HELLO FROM LENAS CPU - ";
        if (uart_len < 23) begin
          $display("UART: only %0d bytes decoded", uart_len);
          errors = errors + 1;
        end else begin
          for (i = 0; i < 23; i = i + 1)
            if (uart_str[i] !== es[8*(22-i) +: 8]) begin
              errors = errors + 1;
              $display("UART[%0d]: got %02h exp '%c'", i, uart_str[i], es[8*(22-i) +: 8]);
            end
        end
      end

      if (errors == 0) $display("RESULT: PASS");
      else             $display("RESULT: FAIL (%0d errors)", errors);
      $finish;
    end
  end

  initial begin
    repeat (TIMEOUT_CYCLES) @(posedge clk);
    $display("RESULT: FAIL (timeout, pc=%08h)", u_soc.u_core.pc);
    $finish;
  end
endmodule
