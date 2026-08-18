`timescale 1ns / 1ps

module mac_int16 (
    input  wire signed [15:0] wt_in,       // 16-bit signed weight
    input  wire signed [7:0]  act_in,      // 8-bit signed activation
    output wire signed [23:0] product_out  // Full 24-bit product
);
    assign product_out = wt_in * act_in;
endmodule