`timescale 1ns / 1ps

module int8_core_extractor (
    input  wire [7:0] weight_in,    // Raw 8-bit signed INT8 weight
    output wire       sign_out,     // Extracted sign bit
    output wire [7:0] mag_out,      // Absolute unsigned magnitude
    output wire [1:0] tag_out       // 2-bit routing tag
);

    // ====================================================================
    // 1. SIGN EXTRACTION & MAGNITUDE CONVERSION
    // ====================================================================
    // Extract the MSB as the sign bit (1 = negative, 0 = positive)
    assign sign_out = weight_in[7];

    // Convert 2's complement negative to absolute positive magnitude.
    assign mag_out = sign_out ? (~weight_in + 1'b1) : weight_in;

    // ====================================================================
    // 2. NOR-GATE THRESHOLD DETECTION (The "Radar")
    // ====================================================================
    // We use reduction NOR (~|) to check if the upper bits are all zeros.
    
    // INT2 ALU handles 2 magnitude bits (0 to 3). Check if bits [7:2] are 0.
    wire fits_int2 = ~|(mag_out[7:2]);

    // INT4 ALU handles 4 magnitude bits (0 to 15). Check if bits [7:4] are 0.
    wire fits_int4 = ~|(mag_out[7:4]);

    // INT6 ALU handles 6 magnitude bits (0 to 63). Check if bits [7:6] are 0.
    wire fits_int6 = ~|(mag_out[7:6]);

    // ====================================================================
    // 3. PRIORITY ENCODER (Tag Generation)
    // ====================================================================
    // Evaluates from smallest to largest to guarantee maximum power savings.
    assign tag_out = fits_int2 ? 2'b00 :  // Route to INT2 MAC
                     fits_int4 ? 2'b01 :  // Route to INT4 MAC
                     fits_int6 ? 2'b10 :  // Route to INT6 MAC
                                 2'b11 ;  // Route to INT8 MAC

endmodule