`timescale 1ns / 1ps

module tb_isolated_fat_mac;
    reg clk;
    reg signed [7:0] act_in, weight_in;
    wire signed [15:0] final_product_out;

    isolated_fat_mac_top uut (
        .clk(clk), 
        .act_in(act_in), 
        .weight_in(weight_in), 
        .final_product_out(final_product_out)
    );

    initial begin clk = 0; forever #5 clk = ~clk; end
    initial begin $dumpfile("isolated_fat_mac.vcd"); $dumpvars(0, tb_isolated_fat_mac); end

    integer file_w, file_a, r;
    integer chunk_idx = 0;
    integer int2_ops = 0, int4_ops = 0, int6_ops = 0, int8_ops = 0, total_ops = 0;

    initial begin
        // USING THE NEW 1D ISOLATED HEX FILES
        file_w = $fopen("iso_weights.hex", "r");
        file_a = $fopen("iso_activations.hex", "r");
        act_in = 0; weight_in = 0; #20;

        $display("\n=======================================================================");
        $display("   GENERATING FAIR 20ns FAT MAC SILICON POWER VCD...");
        $display("=======================================================================");

        r = $fscanf(file_w, "%h\n", weight_in);
        while (r == 1) begin
            r = $fscanf(file_a, "%h\n", act_in);
            #1; // Settling time

            // Track tags using the hierarchy of the new Top Wrapper
            if (uut.extractor_inst.tag_out == 2'b00) int2_ops = int2_ops + 1; 
            else if (uut.extractor_inst.tag_out == 2'b01) int4_ops = int4_ops + 1; 
            else if (uut.extractor_inst.tag_out == 2'b10) int6_ops = int6_ops + 1; 
            else if (uut.extractor_inst.tag_out == 2'b11) int8_ops = int8_ops + 1;
            total_ops = total_ops + 1;

            if (chunk_idx == 0) begin
                $display("\n   CYCLE 0 (FAT MAC): A: %3d | W: %4d | Tag: %2b | Prod: %6d", 
                    $signed(act_in), $signed(weight_in), 
                    uut.extractor_inst.tag_out, $signed(final_product_out));
            end
            
            // Complete 20ns loop identically to Baseline
            #9; 
            #10; 
            
            chunk_idx = chunk_idx + 1;
            r = $fscanf(file_w, "%h\n", weight_in);
        end
        $fclose(file_w); $fclose(file_a);

        $display("\n=======================================================================");
        $display("   FINAL SILICON POWER-GATING ANALYTICS");
        $display("=======================================================================");
        $display("Total MAC Operations Executed: %0d", total_ops);
        if (total_ops > 0) begin
            $display("INT2 (Lowest Power):  %8d  (%2d%%)", int2_ops, (int2_ops * 100) / total_ops);
            $display("INT4 (Low Power):     %8d  (%2d%%)", int4_ops, (int4_ops * 100) / total_ops);
            $display("INT6 (Medium Power):  %8d  (%2d%%)", int6_ops, (int6_ops * 100) / total_ops);
            $display("INT8 (Max Power):     %8d  (%2d%%)", int8_ops, (int8_ops * 100) / total_ops);
        end
        $display("=======================================================================\n");

        $display("VCD Dumped: isolated_fat_mac.vcd\n");
        #20; $finish;
    end
endmodule