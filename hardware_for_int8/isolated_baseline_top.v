`timescale 1ns / 1ps

module isolated_baseline_top (
    input  wire               clk,
    input  wire signed [7:0]  act_in,
    input  wire signed [7:0]  weight_in,
    output reg  signed [15:0] final_product_out
);
    wire signed [15:0] mac_out;

    // Instantiate your existing baseline MAC
    baseline_mac_lane baseline_inst (
        .clk(clk),
        .act_in(act_in),
        .weight_in(weight_in),
        .final_product(mac_out)
    );

    // The Output Boundary Flip-Flop
    always @(posedge clk) begin
        final_product_out <= mac_out;
    end
endmodule