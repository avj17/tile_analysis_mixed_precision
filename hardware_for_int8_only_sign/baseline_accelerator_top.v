`timescale 1ns / 1ps

module baseline_accelerator_top #(
    parameter CHUNK_SIZE = 16
)(
    input  wire clk,
    input  wire reset,
    input  wire accumulate_en,
    input  wire [(CHUNK_SIZE * 8) - 1 : 0] activation_bus_in, 
    input  wire [(CHUNK_SIZE * 8) - 1 : 0] weight_bus_in,
    input  wire [15:0] chunk_scale_int,
    input  wire [4:0]  chunk_shift,
    output wire signed [31:0] final_scaled_out
);

    wire [(CHUNK_SIZE * 16) - 1 : 0] product_bus; 

    genvar i;
    generate
        for (i = 0; i < CHUNK_SIZE; i = i + 1) begin : lane_array
            
            wire signed [7:0] current_weight = weight_bus_in[(i * 8) +: 8];
            wire signed [7:0] current_act    = activation_bus_in[(i * 8) +: 8];

            // Standard MAC lane without the Fat MAC tags
            baseline_mac_lane mac_lane_inst (
                .clk           (clk),
                .act_in        (current_act),
                .weight_in     (current_weight),
                .final_product (product_bus[(i * 16) +: 16])
            );
        end
    endgenerate

    wire signed [15 + $clog2(CHUNK_SIZE) : 0] spatial_sum;

    integer_spatial_tree #(
        .CHUNK_SIZE(CHUNK_SIZE)
    ) spatial_tree_inst (
        .product_bus_in (product_bus),
        .spatial_sum    (spatial_sum)
    );

    wire signed [31:0] raw_accumulator_out;

    int32_accumulator #(
        .CHUNK_SIZE(CHUNK_SIZE)
    ) accumulator_inst (
        .clk             (clk),
        .reset           (reset),
        .accumulate_en   (accumulate_en),
        .spatial_sum_in  (spatial_sum),
        .accumulator_out (raw_accumulator_out)
    );

    chunk_requantizer requantizer_inst (
        .accumulator_in  (raw_accumulator_out),
        .chunk_scale_int (chunk_scale_int),
        .chunk_shift     (chunk_shift),
        .scaled_output   (final_scaled_out)
    );

endmodule