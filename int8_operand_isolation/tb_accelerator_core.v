`timescale 1ns / 1ps

module tb_accelerator_massive;

    parameter CHUNK_SIZE = 16;

    reg clk, reset, accumulate_en;
    reg [(CHUNK_SIZE * 8) - 1 : 0] activation_bus_in;
    reg [(CHUNK_SIZE * 8) - 1 : 0] weight_bus_in;
    reg [15:0] chunk_scale_int;
    reg [4:0]  chunk_shift;
    
    wire signed [31:0] final_scaled_out;

    accelerator_top #(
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
        $display("   INITIATING MASSIVE SILICON TORTURE TEST...");
        $display("=========================================================================================");

        r = $fscanf(file_w, "%h\n", weight_bus_in);
        
        while (r == 1) begin
            r = $fscanf(file_a, "%h\n", activation_bus_in);
            r = $fscanf(file_s, "%h %h\n", chunk_scale_int, chunk_shift);

            #1; // Wait for combinational logic to settle the tags

            if (uut.lane_array[0].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[0].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[0].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[0].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[1].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[1].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[1].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[1].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[2].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[2].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[2].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[2].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[3].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[3].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[3].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[3].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[4].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[4].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[4].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[4].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[5].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[5].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[5].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[5].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[6].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[6].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[6].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[6].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[7].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[7].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[7].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[7].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[8].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[8].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[8].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[8].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[9].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[9].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[9].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[9].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[10].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[10].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[10].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[10].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[11].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[11].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[11].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[11].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[12].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[12].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[12].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[12].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[13].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[13].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[13].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[13].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[14].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[14].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[14].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[14].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            if (uut.lane_array[15].extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; else if (uut.lane_array[15].extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; else if (uut.lane_array[15].extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; else if (uut.lane_array[15].extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            total_ops = total_ops + 16;

            #9; 
            #10;
            #1; 
            
            if (chunk_idx == 0) begin
                $display("\n=========================================================================================");
                $display("   CYCLE-ACCURATE SILICON MICROSCOPE: CHUNK 0");
                $display("   Scale Int: %0d | Shift: %0d", chunk_scale_int, chunk_shift);
                $display("=========================================================================================");
                
                // Printing the Raw Input VS Masked Register
                $display("Lane [ 0] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[0].extractor_inst.tag_out, uut.lane_array[0].extractor_inst.weight_in, $signed(uut.lane_array[0].extractor_inst.weight_in), uut.lane_array[0].mac_lane_inst.weight_reg, $signed(uut.lane_array[0].mac_lane_inst.weight_reg), uut.lane_array[0].mac_lane_inst.act_in, $signed(uut.lane_array[0].mac_lane_inst.act_in), uut.lane_array[0].mac_lane_inst.act_reg, $signed(uut.lane_array[0].mac_lane_inst.act_reg), $signed(uut.lane_array[0].mac_lane_inst.final_product));
                $display("Lane [ 1] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[1].extractor_inst.tag_out, uut.lane_array[1].extractor_inst.weight_in, $signed(uut.lane_array[1].extractor_inst.weight_in), uut.lane_array[1].mac_lane_inst.weight_reg, $signed(uut.lane_array[1].mac_lane_inst.weight_reg), uut.lane_array[1].mac_lane_inst.act_in, $signed(uut.lane_array[1].mac_lane_inst.act_in), uut.lane_array[1].mac_lane_inst.act_reg, $signed(uut.lane_array[1].mac_lane_inst.act_reg), $signed(uut.lane_array[1].mac_lane_inst.final_product));
                $display("Lane [ 2] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[2].extractor_inst.tag_out, uut.lane_array[2].extractor_inst.weight_in, $signed(uut.lane_array[2].extractor_inst.weight_in), uut.lane_array[2].mac_lane_inst.weight_reg, $signed(uut.lane_array[2].mac_lane_inst.weight_reg), uut.lane_array[2].mac_lane_inst.act_in, $signed(uut.lane_array[2].mac_lane_inst.act_in), uut.lane_array[2].mac_lane_inst.act_reg, $signed(uut.lane_array[2].mac_lane_inst.act_reg), $signed(uut.lane_array[2].mac_lane_inst.final_product));
                $display("Lane [ 3] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[3].extractor_inst.tag_out, uut.lane_array[3].extractor_inst.weight_in, $signed(uut.lane_array[3].extractor_inst.weight_in), uut.lane_array[3].mac_lane_inst.weight_reg, $signed(uut.lane_array[3].mac_lane_inst.weight_reg), uut.lane_array[3].mac_lane_inst.act_in, $signed(uut.lane_array[3].mac_lane_inst.act_in), uut.lane_array[3].mac_lane_inst.act_reg, $signed(uut.lane_array[3].mac_lane_inst.act_reg), $signed(uut.lane_array[3].mac_lane_inst.final_product));
                $display("Lane [ 4] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[4].extractor_inst.tag_out, uut.lane_array[4].extractor_inst.weight_in, $signed(uut.lane_array[4].extractor_inst.weight_in), uut.lane_array[4].mac_lane_inst.weight_reg, $signed(uut.lane_array[4].mac_lane_inst.weight_reg), uut.lane_array[4].mac_lane_inst.act_in, $signed(uut.lane_array[4].mac_lane_inst.act_in), uut.lane_array[4].mac_lane_inst.act_reg, $signed(uut.lane_array[4].mac_lane_inst.act_reg), $signed(uut.lane_array[4].mac_lane_inst.final_product));
                $display("Lane [ 5] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[5].extractor_inst.tag_out, uut.lane_array[5].extractor_inst.weight_in, $signed(uut.lane_array[5].extractor_inst.weight_in), uut.lane_array[5].mac_lane_inst.weight_reg, $signed(uut.lane_array[5].mac_lane_inst.weight_reg), uut.lane_array[5].mac_lane_inst.act_in, $signed(uut.lane_array[5].mac_lane_inst.act_in), uut.lane_array[5].mac_lane_inst.act_reg, $signed(uut.lane_array[5].mac_lane_inst.act_reg), $signed(uut.lane_array[5].mac_lane_inst.final_product));
                $display("Lane [ 6] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[6].extractor_inst.tag_out, uut.lane_array[6].extractor_inst.weight_in, $signed(uut.lane_array[6].extractor_inst.weight_in), uut.lane_array[6].mac_lane_inst.weight_reg, $signed(uut.lane_array[6].mac_lane_inst.weight_reg), uut.lane_array[6].mac_lane_inst.act_in, $signed(uut.lane_array[6].mac_lane_inst.act_in), uut.lane_array[6].mac_lane_inst.act_reg, $signed(uut.lane_array[6].mac_lane_inst.act_reg), $signed(uut.lane_array[6].mac_lane_inst.final_product));
                $display("Lane [ 7] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[7].extractor_inst.tag_out, uut.lane_array[7].extractor_inst.weight_in, $signed(uut.lane_array[7].extractor_inst.weight_in), uut.lane_array[7].mac_lane_inst.weight_reg, $signed(uut.lane_array[7].mac_lane_inst.weight_reg), uut.lane_array[7].mac_lane_inst.act_in, $signed(uut.lane_array[7].mac_lane_inst.act_in), uut.lane_array[7].mac_lane_inst.act_reg, $signed(uut.lane_array[7].mac_lane_inst.act_reg), $signed(uut.lane_array[7].mac_lane_inst.final_product));
                $display("Lane [ 8] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[8].extractor_inst.tag_out, uut.lane_array[8].extractor_inst.weight_in, $signed(uut.lane_array[8].extractor_inst.weight_in), uut.lane_array[8].mac_lane_inst.weight_reg, $signed(uut.lane_array[8].mac_lane_inst.weight_reg), uut.lane_array[8].mac_lane_inst.act_in, $signed(uut.lane_array[8].mac_lane_inst.act_in), uut.lane_array[8].mac_lane_inst.act_reg, $signed(uut.lane_array[8].mac_lane_inst.act_reg), $signed(uut.lane_array[8].mac_lane_inst.final_product));
                $display("Lane [ 9] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[9].extractor_inst.tag_out, uut.lane_array[9].extractor_inst.weight_in, $signed(uut.lane_array[9].extractor_inst.weight_in), uut.lane_array[9].mac_lane_inst.weight_reg, $signed(uut.lane_array[9].mac_lane_inst.weight_reg), uut.lane_array[9].mac_lane_inst.act_in, $signed(uut.lane_array[9].mac_lane_inst.act_in), uut.lane_array[9].mac_lane_inst.act_reg, $signed(uut.lane_array[9].mac_lane_inst.act_reg), $signed(uut.lane_array[9].mac_lane_inst.final_product));
                $display("Lane [10] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[10].extractor_inst.tag_out, uut.lane_array[10].extractor_inst.weight_in, $signed(uut.lane_array[10].extractor_inst.weight_in), uut.lane_array[10].mac_lane_inst.weight_reg, $signed(uut.lane_array[10].mac_lane_inst.weight_reg), uut.lane_array[10].mac_lane_inst.act_in, $signed(uut.lane_array[10].mac_lane_inst.act_in), uut.lane_array[10].mac_lane_inst.act_reg, $signed(uut.lane_array[10].mac_lane_inst.act_reg), $signed(uut.lane_array[10].mac_lane_inst.final_product));
                $display("Lane [11] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[11].extractor_inst.tag_out, uut.lane_array[11].extractor_inst.weight_in, $signed(uut.lane_array[11].extractor_inst.weight_in), uut.lane_array[11].mac_lane_inst.weight_reg, $signed(uut.lane_array[11].mac_lane_inst.weight_reg), uut.lane_array[11].mac_lane_inst.act_in, $signed(uut.lane_array[11].mac_lane_inst.act_in), uut.lane_array[11].mac_lane_inst.act_reg, $signed(uut.lane_array[11].mac_lane_inst.act_reg), $signed(uut.lane_array[11].mac_lane_inst.final_product));
                $display("Lane [12] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[12].extractor_inst.tag_out, uut.lane_array[12].extractor_inst.weight_in, $signed(uut.lane_array[12].extractor_inst.weight_in), uut.lane_array[12].mac_lane_inst.weight_reg, $signed(uut.lane_array[12].mac_lane_inst.weight_reg), uut.lane_array[12].mac_lane_inst.act_in, $signed(uut.lane_array[12].mac_lane_inst.act_in), uut.lane_array[12].mac_lane_inst.act_reg, $signed(uut.lane_array[12].mac_lane_inst.act_reg), $signed(uut.lane_array[12].mac_lane_inst.final_product));
                $display("Lane [13] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[13].extractor_inst.tag_out, uut.lane_array[13].extractor_inst.weight_in, $signed(uut.lane_array[13].extractor_inst.weight_in), uut.lane_array[13].mac_lane_inst.weight_reg, $signed(uut.lane_array[13].mac_lane_inst.weight_reg), uut.lane_array[13].mac_lane_inst.act_in, $signed(uut.lane_array[13].mac_lane_inst.act_in), uut.lane_array[13].mac_lane_inst.act_reg, $signed(uut.lane_array[13].mac_lane_inst.act_reg), $signed(uut.lane_array[13].mac_lane_inst.final_product));
                $display("Lane [14] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[14].extractor_inst.tag_out, uut.lane_array[14].extractor_inst.weight_in, $signed(uut.lane_array[14].extractor_inst.weight_in), uut.lane_array[14].mac_lane_inst.weight_reg, $signed(uut.lane_array[14].mac_lane_inst.weight_reg), uut.lane_array[14].mac_lane_inst.act_in, $signed(uut.lane_array[14].mac_lane_inst.act_in), uut.lane_array[14].mac_lane_inst.act_reg, $signed(uut.lane_array[14].mac_lane_inst.act_reg), $signed(uut.lane_array[14].mac_lane_inst.final_product));
                $display("Lane [15] | Tag: %2b | Raw W: %8b (%4d) -> Masked W Reg: %8b (%4d) | Raw A: %8b (%4d) -> Masked A Reg: %8b (%4d) | Prod: %6d", uut.lane_array[15].extractor_inst.tag_out, uut.lane_array[15].extractor_inst.weight_in, $signed(uut.lane_array[15].extractor_inst.weight_in), uut.lane_array[15].mac_lane_inst.weight_reg, $signed(uut.lane_array[15].mac_lane_inst.weight_reg), uut.lane_array[15].mac_lane_inst.act_in, $signed(uut.lane_array[15].mac_lane_inst.act_in), uut.lane_array[15].mac_lane_inst.act_reg, $signed(uut.lane_array[15].mac_lane_inst.act_reg), $signed(uut.lane_array[15].mac_lane_inst.final_product));

                $display("-----------------------------------------------------------------------------------------");
                $display("Spatial Tree Sum: %0d", $signed(uut.spatial_tree_inst.spatial_sum));
                $display("Accumulator Out : %0d", $signed(uut.accumulator_inst.accumulator_out));
                $display("Final Scaled Out: %0d", $signed(final_scaled_out));
                $display("=========================================================================================\n");
            end

            chunk_idx = chunk_idx + 1;
            
            #9; 
            r = $fscanf(file_w, "%h\n", weight_bus_in);
        end

        $fclose(file_w); $fclose(file_a); $fclose(file_s);

        $display("\n=========================================================================================");
        $display("   FINAL SILICON POWER-GATING ANALYTICS");
        $display("=========================================================================================");
        $display("Total MAC Operations Executed: %0d", total_ops);
        $display("INT2 Operations (Lowest Power):  %8d  (%2d%%)", int2_ops, (int2_ops * 100) / total_ops);
        $display("INT4 Operations (Low Power):     %8d  (%2d%%)", int4_ops, (int4_ops * 100) / total_ops);
        $display("INT6 Operations (Medium Power):  %8d  (%2d%%)", int6_ops, (int6_ops * 100) / total_ops);
        $display("INT8 Operations (Max Power):     %8d  (%2d%%)", int8_ops, (int8_ops * 100) / total_ops);
        $display("=========================================================================================\n");

        #20;
        $finish;
    end
endmodule