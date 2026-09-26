`timescale 1ns / 1ps

module tb_accelerator_massive;

    parameter CHUNK_SIZE = 16;

    reg clk, reset, accumulate_en;
    reg [(CHUNK_SIZE * 8) - 1 : 0] activation_bus_in;
    reg [(CHUNK_SIZE * 8) - 1 : 0] weight_bus_in;
    reg [15:0] chunk_scale_int;
    reg [4:0]  chunk_shift;
    
    wire signed [31:0] final_scaled_out;

    // Instantiate the Synthesis Wrapper, not the core directly
    synth_wrapper #(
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

    // VCD Power Dump Configuration
    initial begin
        $dumpfile("accelerator_power.vcd");
        // Dump the entire testbench hierarchy to capture all internal switching
        $dumpvars(0, tb_accelerator_massive);
    end

    integer file_w, file_a, file_s, r;
    integer chunk_idx = 0;
    
    integer int2_ops = 0, int4_ops = 0, int6_ops = 0, int8_ops = 0, total_ops = 0;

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
        $display("   GENERATING ACCELERATOR SILICON POWER VCD...");
        $display("=========================================================================================");

        r = $fscanf(file_w, "%h\n", weight_bus_in);
        
        while (r == 1) begin
            r = $fscanf(file_a, "%h\n", activation_bus_in);
            r = $fscanf(file_s, "%h %h\n", chunk_scale_int, chunk_shift);

            // 1ns delay for combinational tags to evaluate
            #1; 

            // Track power tags through the wrapper hierarchy
            if (uut.core_inst.lane_array[0].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[0].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[0].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[0].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[1].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[1].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[1].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[1].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[2].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[2].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[2].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[2].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[3].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[3].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[3].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[3].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[4].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[4].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[4].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[4].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[5].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[5].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[5].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[5].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[6].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[6].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[6].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[6].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[7].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[7].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[7].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[7].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[8].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[8].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[8].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[8].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[9].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[9].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[9].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[9].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[10].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[10].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[10].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[10].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[11].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[11].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[11].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[11].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[12].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[12].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[12].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[12].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[13].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[13].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[13].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[13].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[14].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[14].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[14].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[14].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.core_inst.lane_array[15].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.core_inst.lane_array[15].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.core_inst.lane_array[15].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.core_inst.lane_array[15].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            total_ops = total_ops + 16;

            // 9ns delay to complete the first 10ns clock cycle (1 + 9 = 10)
            #9; 
            
            // 10ns delay for the second clock cycle
            // EXACTLY 20ns TOTAL DELAY PER CYCLE
            #10; 
            
            chunk_idx = chunk_idx + 1;
            
            r = $fscanf(file_w, "%h\n", weight_bus_in);
        end

        $fclose(file_w); $fclose(file_a); $fclose(file_s);
        $display("VCD Generation Complete. Dumped to accelerator_power.vcd");
        #20;
        $finish;
    end
endmodule