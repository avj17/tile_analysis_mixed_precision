`timescale 1ns / 1ps

module integer_spatial_tree #(
    parameter CHUNK_SIZE = 16 // Easily changed to 32 from the top module
)(
    // Flattened input bus: CHUNK_SIZE * 16 bits wide
    // Example: For 16 lanes, this is a 256-bit wide bus.
    input  wire [(CHUNK_SIZE * 16) - 1 : 0] product_bus_in,
    
    // Output width scales automatically to prevent overflow: 16 bits + log2(CHUNK_SIZE)
    // 16 lanes = 20 bits. 32 lanes = 21 bits.
    output reg signed [15 + $clog2(CHUNK_SIZE) : 0] spatial_sum
);

    // Calculate the dynamic output width for sign extension during addition
    localparam OUT_WIDTH = 16 + $clog2(CHUNK_SIZE);

    integer i;
    reg signed [15:0] current_product;

    always @(*) begin
        // 1. Initialize the accumulator to zero
        spatial_sum = {OUT_WIDTH{1'b0}};
        
        // 2. Add all lanes together
        for (i = 0; i < CHUNK_SIZE; i = i + 1) begin
            
            // Slice the 16-bit chunk for the current lane out of the flat bus
            current_product = product_bus_in[(i * 16) +: 16];
            
            // Sign-extend and add to the running total
            spatial_sum = spatial_sum + current_product;
        end
    end

endmodule