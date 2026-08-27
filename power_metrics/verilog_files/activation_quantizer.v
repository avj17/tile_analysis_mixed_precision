`timescale 1ns / 1ps

module activation_quantizer (
    input  wire [255:0] bf16_acts_flat, // 16 x 16-bit BF16 activations
    
    output reg  [127:0] int8_acts_flat, // 16 x 8-bit INT8 activations
    output reg  [7:0]   act_shared_exp  // Shared maximum exponent
);

    reg [15:0] unpacked_acts [0:15];
    reg [7:0]  exponents [0:15];
    reg        signs [0:15];
    reg [7:0]  mantissas [0:15]; // Includes hidden '1'
    
    reg [7:0]  max_exp;
    reg [7:0]  shift_amt;
    reg [7:0]  aligned_mag;
    
    integer i;

    always @(*) begin
        max_exp = 8'd0;
        
        // 1. Unpack and find max exponent
        for (i = 0; i < 16; i = i + 1) begin
            unpacked_acts[i] = bf16_acts_flat[(i*16) +: 16];
            signs[i]         = unpacked_acts[i][15];
            exponents[i]     = unpacked_acts[i][14:7];
            mantissas[i]     = {1'b1, unpacked_acts[i][6:0]};
            
            if (exponents[i] > max_exp) begin
                max_exp = exponents[i];
            end
        end
        
        act_shared_exp = max_exp;
        
        // 2. Align, right-shift, and convert to 2's complement INT8
        for (i = 0; i < 16; i = i + 1) begin
            // We shift by (max_exp - exp) + 1 to drop the LSB and fit 7-bit magnitude
            shift_amt = (max_exp - exponents[i]) + 1; 
            aligned_mag = mantissas[i] >> shift_amt;
            
            if (signs[i]) begin
                int8_acts_flat[(i*8) +: 8] = ~aligned_mag + 1'b1; // Negative, i mean in int8/any oither we do store in 2s complment form , that s wy we are storing like that based on the sign bit
            end else begin
                int8_acts_flat[(i*8) +: 8] = aligned_mag;         // Positive
            end
        end
    end
endmodule