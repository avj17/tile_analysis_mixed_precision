`timescale 1ns / 1ps

module tb_accelerator;

    // Inputs
    reg clk;
    reg [255:0] bf16_weight_tile_in;
    reg [127:0] int8_act_tile_in;

    // Outputs
    wire [383:0] parallel_products_out;
    wire [7:0]   shared_exponent_out;

    // Instantiate the Top Module
    accelerator_top uut (
        .bf16_weight_tile_in(bf16_weight_tile_in),
        .int8_act_tile_in(int8_act_tile_in),
        .parallel_products_out(parallel_products_out),
        .shared_exponent_out(shared_exponent_out)
    );

    // Memory arrays to hold the Hex data from PyTorch
    reg [15:0] weight_mem [0:99999];
    reg [15:0] act_mem    [0:99999];

    integer i;

    // Clock generation (e.g., 500 MHz -> 2ns period)
    initial begin
        clk = 0;
        forever #1 clk = ~clk;
    end

    initial begin
        // 1. Initialize VCD file for Vector-Driven Power Analysis
        $dumpfile("accelerator_power.vcd");
        // Dump all variables in the testbench and 5 levels deep into the hierarchy
        $dumpvars(5, tb_accelerator);

        // 2. Load the Hex files
        $readmemh("real_weights_bf16.hex", weight_mem);
        $readmemh("real_activations_bf16.hex", act_mem);

        $display("Starting On-the-Fly LZD Power Simulation...");

        // 3. Feed the pipeline tile-by-tile
        // We push 16,000 MAC operations (1000 tiles), which is plenty for a highly accurate power average
        for (i = 0; i < 16000; i = i + 16) begin
            @(posedge clk);
            
            // Pack 16 individual 16-bit weights into the 256-bit bus
            bf16_weight_tile_in = {
                weight_mem[i+15], weight_mem[i+14], weight_mem[i+13], weight_mem[i+12],
                weight_mem[i+11], weight_mem[i+10], weight_mem[i+9],  weight_mem[i+8],
                weight_mem[i+7],  weight_mem[i+6],  weight_mem[i+5],  weight_mem[i+4],
                weight_mem[i+3],  weight_mem[i+2],  weight_mem[i+1],  weight_mem[i]
            };

            // Pack 16 activations. 
            // Since our hardware uses fixed 8-bit activations (W-Dynamic / A8), we extract the lower 8 bits 
            // (the highly active mantissa bits) from the BF16 hex to ensure highly realistic CMOS toggling.
            int8_act_tile_in = {
                act_mem[i+15][7:0], act_mem[i+14][7:0], act_mem[i+13][7:0], act_mem[i+12][7:0],
                act_mem[i+11][7:0], act_mem[i+10][7:0], act_mem[i+9][7:0],  act_mem[i+8][7:0],
                act_mem[i+7][7:0],  act_mem[i+6][7:0],  act_mem[i+5][7:0],  act_mem[i+4][7:0],
                act_mem[i+3][7:0],  act_mem[i+2][7:0],  act_mem[i+1][7:0],  act_mem[i][7:0]
            };
        end

        // 4. Finish simulation
        #10;
        $display("Simulation Complete. VCD file generated successfully.");
        $finish;
    end

endmodule