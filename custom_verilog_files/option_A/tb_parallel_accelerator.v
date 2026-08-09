`timescale 1ns / 1ps
`include "top_parallel_accelerator.v"


module tb_top_parallel_accelerator();

    // Inputs
    reg          clk;
    reg          rst_n;
    reg          clear_acc;
    reg          enable_dequant;
    
    reg  [255:0] sram_wt_data;
    reg  [1:0]   tag_in;
    reg  [15:0]  wt_scale_in;
    
    reg  [127:0] act_bus_in;
    reg  [15:0]  act_scale_in;

    // Outputs
    wire [15:0]  final_out_fp16;
    wire         valid_out;

    // Instantiate the Top Module
    top_parallel_accelerator uut (
        .clk              (clk),
        .rst_n            (rst_n),
        .clear_acc        (clear_acc),
        .enable_dequant   (enable_dequant),
        .sram_wt_data     (sram_wt_data),
        .tag_in           (tag_in),
        .wt_scale_in      (wt_scale_in),
        .act_bus_in       (act_bus_in),
        .act_scale_in     (act_scale_in),
        .final_out_fp16   (final_out_fp16),
        .valid_out        (valid_out)
    );

    // Clock generation (100MHz)
    initial begin
        clk = 0;
        forever #5 clk = ~clk; 
    end

    // Stimulus
    initial begin
        // 1. Assert Resets & Initialize
        rst_n          = 0;
        clear_acc      = 0;
        enable_dequant = 0;
        sram_wt_data   = 256'd0;
        tag_in         = 2'b00;
        wt_scale_in    = 16'd0;
        act_bus_in     = 128'd0;
        act_scale_in   = 16'd0;
        
        #20;
        rst_n = 1;
        #10;

        $display("=== STARTING DATAPATH SIMULATION ===");

        // ==============================================================
        // CYCLE 1: TILE 1 (INT8 Math)
        // Weight = 1, Act = 2. 
        // Expected Tile Dot Product: 16 * (1 * 2) = 32
        // ==============================================================
        $display("\nTime: %0t | Injecting Tile 1 (INT8)", $time);
        tag_in         = 2'b10;                     // INT8 Tag
        sram_wt_data   = {128'd0, {16{8'h01}}};     // Sixteen +1s
        act_bus_in     = {16{8'h02}};               // Sixteen +2s
        clear_acc      = 1'b1;                      // Clear accumulator for new row
        
        // Wait 1 cycle for router and activation sync registers to flip
        #10;
        clear_acc = 1'b0; // Turn off clear so next cycle accumulates

        // ==============================================================
        // CYCLE 2: TILE 2 (INT4 Math)
        // Weight = 2, Act = 3. 
        // Expected Tile Dot Product: 16 * (2 * 3) = 96
        // Expected Accumulator : 32 (prev) + 96 = 128
        // ==============================================================
        $display("Time: %0t | Injecting Tile 2 (INT4)", $time);
        tag_in         = 2'b01;                     // INT4 Tag
        sram_wt_data   = {192'd0, {16{4'h2}}};      // Sixteen +2s
        act_bus_in     = {16{8'h03}};               // Sixteen +3s
        
        #10;
        
        // ==============================================================
        // CYCLE 3: ROW COMPLETE -> FIRE DEQUANTIZATION
        // ==============================================================
        $display("Time: %0t | Firing FP16 Dequantization", $time);
        sram_wt_data   = 256'd0; // Stop feeding data
        act_bus_in     = 128'd0;
        
        // We pulse enable_dequant. We also supply dummy FP16 scales (e.g., 3C00 is 1.0 in FP16)
        enable_dequant = 1'b1;
        wt_scale_in    = 16'h3C00;
        act_scale_in   = 16'h3C00;
        
        #10;
        enable_dequant = 1'b0;

        // Wait a few cycles to let the dummy IP blocks process
        #30;

        $display("\n=== SIMULATION COMPLETE ===");
        $finish;
    end
    
    // Continuous Monitor to watch the signals propagate
    initial begin
        $monitor("Time: %0t | Router Tag: %b | Tree Sum: %0d | Accumulator: %0d | Dequant Valid: %b | Final FP16: %h", 
                 $time, uut.tag_out, uut.tree_sum, uut.final_mac_out, valid_out, final_out_fp16);
    end

endmodule