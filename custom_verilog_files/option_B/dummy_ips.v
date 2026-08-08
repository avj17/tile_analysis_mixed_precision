`timescale 1ns / 1ps

// Mock Integer-to-Float Converter
module DW_fp_flt2i #(parameter P1=32, parameter P2=16) (
    input  wire [P1-1:0] int_in,
    output wire [P2-1:0] float_out
);
    // Just slice the bottom 16 bits so the compiler is happy
    // (This is NOT real floating point math, just for simulation bypassing)
    assign float_out = int_in[P2-1:0];
endmodule

// Mock Floating Point Multiplier
module DW_fp_mult #(parameter P1=16, parameter P2=5, parameter P3=10) (
    input  wire [P1-1:0] a,
    input  wire [P1-1:0] b,
    input  wire [2:0]    rnd,
    output wire [P1-1:0] z
);
    // Just do a raw integer multiply so the signal propagates
    // (Again, NOT real FP math)
    assign z = a * b;
endmodule