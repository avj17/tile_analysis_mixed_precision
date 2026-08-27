`timescale 1ns / 1ps

// True BF16 Multiplier: 1-bit Sign, 8-bit Exp, 7-bit Mantissa
module mac_bf16_baseline (
    input  wire [15:0] bf16_a, // BF16 Activation / Weight
    input  wire [15:0] bf16_b,
    output wire [15:0] bf16_out
);
    // Unpack fields
    wire        sign_a = bf16_a[15];
    wire [7:0]  exp_a  = bf16_a[14:7];
    wire [7:0]  man_a  = {1'b1, bf16_a[6:0]}; // Implicit leading 1

    wire        sign_b = bf16_b[15];
    wire [7:0]  exp_b  = bf16_b[14:7];
    wire [7:0]  man_b  = {1'b1, bf16_b[6:0]};

    // 1. Sign Calculation
    wire sign_res = sign_a ^ sign_b;

    // 2. Mantissa Multiplication (8x8 = 16 bits)
    wire [15:0] man_prod = man_a * man_b;

    // 3. Exponent Addition with Bias (127) Correction
    wire [8:0] exp_sum = exp_a + exp_b - 8'd127;

    // 4. Normalization logic
    wire norm = man_prod[15];
    wire [7:0] final_exp = norm ? (exp_sum[7:0] + 1'b1) : exp_sum[7:0];
    wire [6:0] final_man = norm ? man_prod[14:8] : man_prod[13:7];

    // Assemble output
    assign bf16_out = (exp_a == 8'd0 || exp_b == 8'd0) ? 16'd0 : {sign_res, final_exp, final_man};
    
endmodule