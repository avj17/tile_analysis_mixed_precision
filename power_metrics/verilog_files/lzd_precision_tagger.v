`timescale 1ns / 1ps

module lzd_precision_tagger (
    input  wire signed [15:0] int16_in,
    output reg         [1:0]  tag_out
    // 2'b00 -> INT2  (Fits in 2 bits:  -2 to +1)
    // 2'b01 -> INT4  (Fits in 4 bits:  -8 to +7)
    // 2'b10 -> INT8  (Fits in 8 bits:  -128 to +127)
    // 2'b11 -> INT16 (Requires full precision)
);

    // Calculate magnitude (absolute value) for zero detection
    wire [14:0] mag = int16_in[15] ? (~int16_in[14:0] + 1'b1) : int16_in[14:0];

    always @(*) begin
        if (mag[14:1] == 14'd0) begin
            tag_out = 2'b00; // Value fits in INT2
        end 
        else if (mag[14:3] == 12'd0) begin
            tag_out = 2'b01; // Value fits in INT4
        end 
        else if (mag[14:7] == 8'd0) begin
            tag_out = 2'b10; // Value fits in INT8
        end 
        else begin
            tag_out = 2'b11; // Needs full INT16
        end
    end

endmodule