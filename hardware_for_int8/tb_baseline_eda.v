`timescale 1ns / 1ps

module tb_baseline_eda;

    parameter CHUNK_SIZE = 16;

    reg clk, reset, accumulate_en;
    reg [(CHUNK_SIZE * 8) - 1 : 0] activation_bus_in;
    reg [(CHUNK_SIZE * 8) - 1 : 0] weight_bus_in;
    reg [15:0] chunk_scale_int;
    reg [4:0]  chunk_shift;
    
    wire signed [31:0] final_scaled_out;

    // Instantiate the Baseline Synthesis Wrapper
    baseline_synth_wrapper #(
        .CHUNK_SIZE(CHUNK_SIZE)
    ) uut (
        .clk(clk),
        .reset(reset),
        .accumulate_en(accumulate_en),
        .activation_bus_in(activation_bus_in),
        .weight_bus_in(weight_bus_in),
        .chunk_scale_int(chunk_scale_int),
        .chunk_shift(chunk_shift),
        .final_scaled_out(final_scaled_out)
    );

    initial begin
        clk = 0;
        forever #5 clk = ~clk; 
    end

    // Dump baseline switching activity
    initial begin
        $dumpfile("baseline_power.vcd");
        $dumpvars(0, tb_baseline_eda);
    end

    integer file_w, file_a, file_s, r;
    integer chunk_idx = 0;

    initial begin
        file_w = $fopen("mem_weights_int8.hex", "r");
        file_a = $fopen("mem_activations_int8.hex", "r");
        file_s = $fopen("mem_scales.hex", "r");

        reset = 1; accumulate_en = 0;
        activation_bus_in = 0; weight_bus_in = 0;
        chunk_scale_int = 0; chunk_shift = 0;

        #20;
        reset = 0; accumulate_en = 1;

        $display("\n=========================================================================================");
        $display("   GENERATING BASELINE SILICON POWER VCD...");
        $display("=========================================================================================");

        r = $fscanf(file_w, "%h\n", weight_bus_in);
        
        while (r == 1) begin
            r = $fscanf(file_a, "%h\n", activation_bus_in);
            r = $fscanf(file_s, "%h %h\n", chunk_scale_int, chunk_shift);

            // Wait 10ns to align to clock, then 10ns to latch inputs
            #10; 
            #10; 

            chunk_idx = chunk_idx + 1;
            
            r = $fscanf(file_w, "%h\n", weight_bus_in);
        end

        $fclose(file_w); $fclose(file_a); $fclose(file_s);
        $display("Baseline VCD Generation Complete. Dumped to baseline_power.vcd");
        #20;
        $finish;
    end
endmodule