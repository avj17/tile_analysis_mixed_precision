`timescale 1ns / 1ps

module mac_int2 (
    input  wire signed [1:0]  wt_in,       // 2-bit signed weight
    input  wire signed [7:0]  act_in,      // 8-bit signed activation
    output wire signed [23:0] product_out  // Sign-extended to standard 24-bit
);
    wire signed [9:0] raw_prod;
    assign raw_prod    = wt_in * act_in;
    assign product_out = {{14{raw_prod[9]}}, raw_prod}; // Sign-extend to 24 bits
endmodule   