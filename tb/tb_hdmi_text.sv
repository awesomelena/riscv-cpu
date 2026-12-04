`timescale 1ns/1ps

module tb_hdmi_text;

  logic clk_pix = 0, clk_cpu = 0, rst_n = 0;
  always #19.841 clk_pix = ~clk_pix;   // 25.2 MHz
  always #5      clk_cpu = ~clk_cpu;   // 100 MHz

  logic [9:0] ch0, ch1, ch2;
  logic       de_dbg, hs_dbg, vs_dbg;
  logic       char_we = 0;
  logic [11:0] char_waddr = 0;
  logic [7:0]  char_wdata = 0;

  hdmi_out #(.FONT_MEM("../rtl/video/font8x16.mem")) dut (
    .clk_pix(clk_pix), .rst_n_pix(rst_n),
    .tmds_ch0(ch0), .tmds_ch1(ch1), .tmds_ch2(ch2),
    .de_dbg(de_dbg), .hsync_dbg(hs_dbg), .vsync_dbg(vs_dbg),
    .test_mode(2'b00),
    .fg_rgb(24'hFFFFFF), .bg_rgb(24'h000040),
    .clk_cpu(clk_cpu),
    .char_we(char_we), .char_waddr(char_waddr), .char_wdata(char_wdata)
  );

  // golden model state
  logic [7:0] font [0:1535];
  logic [7:0] screen [0:2399];
  initial begin
    $readmemh("../rtl/video/font8x16.mem", font);
    for (integer i = 0; i < 2400; i = i + 1) screen[i] = 8'h20;
  end

  // TMDS decode (inverse of the encoder, DVI 1.0 3.2.2)
  function automatic [7:0] tmds_decode(input [9:0] sym);
    reg [7:0] d;
    integer k;
    begin
      d = sym[9] ? ~sym[7:0] : sym[7:0];
      tmds_decode[0] = d[0];
      for (k = 1; k < 8; k = k + 1)
        tmds_decode[k] = sym[8] ? (d[k] ^ d[k-1]) : ~(d[k] ^ d[k-1]);
    end
  endfunction

  function automatic bit is_ctrl_sym(input [9:0] sym);
    is_ctrl_sym = (sym == 10'b1101010100) || (sym == 10'b0010101011) ||
                  (sym == 10'b0101010100) || (sym == 10'b1010101011);
  endfunction

  // write a string into the char RAM via the CPU port
  task automatic put_string(input integer row, input integer col,
                            input [8*32-1:0] s, input integer len);
    integer i;
    begin
      for (i = 0; i < len; i = i + 1) begin
        @(posedge clk_cpu);
        char_we    <= 1'b1;
        char_waddr <= 12'(row*80 + col + i);
        char_wdata <= s[8*(len-1-i) +: 8];
        screen[row*80 + col + i] = s[8*(len-1-i) +: 8];
      end
      @(posedge clk_cpu);
      char_we <= 1'b0;
    end
  endtask

  // expected colour of pixel (x, y) from the golden model
  function automatic [23:0] expected_rgb(input integer x, input integer y);
    reg [7:0] code, bits;
    reg [6:0] glyph;
    begin
      code  = screen[(y/16)*80 + (x/8)];
      glyph = (code >= 32 && code <= 127) ? 7'(code - 32) : 7'd0;
      bits  = font[{glyph, 4'(y % 16)}];
      expected_rgb = bits[7 - (x % 8)] ? 24'hFFFFFF : 24'h000040;
    end
  endfunction

  integer errors = 0;
  integer de_cnt = 0, hs_pulses = 0, vs_pulses = 0;
  logic   hs_q = 1, vs_q = 1;

  integer frame_de;

  initial begin
    // hold reset a few cycles of both clocks
    repeat (4) @(posedge clk_pix);
    rst_n = 1;

    put_string(0,  0, "HELLO FROM LENAS CPU", 20);
    put_string(29, 60, "!\"#$%&'()*+,-./01234", 20);   // punct + digits
    put_string(15, 39, "@", 1);                        // dead centre

    @(negedge vs_dbg);
    @(posedge vs_dbg);
    @(posedge clk_pix);

    frame_de = 0;
    begin : frame_check
      integer prev_de, prev_x, prev_y;
      reg [23:0] got, exp;
      prev_de = -1;  // -1: no valid previous sample yet
      repeat (800 * 525 + 1) begin
        @(posedge clk_pix);
        #1;
        if (prev_de == 1) begin
          got = {tmds_decode(ch2), tmds_decode(ch1), tmds_decode(ch0)};
          exp = expected_rgb(prev_x, prev_y);
          if (got !== exp) begin
            errors = errors + 1;
            if (errors <= 10)
              $display("PIXEL MISMATCH (%0d,%0d): got %h exp %h",
                       prev_x, prev_y, got, exp);
          end
        end else if (prev_de == 0) begin
          // blanking: all three symbols must be control codes
          if (!is_ctrl_sym(ch0) || !is_ctrl_sym(ch1) || !is_ctrl_sym(ch2)) begin
            errors = errors + 1;
            if (errors <= 10)
              $display("NON-CTRL SYMBOL IN BLANKING: %b %b %b", ch0, ch1, ch2);
          end
        end
        prev_de = de_dbg ? 1 : 0;
        if (de_dbg) begin
          prev_x = frame_de % 640;
          prev_y = frame_de / 640;
          frame_de = frame_de + 1;
        end
        if (hs_q && !hs_dbg) hs_pulses = hs_pulses + 1;
        if (vs_q && !vs_dbg) vs_pulses = vs_pulses + 1;
        hs_q = hs_dbg; vs_q = vs_dbg;
        de_cnt = de_cnt + (de_dbg ? 1 : 0);
      end
    end

    if (frame_de != 640*480) begin
      $display("DE COUNT WRONG: %0d, expected %0d", frame_de, 640*480);
      errors = errors + 1;
    end
    if (hs_pulses != 525) begin
      $display("HSYNC PULSES: %0d, expected 525", hs_pulses);
      errors = errors + 1;
    end
    if (vs_pulses != 1) begin
      $display("VSYNC PULSES: %0d, expected 1", vs_pulses);
      errors = errors + 1;
    end

    if (errors == 0) $display("RESULT: PASS (%0d pixels checked)", frame_de);
    else             $display("RESULT: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin
    #40_000_000;  // 40 ms > 2 frames
    $display("RESULT: FAIL (timeout)");
    $finish;
  end
endmodule
