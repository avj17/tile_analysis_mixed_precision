`timescale 1ns / 1ps

module fp32_adder_ip (
    input  wire [31:0] a,
    input  wire [31:0] b,
    output reg  [31:0] sum
);

    reg sign_a, sign_b, sign_s;
    reg [7:0] exp_a, exp_b, exp_s;
    reg [23:0] man_a, man_b; 
    reg [24:0] man_sum;
    reg [7:0] exp_diff;
    reg [23:0] man_b_shifted, man_a_shifted;
    
    always @(*) begin
        if (a == 32'd0) begin
            sum = b;
        end else if (b == 32'd0) begin
            sum = a;
        end else begin
            // 1. Unpack
            sign_a = a[31];
            sign_b = b[31];
            exp_a  = a[30:23];
            exp_b  = b[30:23];
            man_a  = {1'b1, a[22:0]}; // Restore hidden 1
            man_b  = {1'b1, b[22:0]};

            // 2. Align Exponents
            if (exp_a > exp_b) begin
                exp_s = exp_a;
                exp_diff = exp_a - exp_b;
                man_b_shifted = man_b >> exp_diff;
                man_a_shifted = man_a;
            end else begin
                exp_s = exp_b;
                exp_diff = exp_b - exp_a;
                man_a_shifted = man_a >> exp_diff;
                man_b_shifted = man_b;
            end

            // 3. Add or Subtract Mantissas
            if (sign_a == sign_b) begin
                man_sum = man_a_shifted + man_b_shifted;
                sign_s = sign_a;
            end else begin
                if (man_a_shifted > man_b_shifted) begin
                    man_sum = man_a_shifted - man_b_shifted;
                    sign_s = sign_a;
                end else begin
                    man_sum = man_b_shifted - man_a_shifted;
                    sign_s = sign_b;
                end
            end

            // 4. Normalize
            if (man_sum[24]) begin // Overflow carry
                man_sum = man_sum >> 1;
                exp_s = exp_s + 1;
            end else begin
                // Shift left until leading 1 is at bit 23
                // (Using a simple loop for behavioral simulation)
                while ((man_sum[23] == 0) && (exp_s > 0) && (man_sum != 0)) begin
                    man_sum = man_sum << 1;
                    exp_s = exp_s - 1;
                end
            end

            // 5. Pack Output
            if (man_sum == 0) sum = 32'd0;
            else sum = {sign_s, exp_s, man_sum[22:0]};
        end
    end

endmodule