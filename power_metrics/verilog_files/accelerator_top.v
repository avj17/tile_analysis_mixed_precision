`timescale 1ns / 1ps

module accelerator_top (
    input  wire [255:0] bf16_weight_tile_in, // 16x 16-bit BF16 weights
    input  wire [127:0] int8_act_tile_in,    // 16x 8-bit INT8 activations
    output wire [383:0] parallel_products_out, // 16x 24-bit products (to spatial adder)
    output wire [7:0]   shared_exponent_out  // Sent to the dequantizer later
);

    // 1. Convert the BF16 tile into aligned INT16s
    wire [255:0] int16_weight_tile;
    
    bf16_to_int16_tile_converter tile_converter (
        .bf16_tile_in(bf16_weight_tile_in),
        .int16_tile_out(int16_weight_tile),
        .shared_exponent_out(shared_exponent_out)
    );

    // 2. Generate the 16 parallel Fat MAC Lanes
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : mac_lanes
            // FIXED: Using the +: operator for variable array slicing
            wire signed [15:0] lane_wt  = int16_weight_tile[(i*16) +: 16];
            wire signed [7:0]  lane_act = int8_act_tile_in[(i*8) +: 8];
            
            // Wire to catch the 24-bit product
            wire signed [23:0] lane_prod;

            // Instantiate the Fat MAC Lane
            fat_mac_lane lane_inst (
                .wt_int16_in(lane_wt),
                .act_int8_in(lane_act),
                .product_out(lane_prod)
            );

            // FIXED: Using the +: operator to pack the output bus
            assign parallel_products_out[(i*24) +: 24] = lane_prod;
        end
    endgenerate

endmodule