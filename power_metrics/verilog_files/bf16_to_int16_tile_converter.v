`timescale 1ns / 1ps

module bf16_to_int16_tile_converter (
    input  wire [255:0] bf16_tile_in,        // 16x 16-bit BF16 weights
    output wire [255:0] int16_tile_out,      // 16x 16-bit Signed Integers
    output wire [7:0]   shared_exponent_out  // The max exponent for the tile
);

    // 1. Unpack the BF16 bus into arrays
    wire        sign [0:15];
    wire [7:0]  exp  [0:15];
    wire [7:0]  man  [0:15]; 

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : unpack
            assign sign[i] = bf16_tile_in[(i*16) + 15];
            
            // FIXED: Using the +: operator
            assign exp[i]  = bf16_tile_in[(i*16) + 7 +: 8];
            assign man[i]  = (exp[i] == 8'd0) ? 8'd0 : {1'b1, bf16_tile_in[(i*16) +: 7]};
        end
    endgenerate

    // 2. Find the Maximum Exponent (Block Floating Point Scale)
    wire [7:0] max_l1 [0:7];
    wire [7:0] max_l2 [0:3];
    wire [7:0] max_l3 [0:1];
    wire [7:0] max_exp;

    assign max_l1[0] = (exp[0] > exp[1]) ? exp[0] : exp[1];
    assign max_l1[1] = (exp[2] > exp[3]) ? exp[2] : exp[3];
    assign max_l1[2] = (exp[4] > exp[5]) ? exp[4] : exp[5];
    assign max_l1[3] = (exp[6] > exp[7]) ? exp[6] : exp[7];
    assign max_l1[4] = (exp[8] > exp[9]) ? exp[8] : exp[9];
    assign max_l1[5] = (exp[10] > exp[11]) ? exp[10] : exp[11];
    assign max_l1[6] = (exp[12] > exp[13]) ? exp[12] : exp[13];
    assign max_l1[7] = (exp[14] > exp[15]) ? exp[14] : exp[15];

    assign max_l2[0] = (max_l1[0] > max_l1[1]) ? max_l1[0] : max_l1[1];
    assign max_l2[1] = (max_l1[2] > max_l1[3]) ? max_l1[2] : max_l1[3];
    assign max_l2[2] = (max_l1[4] > max_l1[5]) ? max_l1[4] : max_l1[5];
    assign max_l2[3] = (max_l1[6] > max_l1[7]) ? max_l1[6] : max_l1[7];

    assign max_l3[0] = (max_l2[0] > max_l2[1]) ? max_l2[0] : max_l2[1];
    assign max_l3[1] = (max_l2[2] > max_l2[3]) ? max_l2[2] : max_l2[3];

    assign max_exp = (max_l3[0] > max_l3[1]) ? max_l3[0] : max_l3[1];
    assign shared_exponent_out = max_exp;

    // 3. Align the Mantissas and convert to INT16
    generate
        for (i = 0; i < 16; i = i + 1) begin : align_and_pack
            wire [7:0] shift_amount = max_exp - exp[i];
            wire [14:0] aligned_mag = {man[i], 7'd0} >> shift_amount;
            wire [15:0] int16_val = sign[i] ? (~{1'b0, aligned_mag} + 1'b1) : {1'b0, aligned_mag};
            
            // FIXED: Using the +: operator
            assign int16_tile_out[(i*16) +: 16] = int16_val;
        end
    endgenerate

endmodule