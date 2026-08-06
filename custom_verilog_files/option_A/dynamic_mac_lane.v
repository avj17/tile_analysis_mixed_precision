module dynamic_mac_lane (
    input  wire signed [7:0]  act_in,      // Standard INT8 Activation
    input  wire signed [15:0] wt_in,       // Sign-extended Weight from Decoder
    output wire signed [23:0] product_out  // 8-bit * 16-bit = 24-bit product
);

    // The '$signed()' system task is crucial here. It forces the synthesis 
    // tool to generate a proper 2's complement multiplier instead of an 
    // unsigned multiplier, ensuring negative weights/activations compute correctly.
    
    assign product_out = $signed(act_in) * $signed(wt_in);

endmodule