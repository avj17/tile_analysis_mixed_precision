`timescale 1ns / 1ps

module isolated_sm_top (
    input  wire               clk,
    input  wire signed [7:0]  act_in,
    input  wire signed [7:0]  weight_in,
    output reg  signed [15:0] final_product_out
);

    // 1. Convert 2's Complement to Sign-Magnitude
    wire       sign_wire;
    wire [7:0] mag_wire;
    wire [1:0] unused_tag;

    int8_core_extractor extractor (
        .weight_in(weight_in),
        .sign_out(sign_wire),
        .mag_out(mag_wire),
        .tag_out(unused_tag)
    );

    // 2. Feed the pure Positive Magnitude into the standard Baseline MAC
    wire signed [15:0] raw_product;
    
    baseline_mac_lane mac_core (
        .clk(clk),
        .act_in(act_in),
        .weight_in(mag_wire), // Only positive numbers enter here
        .final_product(raw_product)
    );

    // 3. Pipeline the sign bit to match the baseline MAC's 1-cycle latency
    reg sign_reg;
    always @(posedge clk) begin
        sign_reg <= sign_wire;
    end

    // 4. Sign Restoration & Flop-to-Flop Boundary
    always @(posedge clk) begin
        if (sign_reg) begin
            final_product_out <= (~raw_product) + 1'b1; // 2's comp negation
        end else begin
            final_product_out <= raw_product;
        end
    end

endmodule