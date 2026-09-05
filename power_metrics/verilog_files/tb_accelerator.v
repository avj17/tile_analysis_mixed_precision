`timescale 1ns / 1ps

module tb_accelerator;

    reg clk, rst_n, clear_acc, acc_enable, apply_relu;
    reg  [255:0] bf16_weights_in, bf16_acts_in;
    wire [15:0]  bf16_final_out;

    reg [255:0] weight_memory [0:199]; // Increased size just in case
    reg [255:0] act_memory    [0:199];

    integer cycle_count;
    integer lane;

    accelerator_top uut (
        .clk(clk), .rst_n(rst_n), .clear_acc(clear_acc),
        .acc_enable(acc_enable), .apply_relu(apply_relu),
        .bf16_weights_in(bf16_weights_in), .bf16_acts_in(bf16_acts_in),
        .bf16_final_out(bf16_final_out)
    );

    initial begin
        clk = 0; forever #1 clk = ~clk; 
    end

    always @(posedge clk) begin
        if (!rst_n) cycle_count <= 0;
        else cycle_count <= cycle_count + 1;
    end

    // ==========================================
    // THE X-RAY LOGGING ENGINE
    // ==========================================
    always @(negedge clk) begin
        if (rst_n && (acc_enable || apply_relu)) begin
            $display("\n================ CYCLE [%0d] X-RAY TRACE ================", cycle_count);
            
            // STAGE 1: Tagging & Exponents
            $display("[STAGE 1] BFP Quantizers & Per-Weight Tags");
            $display("  -> Weight Max Exp : %0d", uut.reg_w_exp);
            $display("  -> Act Max Exp    : %0d", uut.reg_a_exp);
            
            $display("  -> Raw INT16 Weights (Binary) & Tags:");
            for (lane = 0; lane < 16; lane = lane + 1) begin
                $display("     L%0d: INT16=%b | Tag=%b", 
                         lane, 
                         uut.reg_w_int16[(lane*16)+15 -: 16], 
                         uut.reg_tags[(lane*2)+1 -: 2]);
            end
            $display("");

            // STAGE 2: Fat MAC Lanes (Print all 16 results)
            $display("[STAGE 2] 16x Fat MAC Outputs (Raw 24-bit Integers)");
            $write("  -> ");
            for (lane = 0; lane < 16; lane = lane + 1) begin
                $write("L%0d:%0d ", lane, $signed(uut.mac_results_flat[(lane*24) +: 24]));
                if (lane == 7) $write("\n  -> "); 
            end
            $display("");

            // STAGE 3: Spatial Adder Tree
            $display("[STAGE 3] Spatial Adder Tree");
            $display("  -> Tile Integer Sum: %0d", $signed(uut.spatial_sum));

            // STAGE 4: Dequantization Unit
            $display("[STAGE 4] Dequantizer Output (FP32)");
            $display("  -> Sign: %b | Exp: %0d | Mantissa: %x", 
                uut.fp32_tile_result[31], uut.fp32_tile_result[30:23], uut.fp32_tile_result[22:0]);

            // STAGE 5: Temporal Accumulator
            $display("[STAGE 5] FP32 Running Total (Stored in Capture FF)");
            $display("  -> Sign: %b | Exp: %0d | Mantissa: %x", 
                uut.fp32_running_total[31], uut.fp32_running_total[30:23], uut.fp32_running_total[22:0]);

            // STAGE 6: Writeback
            if (apply_relu) begin
                $display("[STAGE 6] WRITEBACK TRIGGERED (Applying ReLU & Rounding)");
                $display("  -> FINAL BF16 OUT : 0x%x", bf16_final_out);
            end
        end
    end

    // ==========================================
    // STIMULUS
    // ==========================================
    initial begin
        $dumpfile("accelerator_power.vcd");
        $dumpvars(0, tb_accelerator);

        $readmemh("real_weights_bf16.hex", weight_memory);
        $readmemh("real_activations_bf16.hex", act_memory);

        rst_n = 0; clear_acc = 0; acc_enable = 0; apply_relu = 0;
        bf16_weights_in = 256'd0; bf16_acts_in = 256'd0;

        #10 rst_n = 1; #5;

        /// --- FEED TILE 0 (Packing lines 0 to 15 into one 256-bit bus) ---
        @(posedge clk);
        bf16_weights_in = {weight_memory[15][15:0], weight_memory[14][15:0], weight_memory[13][15:0], weight_memory[12][15:0],
                           weight_memory[11][15:0], weight_memory[10][15:0], weight_memory[9][15:0],  weight_memory[8][15:0],
                           weight_memory[7][15:0],  weight_memory[6][15:0],  weight_memory[5][15:0],  weight_memory[4][15:0],
                           weight_memory[3][15:0],  weight_memory[2][15:0],  weight_memory[1][15:0],  weight_memory[0][15:0]};
                           
        bf16_acts_in    = {act_memory[15][15:0], act_memory[14][15:0], act_memory[13][15:0], act_memory[12][15:0],
                           act_memory[11][15:0], act_memory[10][15:0], act_memory[9][15:0],  act_memory[8][15:0],
                           act_memory[7][15:0],  act_memory[6][15:0],  act_memory[5][15:0],  act_memory[4][15:0],
                           act_memory[3][15:0],  act_memory[2][15:0],  act_memory[1][15:0],  act_memory[0][15:0]};
        clear_acc = 1; acc_enable = 1;

        // --- FEED TILE 1 (Packing lines 16 to 31) ---
        @(posedge clk);
        bf16_weights_in = {weight_memory[31][15:0], weight_memory[30][15:0], weight_memory[29][15:0], weight_memory[28][15:0],
                           weight_memory[27][15:0], weight_memory[26][15:0], weight_memory[25][15:0], weight_memory[24][15:0],
                           weight_memory[23][15:0], weight_memory[22][15:0], weight_memory[21][15:0], weight_memory[20][15:0],
                           weight_memory[19][15:0], weight_memory[18][15:0], weight_memory[17][15:0], weight_memory[16][15:0]};
                           
        bf16_acts_in    = {act_memory[31][15:0], act_memory[30][15:0], act_memory[29][15:0], act_memory[28][15:0],
                           act_memory[27][15:0], act_memory[26][15:0], act_memory[25][15:0], act_memory[24][15:0],
                           act_memory[23][15:0], act_memory[22][15:0], act_memory[21][15:0], act_memory[20][15:0],
                           act_memory[19][15:0], act_memory[18][15:0], act_memory[17][15:0], act_memory[16][15:0]};
        clear_acc = 0;

        // --- FEED TILE 2 ---
        @(posedge clk);
        bf16_weights_in = weight_memory[2]; bf16_acts_in = act_memory[2];

        // --- DRAIN & TRIGGER WRITEBACK ---
        @(posedge clk);
        acc_enable = 0; 
        bf16_weights_in = 256'd0; bf16_acts_in = 256'd0;
        apply_relu = 1;

        // --- STOP TRIGGERING WRITEBACK ---
        @(posedge clk);
        apply_relu = 0; // Fixes the spam!

        #20 $finish;
    end
endmodule