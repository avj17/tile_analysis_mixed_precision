`timescale 1ns / 1ps

module int32_accumulator #(
    parameter CHUNK_SIZE = 16 // To match the spatial tree's dynamic width
)(
    input  wire clk,
    input  wire reset,         // Flushes the bucket to start a new dot product
    input  wire accumulate_en, // High when a valid spatial sum arrives
    
    // Dynamically sized input from the spatial tree (e.g., 20 bits for 16 lanes)
    input  wire signed [15 + $clog2(CHUNK_SIZE) : 0] spatial_sum_in,
    
    // Massive 32-bit output bucket
    output reg  signed [31:0] accumulator_out
);

    always @(posedge clk) begin
        if (reset) begin
            // Clear the accumulator to zero for a new output pixel/neuron
            accumulator_out <= 32'sd0; 
        end 
        else if (accumulate_en) begin
            // Sign-extend the spatial sum to 32 bits and add it to the running total
            accumulator_out <= accumulator_out + spatial_sum_in;
        end
    end

endmodule