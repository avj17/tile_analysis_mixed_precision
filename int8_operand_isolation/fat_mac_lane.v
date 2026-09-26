`timescale 1ns / 1ps

module fat_mac_lane (
    input  wire clk,
    input  wire [1:0] tag_in,
    input  wire signed [7:0] act_in,
    input  wire [7:0] mag_in,   
    input  wire sign_in,
    output wire signed [15:0] final_product
);

    // Reconstruct standard 2's complement weight
    wire signed [7:0] raw_weight = sign_in ? -$signed({1'b0, mag_in[6:0]}) : $signed({1'b0, mag_in[6:0]});

    reg signed [7:0] act_reg;
    reg signed [7:0] weight_reg;
    

    always @(posedge clk) begin
        // Activation remains full precision
        act_reg <= act_in;

        // Masking logic corrected to account for Magnitude + 1 Sign Bit
        case (tag_in)
            // Tag 00: Mag fits in 2 bits -> Total 3 bits. True sign is at index 2.
            2'b00: weight_reg <= {{5{raw_weight[2]}}, raw_weight[2:0]};
            
            // Tag 01: Mag fits in 4 bits -> Total 5 bits. True sign is at index 4.
            2'b01: weight_reg <= {{3{raw_weight[4]}}, raw_weight[4:0]};
            
            // Tag 10: Mag fits in 6 bits -> Total 7 bits. True sign is at index 6.
            2'b10: weight_reg <= {{1{raw_weight[6]}}, raw_weight[6:0]};
            
            // Tag 11: Mag requires 7+ bits -> Total 8 bits.
            2'b11: weight_reg <= raw_weight;
        endcase
    end

    // Multiplication
    assign final_product = act_reg * weight_reg;

endmodule