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
            $display("[STAGE 1] BFP Quantizers");
            $display("  -> Weight Max Exp : %0d", uut.weight_shared_exp);
            $display("  -> Act Max Exp    : %0d", uut.act_shared_exp);
            $display("  -> Precision Tag  : %b", uut.precision_tag);

            // STAGE 2: Fat MAC Lanes (Print all 16 results)
            $display("[STAGE 2] 16x Fat MAC Outputs (Raw 24-bit Integers)");
            $write("  -> ");
            for (lane = 0; lane < 16; lane = lane + 1) begin
                // Extract 24 bits, cast to signed, and print
                $write("L%0d:%0d ", lane, $signed(uut.mac_results_flat[(lane*24) +: 24]));
                if (lane == 7) $write("\n  -> "); // Line break for readability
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

        // --- FEED TILE 0 ---
        @(posedge clk);
        bf16_weights_in = weight_memory[0]; bf16_acts_in = act_memory[0];
        clear_acc = 1; acc_enable = 1;

        // --- FEED TILE 1 ---
        @(posedge clk);
        bf16_weights_in = weight_memory[1]; bf16_acts_in = act_memory[1];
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