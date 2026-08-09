module temporal_accumulator_32b(input wire clk,
                                input wire rst_n,//active low reset...
                                input wire clear_acc,
                                input wire signed[27:0] tree_sum_in,
                                output reg signed[31:0] final_mac_out);

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            final_mac_out <= 32'sd0;
        end
        else if(clear_acc) begin
            final_mac_out <= {{4{tree_sum_in[27]}},tree_sum_in};
        end
        else begin
            final_mac_out <= final_mac_out + {{4{tree_sum_in[27]}},tree_sum_in};
        end
    end

endmodule