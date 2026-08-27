`timescale 1ns / 1ps

module spatial_adder_tree (
    // 16 MAC outputs (24 bits each) flattened into a 384-bit bus
    input  wire [383:0] mac_results_flat,
    
    // Final registered 28-bit spatial sum 
    output reg signed [27:0] tile_sum_out
);

    // 1. Unpack the flat bus into an array of signed 24-bit wires
    wire signed [23:0] mac_out [0:15];
    
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : unpack
            // $signed() forces Verilog to treat the extracted slice as a negative/positive integer
            assign mac_out[i] = $signed(mac_results_flat[(i*24) +: 24]);
        end
    endgenerate

    // 2. Stage 1: Add 16 inputs -> 8 results (Verilog auto-extends to 25 bits)
    wire signed [24:0] stage1 [0:7];
    assign stage1[0] = mac_out[0]  + mac_out[1];
    assign stage1[1] = mac_out[2]  + mac_out[3];
    assign stage1[2] = mac_out[4]  + mac_out[5];
    assign stage1[3] = mac_out[6]  + mac_out[7];
    assign stage1[4] = mac_out[8]  + mac_out[9];
    assign stage1[5] = mac_out[10] + mac_out[11];
    assign stage1[6] = mac_out[12] + mac_out[13];
    assign stage1[7] = mac_out[14] + mac_out[15];

    // 3. Stage 2: Add 8 inputs -> 4 results (Auto-extends to 26 bits)
    wire signed [26:0] stage2 [0:3];
    assign stage2[0] = stage1[0] + stage1[1];
    assign stage2[1] = stage1[2] + stage1[3];
    assign stage2[2] = stage1[4] + stage1[5];
    assign stage2[3] = stage1[6] + stage1[7];

    // 4. Stage 3: Add 4 inputs -> 2 results (Auto-extends to 27 bits)
    wire signed [26:0] stage3 [0:1];
    assign stage3[0] = stage2[0] + stage2[1];
    assign stage3[1] = stage2[2] + stage2[3];

    // 5. Stage 4: Final Combinational Addition (Auto-extends to 28 bits)
    wire signed [27:0] final_combinational_sum;
    always@(*) begin
        tile_sum_out = stage3[0]+stage3[1];
    end
   

endmodule