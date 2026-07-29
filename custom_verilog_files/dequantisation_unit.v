module dequantisation_unit(input wire clk,
                           input wire rst_n,
                           input wire enable, //high when accumulator finishes a tile

                           input  wire signed[31:0] int32_sum, // From temporal_accumulator

                           input  wire [15:0] wt_scale_factor,  // S_w from memory_decoder
                           input  wire [15:0] act_scale_factor, // S_a from activation memory/controller

                           output reg[15:0] final_out_fp16,  // Final Dequantized Output in fp16(the actual decimal number);;
                           output reg valid_out);      // Tells the next layer the data is ready);


    always@(posedge clk) begin 
        if(rst_n) begin
        end
        else if(enable) begin
            
        end
    end

endmodule