`timescale 1ns/1ps

module tb_sysarray_accuracy;
    parameter int ROWS = 8;
    parameter int COLS = 8;
    parameter int ACT_W = 8; // Permanently 8-bit unified hardware
    parameter int ACC_W = 32;

    reg clk, rst, ce, rd_phase;
    reg [1:0] mode;
    reg [ACT_W-1:0] a_in [0:ROWS-1];
    reg [ACT_W-1:0] b_in [0:COLS-1];
    reg a_new_data [0:ROWS-1];
    reg b_new_data [0:COLS-1];

    wire [ACC_W-1:0] c_out     [0:ROWS-1][0:COLS-1];
    wire             a_nd_wire [0:ROWS-1][0:COLS-1];
    wire             b_nd_wire [0:ROWS-1][0:COLS-1];

    // Instantiate Unit Under Test (UUT)
    sysarray #(.ROWS(ROWS), .COLS(COLS), .ACT_W(ACT_W), .ACC_W(ACC_W), .MAC_STAGES(3)) uut (
        .clk(clk), .rst(rst), .ce(ce), .mode(mode),
        .a_in(a_in), .b_in(b_in), .a_new_data(a_new_data), .b_new_data(b_new_data),
        .rd_phase(rd_phase), .c_out(c_out), .a_nd_wire(a_nd_wire), .b_nd_wire(b_nd_wire)
    );

    always #5 clk = ~clk;

    // Task to run one complete precision test case
    task run_precision_test(
        input string test_name,
        input [1:0] test_mode,
        input int bitwidth,
        input signed [7:0] mat_a [0:ROWS-1][0:COLS-1],
        input signed [7:0] mat_b [0:ROWS-1][0:COLS-1]
    );
        integer r, c, t;
        reg signed [7:0] a_scaled, b_scaled;
        int shift_amt;
        integer mismatch_count;
        signed [31:0] expected_val, actual_val;
        signed [31:0] golden_mat [0:ROWS-1][0:COLS-1];

        begin
            $display("\n==================================================");
            $display("STARTING TEST CASE: %s (Precision: %0d-bit)", test_name, bitwidth);
            $display("==================================================");

            mode = test_mode;
            
            // Determine hardwired right-shift amount based on bitwidth
            case (bitwidth)
                8: shift_amt = 0;
                6: shift_amt = 4;
                4: shift_amt = 8;
                2: shift_amt = 12;
                default: shift_amt = 0;
            endcase

            // Compute Software Golden Matrix Multiplication ($C = A \times B$)
            for (r = 0; r < ROWS; r = r + 1) begin
                for (c = 0; c < COLS; c = c + 1) begin
                    golden_mat[r][c] = 0;
                    for (t = 0; t < COLS; t = t + 1) begin
                        golden_mat[r][c] = golden_mat[r][c] + (mat_a[r][t] * mat_b[t][c]);
                    end
                end
            end

            // Reset sequence
            rst = 1; rd_phase = 0;
            for (r=0; r<ROWS; r=r+1) begin a_in[r] = 0; a_new_data[r] = 0; end
            for (c=0; c<COLS; c=c+1) begin b_in[c] = 0; b_new_data[c] = 0; end
            #20;
            rst = 0;
            @(posedge clk);

            // Feed Matrix A (West Inputs with row skew) and Matrix B (North Inputs with col skew)
            // Total cycles = ROWS + COLS + Pipeline Latency (~20 cycles is plenty)
            for (t = 0; t < 25; t = t + 1) begin
                @(posedge clk);
                for (r = 0; r < ROWS; r = r + 1) begin
                    if (t >= r && t < (r + COLS)) begin
                        // MSB Alignment: Shift left by (8 - bitwidth)
                        a_scaled = mat_a[r][t-r] <<< (8 - bitwidth);
                        a_in[r] = a_scaled;
                        a_new_data[r] = 1'b1;
                    end else begin
                        a_in[r] = 0;
                        a_new_data[r] = 1'b0;
                    end
                end

                for (c = 0; c < COLS; c = c + 1) begin
                    if (t >= c && t < (c + ROWS)) begin
                        b_scaled = mat_b[t-c][c] <<< (8 - bitwidth);
                        b_in[c] = b_scaled;
                        b_new_data[c] = 1'b1;
                    end else begin
                        b_in[c] = 0;
                        b_new_data[c] = 1'b0;
                    end
                end
            end

            // Wait for pipeline flush and ping-pong accumulation phase settle
            #50;
            rd_phase = 1'b0; // Read acc0
            #30;

            // Verify all 64 output elements
            mismatch_count = 0;
            $display("Verifying 8x8 Output Matrix for %0d-bit mode:", bitwidth);
            for (r = 0; r < ROWS; r = r + 1) begin
                $write("Row %0d: ", r);
                for (c = 0; c < COLS; c = c + 1) begin
                    // Apply arithmetic right shift to remove MSB alignment scaling factor
                    actual_val = $signed(c_out[r][c]) >>> shift_amt;
                    expected_val = golden_mat[r][c];

                    $write("%0d ", actual_val);

                    if (actual_val !== expected_val) begin
                        $display("\n[MISMATCH] PE[%0d,%0d]: Expected=%0d, Actual=%0d (Raw Accumulator=%0d)", 
                                 r, c, expected_val, actual_val, $signed(c_out[r][c]));
                        mismatch_count = mismatch_count + 1;
                    end
                end
                $write("\n");
            end

            if (mismatch_count == 0) begin
                $display("--> SUCCESS: All 64 outputs matched the golden model perfectly for %s!\n", test_name);
            end else begin
                $display("--> FAILURE: Found %0d mismatches in %s!\n", mismatch_count, test_name);
                $finish;
            end
        end
    endtask

    // Define test matrices for the 4 precision cases
    // Note: Values are bounded within valid ranges for each precision:
    // 8-bit: [-128 to 127], 6-bit: [-32 to 31], 4-bit: [-8 to 7], 2-bit: [-2 to 1]
    signed [7:0] mat_a_8 [0:7][0:7];
    signed [7:0] mat_b_8 [0:7][0:7];

    signed [7:0] mat_a_6 [0:7][0:7];
    signed [7:0] mat_b_6 [0:7][0:7];

    signed [7:0] mat_a_4 [0:7][0:7];
    signed [7:0] mat_b_4 [0:7][0:7];

    signed [7:0] mat_a_2 [0:7][0:7];
    signed [7:0] mat_b_2 [0:7][0:7];

    integer i, j;

    initial begin
        // Initialize Test Matrices with structured signed data
        // Case 1: 8-bit Mode (mode = 2'b11)
        for(i=0; i<8; i++) for(j=0; j<8; j++) begin
            mat_a_8[i][j] = (i - j);
            mat_b_8[i][j] = (i + j - 4);
        end

        // Case 2: 6-bit Mode (mode = 2'b10)
        for(i=0; i<8; i++) for(j=0; j<8; j++) begin
            mat_a_6[i][j] = (i + 1) % 15 - 7;
            mat_b_6[i][j] = (j + 1) % 11 - 5;
        end

        // Case 3: 4-bit Mode (mode = 2'b01)
        for(i=0; i<8; i++) for(j=0; j<8; j++) begin
            mat_a_4[i][j] = (i % 5) - 2;
            mat_b_4[i][j] = (j % 5) - 2;
        end

        // Case 4: 2-bit Mode (mode = 2'b00)
        for(i=0; i<8; i++) for(j=0; j<8; j++) begin
            mat_a_2[i][j] = (i % 3) - 1; // Range [-1 to 1]
            mat_b_2[i][j] = (j % 3) - 1; // Range [-1 to 1]
        end

        clk = 0;

        // Execute the 4 sequential accuracy test cases
        run_precision_test("8-Bit Mode Test", 2'b11, 8, mat_a_8, mat_b_8);
        run_precision_test("6-Bit Mode Test", 2'b10, 6, mat_a_6, mat_b_6);
        run_precision_test("4-Bit Mode Test", 2'b01, 4, mat_a_4, mat_b_4);
        run_precision_test("2-Bit Mode Test", 2'b00, 2, mat_a_2, mat_b_2);

        $display("==================================================");
        $display("ALL 4 PRECISION ACCURACY TESTS PASSED SUCCESSFULLY!");
        $display("==================================================");
        $finish;
    end

endmodule