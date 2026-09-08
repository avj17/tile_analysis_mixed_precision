`timescale 1ns / 1ps

module fat_mac_lane (
    input  wire clk,
    input  wire [1:0] tag_in,
    input  wire signed [7:0] act_in,
    input  wire [7:0] mag_in,   // FIXED: Now 8 bits to perfectly match top module
    input  wire sign_in,
    output wire signed [15:0] final_product
);

    // 1. Reconstruct the raw 8-bit 2's complement weight safely
    wire signed [7:0] raw_weight = sign_in ? -$signed({1'b0, mag_in[6:0]}) : $signed({1'b0, mag_in[6:0]});

    reg signed [7:0] act_reg;
    reg signed [7:0] weight_reg;

    // 2. Operand Isolation: Mask the inputs based on the precision tag
    always @(posedge clk) begin
        case (tag_in)
            2'b00: begin // INT2 (Top 6 bits masked)
                act_reg    <= {{6{act_in[1]}}, act_in[1:0]};
                weight_reg <= {{6{raw_weight[1]}}, raw_weight[1:0]};
            end
            2'b01: begin // INT4 (Top 4 bits masked)
                act_reg    <= {{4{act_in[3]}}, act_in[3:0]};
                weight_reg <= {{4{raw_weight[3]}}, raw_weight[3:0]};
            end
            2'b10: begin // INT6 (Top 2 bits masked)
                act_reg    <= {{2{act_in[5]}}, act_in[5:0]};
                weight_reg <= {{2{raw_weight[5]}}, raw_weight[5:0]};
            end
            2'b11: begin // INT8 (Full precision)
                act_reg    <= act_in;
                weight_reg <= raw_weight;
            end
        endcase
    end

    // 3. A single 8x8 physical multiplier on the silicon
    assign final_product = act_reg * weight_reg;

endmodule