`timescale 1ns / 1ps

module baseline_mac_lane (
    input  wire clk,
    input  wire signed [7:0] act_in,
    input  wire signed [7:0] weight_in,
    output wire signed [15:0] final_product
);
    // Standard pipeline registers (Always active, no power-gating)
    reg signed [7:0] act_reg;
    reg signed [7:0] weight_reg;

    always @(posedge clk) begin
        act_reg    <= act_in;
        weight_reg <= weight_in;
    end

    // Pure 8-bit multiplier
    assign final_product = act_reg * weight_reg;

endmodule