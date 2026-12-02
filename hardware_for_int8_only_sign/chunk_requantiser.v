`timescale 1ns / 1ps

module chunk_requantizer (
    input  wire signed [31:0] accumulator_in,
    
    // The combined scale (Sw * Sa) converted to a fixed-point integer by the compiler
    input  wire [15:0]        chunk_scale_int, 
    
    // How many bits to shift right to normalize the fixed-point math
    input  wire [4:0]         chunk_shift,     
    
    // The final scaled result (can be clamped back to INT8 for the next layer)
    output wire signed [31:0] scaled_output 
);

    // Multiply the INT32 sum by the 16-bit fixed-point scale (Yields a 48-bit internal product)
    wire signed [47:0] scaled_product = accumulator_in * $signed({1'b0, chunk_scale_int});
    
    // Shift right to restore the decimal place
    assign scaled_output = scaled_product >>> chunk_shift;

endmodule