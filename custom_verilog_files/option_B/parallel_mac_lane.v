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




module parallel_mac_lane (
    input  wire [1:0]         tag_in,
    input  wire signed [15:0] wt_in,       // 16-bit slice from the router
    input  wire signed [7:0]  act_in,      // Standard INT8 activation
    output reg  signed [23:0] product_out  // Sent to the adder tree
);

    // ==========================================
    // 1. BOOLEAN LOGIC (The Router / Decoder)
    // ==========================================
    wire en_int2  = (tag_in == 2'b00);
    wire en_int4  = (tag_in == 2'b01);
    wire en_int8  = (tag_in == 2'b10);
    wire en_int16 = (tag_in == 2'b11);

    // ==========================================
    // 2. OPERAND ISOLATION (Power Saving)
    // ==========================================
    // If the block is not enabled, we force its inputs to 0.
    // This stops the transistors inside from toggling, killing dynamic power.
    
    wire signed [1:0]  wt_to_2  = en_int2  ? wt_in[1:0]   : 2'sd0;
    wire signed [7:0]  act_to_2 = en_int2  ? act_in       : 8'sd0;

    wire signed [3:0]  wt_to_4  = en_int4  ? wt_in[3:0]   : 4'sd0;
    wire signed [7:0]  act_to_4 = en_int4  ? act_in       : 8'sd0;

    wire signed [7:0]  wt_to_8  = en_int8  ? wt_in[7:0]   : 8'sd0;
    wire signed [7:0]  act_to_8 = en_int8  ? act_in       : 8'sd0;

    wire signed [15:0] wt_to_16 = en_int16 ? wt_in        : 16'sd0;
    wire signed [7:0]  act_to_16= en_int16 ? act_in       : 8'sd0;

    // ==========================================
    // 3. PHYSICAL MULTIPLIERS (Instantiations)
    // ==========================================
    wire signed [23:0] prod_2, prod_4, prod_8, prod_16;

    mac_w2_a8 u_mac2 (
        .wt_in(wt_to_2),
        .act_in(act_to_2),
        .product_out(prod_2)
    );

    mac_w4_a8 u_mac4 (
        .wt_in(wt_to_4),
        .act_in(act_to_4),
        .product_out(prod_4)
    );

    mac_w8_a8 u_mac8 (
        .wt_in(wt_to_8),
        .act_in(act_to_8),
        .product_out(prod_8)
    );

    mac_w16_a8 u_mac16 (
        .wt_in(wt_to_16),
        .act_in(act_to_16),
        .product_out(prod_16)
    );

    // ==========================================
    // 4. OUTPUT MULTIPLEXER
    // ==========================================
    // Select the correct mathematical product based on the tag
    always @(*) begin
        case (tag_in)
            2'b00: product_out = prod_2;
            2'b01: product_out = prod_4;
            2'b10: product_out = prod_8;
            2'b11: product_out = prod_16;
            default: product_out = 24'sd0;
        endcase
    end

endmodule