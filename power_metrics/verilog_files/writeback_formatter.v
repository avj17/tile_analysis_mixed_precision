`timescale 1ns / 1ps

module writeback_formatter (
    input  wire [31:0] fp32_in,       // From Temporal Accumulator
    input  wire        apply_relu,    // Control signal
    
    output wire [15:0] bf16_out       // To SRAM / Next Layer
);

    wire sign;
    wire [7:0] exp;
    wire [22:0] man;
    
    assign {sign, exp, man} = fp32_in;

    // 1. ReLU Activation (If apply_relu is high and number is negative, output 0)
    wire [31:0] post_relu_fp32;
    assign post_relu_fp32 = (apply_relu && sign) ? 32'd0 : fp32_in;

    // 2. Rounding (Round to Nearest Even)
    // We look at the 16th bit of the FP32 mantissa to decide if we round up
    wire rounding_bit = post_relu_fp32[15]; 
    wire [15:0] truncated_upper_half = post_relu_fp32[31:16];
    
    // Add the rounding bit to the upper 16 bits
    wire [15:0] rounded_bf16 = truncated_upper_half + rounding_bit;

    // 3. Final Output
    // If the FP32 input was exactly zero, ensure BF16 output is zero
    assign bf16_out = (post_relu_fp32 == 32'd0) ? 16'd0 : rounded_bf16;

endmodule