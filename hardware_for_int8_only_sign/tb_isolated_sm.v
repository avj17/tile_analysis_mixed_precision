`timescale 1ns / 1ps

module tb_isolated_sm;
    reg clk;
    reg signed [7:0] act_in, weight_in;
    wire signed [15:0] final_product_out;

    isolated_sm_top uut (
        .clk(clk), 
        .act_in(act_in), 
        .weight_in(weight_in), 
        .final_product_out(final_product_out)
    );

    initial begin clk = 0; forever #5 clk = ~clk; end
    initial begin $dumpfile("isolated_sm.vcd"); $dumpvars(0, tb_isolated_sm); end

    integer file_w, file_a, r;
    integer chunk_idx = 0, total_ops = 0;

    initial begin
        file_w = $fopen("iso_weights.hex", "r");
        file_a = $fopen("iso_activations.hex", "r");
        act_in = 0; weight_in = 0; #20;

        $display("\n=======================================================================");
        $display("   GENERATING SIGN-MAGNITUDE VCD...");
        $display("=======================================================================");

        r = $fscanf(file_w, "%h\n", weight_in);
        while (r == 1) begin
            r = $fscanf(file_a, "%h\n", act_in);
            #1; 

            if (chunk_idx == 0) begin
                $display("\n   CYCLE 0 (SM): A: %3d | Raw W: %4d | SM Prod: %6d", 
                    $signed(act_in), $signed(weight_in), $signed(final_product_out));
            end

            total_ops = total_ops + 1;
            
            #9; 
            #10; 
            
            chunk_idx = chunk_idx + 1;
            r = $fscanf(file_w, "%h\n", weight_in);
        end
        $fclose(file_w); $fclose(file_a);

        $display("Total SM Operations: %0d", total_ops);
        $display("SM VCD Dumped: isolated_sm.vcd\n");
        #20; $finish;
    end
endmodule