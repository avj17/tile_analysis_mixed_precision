`include "dummy_ips.v"

module dequantization_unit (
    input  wire               clk,
    input  wire               rst_n,//active low reset
    input  wire               enable,            // Pulses high when accumulator finishes a row
    input  wire signed [31:0] int32_sum,         // The full 32-bit integer sum from the accumulator
    
    // The reciprocal scale factors (1/S_w and 1/S_a)
    input  wire        [15:0] wt_scale_factor,   // S_w from memory_decoder
    input  wire        [15:0] act_scale_factor,  // S_a from activation controller
    
    output reg         [15:0] final_out_fp16,    // Final mathematically true value
    output reg                valid_out          // Handshake signal for the next layer
);

    // Internal wires connecting the IP block-s
    wire [15:0] float_converted_sum; 
    wire [15:0] combined_scale;
    wire [15:0] fp_product;
    

    
    // 1. Convert INT32 to FP16
    // Takes the full 32-bit signed integer and outputs a 16-bit float
    DW_fp_flt2i #(32, 16) int_to_float_ip (
        .int_in(int32_sum),
        .float_out(float_converted_sum)
    );
    
    // 2. Pre-multiply the two scales together (FP16 * FP16)
    // Instantiating a generic FP16 Multiplier (1 Sign bit, 5 Exp, 10 Mantissa)
    DW_fp_mult #(16, 5, 10) scale_multiplier_ip (
        .a(wt_scale_factor),
        .b(act_scale_factor),
        .rnd(3'b000),           // Round-to-nearest rounding mode
        .z(combined_scale)
    );

    // 3. Multiply the float sum by the combined scale (FP16 * FP16)
    DW_fp_mult #(16, 5, 10) final_multiplier_ip (
        .a(float_converted_sum),
        .b(combined_scale),
        .rnd(3'b000),           // Round-to-nearest rounding mode
        .z(fp_product)
    );


    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            final_out_fp16 <= 16'd0;
            valid_out      <= 1'b0;
        end else if (enable) begin
            // When the control unit signals the row is done, latch the final math
            final_out_fp16 <= fp_product;
            valid_out      <= 1'b1;
        end 
        else begin
            // Pulse valid for exactly one cycle
            valid_out      <= 1'b0; 
        end
    end

endmodule