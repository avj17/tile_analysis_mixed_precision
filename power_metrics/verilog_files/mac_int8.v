`timescale 1ns / 1ps

module mac_int8 (
    input  wire signed [7:0]  wt_in,       // 8-bit signed weight
    input  wire signed [7:0]  act_in,      // 8-bit signed activation
    output wire signed [23:0] product_out  // Sign-extended to standard 24-bit
);
    wire signed [15:0] raw_prod;
    assign raw_prod    = wt_in * act_in;
    assign product_out = {{8{raw_prod[15]}}, raw_prod}; // Sign-extend to 24 bits
endmodule