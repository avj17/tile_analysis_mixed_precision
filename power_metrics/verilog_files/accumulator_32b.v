`timescale 1ns / 1ps

module accumulator_32b (
    input  wire clk,
    input  wire rst_n,
    
    input  wire clear,             // High to wipe total
    input  wire accumulate_enable, // High when valid data arrives
    
    input  wire [31:0] fp32_in,    // FP32 from Dequantizer
    output reg  [31:0] fp32_out    // Final FP32 running total
);

    // Combinational Floating Point Adder (Placeholder for actual IP)
    // In a real ASIC flow, this is replaced by an optimized IP block (e.g., DW_fp_add)
    wire [31:0] next_fp32_sum;
    
    // For now, we simulate behavioral addition (Note: Not synthesizable without IP wrapper)
    // assign next_fp32_sum = fp32_out + fp32_in; -> Requires IP!
    fp32_adder_ip u_fp32_add (
        .a(fp32_out),
        .b(fp32_in),
        .sum(next_fp32_sum)
    );

    // The Capture Flip-Flop (Sequential Boundary)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fp32_out <= 32'd0;
        end else if (clear) begin
            if (accumulate_enable) begin
                fp32_out <= fp32_in; // Load new base
            end else begin
                fp32_out <= 32'd0;
            end
        end else if (accumulate_enable) begin
            fp32_out <= next_fp32_sum; // Accumulate
        end
    end

endmodule