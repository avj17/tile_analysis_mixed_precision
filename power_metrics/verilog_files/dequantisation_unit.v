`timescale 1ns / 1ps

module dequantisation_unit (
    // No clock or reset needed here anymore
    input  wire signed [27:0] spatial_sum_in,
    input  wire [7:0]         weight_shared_exp, 
    input  wire [7:0]         act_shared_exp,    
    output reg  [31:0]        fp32_out
);

    reg [27:0] abs_sum;
    reg sign;
    reg [4:0]  lzc;      
    reg [7:0]  fp_exp;   
    reg [22:0] fp_man;   
    reg [27:0] shifted_sum;
    integer i;

    // Purely combinational logic cloud
    always @(*) begin
        if (spatial_sum_in == 28'd0) begin
            fp32_out = 32'd0; 
        end else begin
            sign = spatial_sum_in[27];
            abs_sum = sign ? (~spatial_sum_in + 1'b1) : spatial_sum_in;
            
            lzc = 0;
            for (i = 27; i >= 0; i = i - 1) begin
                if (abs_sum[i] == 1'b1 && lzc == 0) lzc = 27 - i;
            end
            
            shifted_sum = abs_sum << lzc;
            fp_man = shifted_sum[26:4];
            
            // Reconstruct the floating point scale (using blocking assignments)
            // Combined bias is 254. Subtract 127 for FP32 bias, minus 14 for integer scaling
            fp_exp = weight_shared_exp + act_shared_exp - 8'd141 - lzc;
            
            fp32_out = {sign, fp_exp, fp_man};
        end
    end
endmodule