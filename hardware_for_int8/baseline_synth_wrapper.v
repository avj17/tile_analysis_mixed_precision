`timescale 1ns / 1ps

module baseline_synth_wrapper #(
    parameter CHUNK_SIZE = 16
)(
    input  wire clk,
    input  wire reset,
    input  wire accumulate_en,
    input  wire [(CHUNK_SIZE * 8) - 1 : 0] activation_bus_in, 
    input  wire [(CHUNK_SIZE * 8) - 1 : 0] weight_bus_in,
    input  wire [15:0] chunk_scale_int,
    input  wire [4:0]  chunk_shift,
    output reg  signed [31:0] final_scaled_out
);

    // 1. Input Registers
    reg accumulate_en_reg;
    reg [(CHUNK_SIZE * 8) - 1 : 0] activation_bus_reg;
    reg [(CHUNK_SIZE * 8) - 1 : 0] weight_bus_reg;
    reg [15:0] chunk_scale_int_reg;
    reg [4:0]  chunk_shift_reg;

    always @(posedge clk) begin
        if (reset) begin
            accumulate_en_reg   <= 0;
            activation_bus_reg  <= 0;
            weight_bus_reg      <= 0;
            chunk_scale_int_reg <= 0;
            chunk_shift_reg     <= 0;
        end else begin
            accumulate_en_reg   <= accumulate_en;
            activation_bus_reg  <= activation_bus_in;
            weight_bus_reg      <= weight_bus_in;
            chunk_scale_int_reg <= chunk_scale_int;
            chunk_shift_reg     <= chunk_shift;
        end
    end

    // 2. The Baseline Core (Dumb INT8)
    wire signed [31:0] core_out;

    baseline_accelerator_top #(
        .CHUNK_SIZE(CHUNK_SIZE)
    ) core_inst (
        .clk               (clk),
        .reset             (reset),
        .accumulate_en     (accumulate_en_reg),
        .activation_bus_in (activation_bus_reg),
        .weight_bus_in     (weight_bus_reg),
        .chunk_scale_int   (chunk_scale_int_reg),
        .chunk_shift       (chunk_shift_reg),
        .final_scaled_out  (core_out)
    );

    // 3. Output Registers
    always @(posedge clk) begin
        if (reset)
            final_scaled_out <= 0;
        else
            final_scaled_out <= core_out;
    end

endmodule