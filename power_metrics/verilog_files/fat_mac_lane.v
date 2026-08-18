`timescale 1ns / 1ps

module fat_mac_lane (
    input  wire signed [15:0] wt_int16_in, // Aligned weight from the tile converter
    input  wire signed [7:0]  act_int8_in, // Fixed 8-bit activation
    output reg  signed [23:0] product_out
);

    // 1. Instantiate the Leading Zero Detector (LZD)
    wire [1:0] precision_tag;
    lzd_precision_tagger lzd_inst (
        .int16_in(wt_int16_in),
        .tag_out(precision_tag)
    );

    // 2. Operand Isolation Wires (Forces inputs to 0 to kill dynamic power)
    wire signed [1:0]  wt_i2  = (precision_tag == 2'b00) ? wt_int16_in[1:0]   : 2'sd0;
    wire signed [3:0]  wt_i4  = (precision_tag == 2'b01) ? wt_int16_in[3:0]   : 4'sd0;
    wire signed [7:0]  wt_i8  = (precision_tag == 2'b10) ? wt_int16_in[7:0]   : 8'sd0;
    wire signed [15:0] wt_i16 = (precision_tag == 2'b11) ? wt_int16_in[15:0]  : 16'sd0;

    wire signed [7:0]  act_i2  = (precision_tag == 2'b00) ? act_int8_in : 8'sd0;
    wire signed [7:0]  act_i4  = (precision_tag == 2'b01) ? act_int8_in : 8'sd0;
    wire signed [7:0]  act_i8  = (precision_tag == 2'b10) ? act_int8_in : 8'sd0;
    wire signed [7:0]  act_i16 = (precision_tag == 2'b11) ? act_int8_in : 8'sd0;

    // 3. Instantiate the 4 physical MACs
    wire signed [23:0] prod_i2, prod_i4, prod_i8, prod_i16;

    mac_int2  u_mac2  (.wt_in(wt_i2),  .act_in(act_i2),  .product_out(prod_i2));
    mac_int4  u_mac4  (.wt_in(wt_i4),  .act_in(act_i4),  .product_out(prod_i4));
    mac_int8  u_mac8  (.wt_in(wt_i8),  .act_in(act_i8),  .product_out(prod_i8));
    mac_int16 u_mac16 (.wt_in(wt_i16), .act_in(act_i16), .product_out(prod_i16));

    // 4. Output Multiplexer (The Funnel)
    always @(*) begin
        case (precision_tag)
            2'b00: product_out = prod_i2;
            2'b01: product_out = prod_i4;
            2'b10: product_out = prod_i8;
            2'b11: product_out = prod_i16;
            default: product_out = 24'sd0;
        endcase
    end

endmodule