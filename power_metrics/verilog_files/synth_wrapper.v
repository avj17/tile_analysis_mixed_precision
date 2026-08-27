`timescale 1ns / 1ps

module synth_wrapper (
    input  wire clk,
    input  wire rst_n,
    
    // Top-level ports (Genus sees these)
    input  wire clear_acc,
    input  wire acc_enable,
    input  wire apply_relu,
    input  wire [255:0] bf16_weights_in,
    input  wire [255:0] bf16_acts_in,
    
    output reg  [15:0]  bf16_final_out
);

    // 1. Input Registers (The missing Launch FFs for testing)
    reg [255:0] reg_weights_in;
    reg [255:0] reg_acts_in;
    reg reg_clear_acc, reg_acc_enable, reg_apply_relu;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_weights_in <= 256'd0;
            reg_acts_in    <= 256'd0;
            reg_clear_acc  <= 1'b0;
            reg_acc_enable <= 1'b0;
            reg_apply_relu <= 1'b0;
        end else begin
            reg_weights_in <= bf16_weights_in;
            reg_acts_in    <= bf16_acts_in;
            reg_clear_acc  <= clear_acc;
            reg_acc_enable <= acc_enable;
            reg_apply_relu <= apply_relu;
        end
    end

    // 2. Instantiate Your Actual Core
    wire [15:0] core_bf16_out;
    
    accelerator_top u_core (
        .clk(clk),
        .rst_n(rst_n),
        .clear_acc(reg_clear_acc),
        .acc_enable(reg_acc_enable),
        .apply_relu(reg_apply_relu),
        .bf16_weights_in(reg_weights_in),
        .bf16_acts_in(reg_acts_in),
        .bf16_final_out(core_bf16_out)
    );

    // 3. Output Register (Optional but guarantees Genus caps the path perfectly)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bf16_final_out <= 16'd0;
        end else begin
            bf16_final_out <= core_bf16_out;
        end
    end

endmodule