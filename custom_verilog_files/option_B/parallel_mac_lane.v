module mac_w2_a8 (
    input  wire signed [1:0]  wt_in,
    input  wire signed [7:0]  act_in,     // Activation is always INT8
    output wire signed [23:0] product_out // Standardized for the adder tree
);
    wire signed [9:0] raw_product;
    assign raw_product = $signed(wt_in) * $signed(act_in);
    
    // Sign-extend the 10-bit result to the 24-bit standard bus (MSB is bit 9)
    assign product_out = {{14{raw_product[9]}}, raw_product};

endmodule


module mac_w4_a8 (
    input  wire signed [3:0]  wt_in,
    input  wire signed [7:0]  act_in,     
    output wire signed [23:0] product_out 
);
    wire signed [11:0] raw_product;
    assign raw_product = $signed(wt_in) * $signed(act_in);
    
    // BUG FIXED: MSB is bit 11, not 9
    assign product_out = {{12{raw_product[11]}}, raw_product};

endmodule


module mac_w8_a8 (
    input  wire signed [7:0]  wt_in,
    input  wire signed [7:0]  act_in,     
    output wire signed [23:0] product_out 
);
    wire signed [15:0] raw_product;
    assign raw_product = $signed(wt_in) * $signed(act_in);
    
    // BUG FIXED: MSB is bit 15, not 9
    assign product_out = {{8{raw_product[15]}}, raw_product};

endmodule


module mac_w16_a8 (
    input  wire signed [15:0]  wt_in,
    input  wire signed [7:0]  act_in,     
    output wire signed [23:0] product_out 
);
    wire signed [23:0] raw_product;
    assign raw_product = $signed(wt_in) * $signed(act_in);
    
    // No sign extension needed, natively 24 bits
    assign product_out = raw_product;

endmodule