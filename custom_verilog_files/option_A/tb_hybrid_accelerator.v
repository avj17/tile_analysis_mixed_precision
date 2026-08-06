`timescale 1ns / 1ps
`include "top_hybrid_accelerator.v"

module tb_hybrid_accelerator();

    // 1. Signals
    reg          clk;
    reg          rst_n;
    reg          start_row;
    reg  [7:0]   num_tiles_in_row;
    
    reg  [273:0] sram_payload;
    reg  [127:0] activation_vector;
    reg  [15:0]  act_scale_factor;
    
    wire [15:0]  final_out_fp16;
    wire         valid_out;

    // 2. Instantiate the Device Under Test (DUT)
    top_hybrid_accelerator dut (
        .clk(clk),
        .rst_n(rst_n),
        .start_row(start_row),
        .num_tiles_in_row(num_tiles_in_row),
        .sram_payload(sram_payload),
        .activation_vector(activation_vector),
        .act_scale_factor(act_scale_factor),
        .final_out_fp16(final_out_fp16),
        .valid_out(valid_out)
    );

    // 3. Clock Generation (1 GHz -> 1ns period)
    always #0.5 clk = ~clk;

    // 4. Test Stimulus
    initial begin
        // Initialize Inputs
        clk = 0;
        rst_n = 0;
        start_row = 0;
        num_tiles_in_row = 8'd4; // 4 tiles = 1 row
        sram_payload = 274'd0;
        activation_vector = 128'd0;
        act_scale_factor = 16'h3C00; // Example FP16 value (1.0)
        
        // Assert Reset
        #5;
        rst_n = 1;
        #2;

        $display("--- STARTING ROW PROCESSING ---");
        
        // Cycle 1: Pulse start_row and feed Tile 1
        start_row = 1;
        // Mock payload: Tag=00 (INT2), Scale=1.0, Weights=Random small ints
        sram_payload = {2'b00, 16'h3C00, 256'h00010001000100010001000100010001}; 
        // Mock activations: 16x INT8 values (e.g., all 2s)
        activation_vector = {16{8'd2}}; 
        #1; 
        start_row = 0; // Turn off start pulse

        // Cycle 2: Feed Tile 2
        sram_payload = {2'b00, 16'h3C00, 256'h00020002000200020002000200020002};
        #1;

        // Cycle 3: Feed Tile 3
        sram_payload = {2'b00, 16'h3C00, 256'h00010001000100010001000100010001};
        #1;

        // Cycle 4: Feed Tile 4 (Last tile!)
        sram_payload = {2'b00, 16'h3C00, 256'h00030003000300030003000300030003};
        #1;

        // Idle pipeline, let the math flush through the stages
        sram_payload = 274'd0;
        
        // Wait for valid_out to pulse high
        wait(valid_out == 1'b1);
        $display("SUCCESS: valid_out triggered!");
        $display("Final FP16 Output: %h", final_out_fp16);
        
        #10;
        $finish;
    end

    // Monitor internal accumulator to watch the sum grow
    initial begin
        $monitor("Time: %0t | Tile Count: %d | Accumulator Sum: %d", $time, dut.tile_counter, dut.int32_sum);
    end

endmodule