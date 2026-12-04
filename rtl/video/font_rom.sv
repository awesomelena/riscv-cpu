module font_rom #(
    parameter FONT_MEM = "font8x16.mem"
) (
    input  logic       clk,
    input  logic [7:0] char_code,
    input  logic [3:0] row,
    output logic [7:0] bits
);
    (* rom_style = "block" *)
    logic [7:0] rom [0:1535];

    initial $readmemh(FONT_MEM, rom);

    logic [6:0] glyph;
    assign glyph = (char_code >= 8'd32 && char_code <= 8'd127)
                 ? (char_code[6:0] - 7'd32)
                 : 7'd0;

    always_ff @(posedge clk) begin
        bits <= rom[{glyph, row}];
    end
endmodule
