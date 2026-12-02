`timescale 1ns / 1ps

module fat_mac_lane (
    input  wire               clk,
    input  wire signed [7:0]  act_in,     // Signed 8-bit activation
    input  wire [7:0]         mag_in,     // Unsigned weight magnitude
    input  wire               sign_in,    // Weight sign bit
    input  wire [1:0]         tag_in,     // Routing tag from extractor
    
    output wire signed [15:0] final_product 
);

    // ====================================================================
    // 1. EXPLICIT ENABLES (The Clock Gating Signals)
    // ====================================================================
    wire en_2 = (tag_in == 2'b00);
    wire en_4 = (tag_in == 2'b01);
    wire en_6 = (tag_in == 2'b10);
    wire en_8 = (tag_in == 2'b11);

    // ====================================================================
    // 2. SHARED PIPELINE REGISTERS 
    // ====================================================================
    reg       sign_reg;
    reg [1:0] tag_reg;

    always @(posedge clk) begin
        sign_reg <= sign_in;
        tag_reg  <= tag_in;
    end

    // ====================================================================
    // 3. EXPLICIT CLOCK-ENABLED FLIP-FLOPS (The Freeze Logic)
    // ====================================================================
    
    // Widened to fit the full unsigned bit capacity: 2, 4, 6, and 8 bits.
    reg [1:0] mag_2; reg signed [7:0] act_2;
    reg [3:0] mag_4; reg signed [7:0] act_4;
    reg [5:0] mag_6; reg signed [7:0] act_6;
    reg [7:0] mag_8; reg signed [7:0] act_8;

    always @(posedge clk) begin
        if (en_2) begin
            mag_2 <= mag_in[1:0];
            act_2 <= act_in;
        end
    end

    always @(posedge clk) begin
        if (en_4) begin
            mag_4 <= mag_in[3:0];
            act_4 <= act_in;
        end
    end

    always @(posedge clk) begin
        if (en_6) begin
            mag_6 <= mag_in[5:0];
            act_6 <= act_in;
        end
    end

    always @(posedge clk) begin
        if (en_8) begin
            mag_8 <= mag_in[7:0]; 
            act_8 <= act_in;
        end
    end

    // ====================================================================
    // 4. THE MULTIPLIERS (ALUs)
    // ====================================================================
    // Padding with 1'b0 forces unsigned magnitude into signed multiplication
    wire signed [15:0] prod_2 = $signed({1'b0, mag_2}) * act_2; 
    wire signed [15:0] prod_4 = $signed({1'b0, mag_4}) * act_4; 
    wire signed [15:0] prod_6 = $signed({1'b0, mag_6}) * act_6; 
    wire signed [15:0] prod_8 = $signed({1'b0, mag_8}) * act_8; 

    // ====================================================================
    // 5. OUTPUT MUX & SIGN RESTORATION
    // ====================================================================
    reg signed [15:0] selected_prod;

    always @(*) begin
        case (tag_reg)
            2'b00: selected_prod = prod_2;
            2'b01: selected_prod = prod_4;
            2'b10: selected_prod = prod_6;
            2'b11: selected_prod = prod_8;
        endcase
    end

    assign final_product = sign_reg ? (~selected_prod + 1'b1) : selected_prod;

endmodule