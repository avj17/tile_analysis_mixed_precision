
module spatial_adder_tree(
    input  wire        [383:0] mac_products_flat, // Single flat vector from MAC array
    output wire signed [27:0]  tree_sum
);

    // 1. Unpack the flat vector into a 16-element array of signed wires
    wire signed [23:0] p [0:15];
    
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : unpack_array
            // Extract each 24-bit chunk and cast it to signed for the math
            assign p[i] = $signed(mac_products_flat[(i*24)+23 : (i*24)]);
        end
    endgenerate

    // 2. The Reduction Tree (Exactly as you designed it)
    
    // Level 1: 16 values -> 8 values (25-bit)
    wire signed [24:0] l1_0, l1_1, l1_2, l1_3, l1_4, l1_5, l1_6, l1_7;
    assign l1_0 = p[0]  + p[1];
    assign l1_1 = p[2]  + p[3];
    assign l1_2 = p[4]  + p[5];
    assign l1_3 = p[6]  + p[7];
    assign l1_4 = p[8]  + p[9];
    assign l1_5 = p[10] + p[11];
    assign l1_6 = p[12] + p[13];
    assign l1_7 = p[14] + p[15];

    // Level 2: 8 values -> 4 values (26-bit)
    wire signed [25:0] l2_0, l2_1, l2_2, l2_3;
    assign l2_0 = l1_0 + l1_1;
    assign l2_1 = l1_2 + l1_3;
    assign l2_2 = l1_4 + l1_5;
    assign l2_3 = l1_6 + l1_7;

    // Level 3: 4 values -> 2 values (27-bit)
    wire signed [26:0] l3_0, l3_1;
    assign l3_0 = l2_0 + l2_1;
    assign l3_1 = l2_2 + l2_3;

    // Level 4: 2 values -> Final Sum (28-bit)
    assign tree_sum = l3_0 + l3_1;

endmodule