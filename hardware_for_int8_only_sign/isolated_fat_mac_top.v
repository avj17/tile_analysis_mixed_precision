`timescale 1ns / 1ps

module isolated_fat_mac_top (
    input  wire               clk,
    input  wire signed [7:0]  act_in,
    input  wire signed [7:0]  weight_in,
    output reg  signed [15:0] final_product_out
);
    wire [1:0] tag_wire;
    wire [7:0] mag_wire;
    wire       sign_wire;
    wire signed [15:0] mac_out;

    // The Combinational Overhead
    int8_core_extractor extractor_inst (
        .weight_in(weight_in),
        .tag_out(tag_wire),
        .mag_out(mag_wire),
        .sign_out(sign_wire)
    );

    // The Core Math with internal input FFs
    fat_mac_lane mac_inst (
        .clk(clk),
        .act_in(act_in),
        .mag_in(mag_wire),
        .sign_in(sign_wire),
        .tag_in(tag_wire),
        .final_product(mac_out)
    );

    // The Output Boundary Flip-Flop
    always @(posedge clk) begin
        final_product_out <= mac_out;
    end
endmodule