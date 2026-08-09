module memory_payload_router(
    input  wire         clk,
    input  wire         rst_n,            // Active-low reset
    input  wire [255:0] sram_data_in,     // Raw packed weights from memory
    input  wire [1:0]   tag_in,           // Precision tag
    input  wire [15:0]  scale_in,         // S_w scale factor
    
    output reg  [255:0] routed_weight_bus,// 16 discrete 16-bit chunks
    output reg  [1:0]   tag_out,          // Pipelined tag
    output reg  [15:0]  scale_out         // Pipelined scale
);

    integer i;

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin             //active low reset + asynchronous
            routed_weight_bus <= 256'd0;
            tag_out <= 2'd0;
            scale_out <= 16'd0;
        end
        else begin
            tag_out   <= tag_in;
            scale_out <= scale_in;
            //using the convention....  [Starting_Bit +: Constant_Width] compiler needs the exact length
            case(tag_in) 
                2'b00: begin
                    for(i=1;i<=16;i=i+1) begin
                        // Using +: operator (Start at 16*(i-1), take 16 bits)
                        routed_weight_bus[16*(i-1) +: 16] <= {14'd0, sram_data_in[2*(i-1) +: 2]};
                    end
                end
                2'b01: begin
                    for(i=1;i<=16;i=i+1) begin
                        routed_weight_bus[16*(i-1) +: 16] <= {12'd0, sram_data_in[4*(i-1) +: 4]};
                    end
                end
                2'b10: begin
                    for(i=1;i<=16;i=i+1) begin
                        routed_weight_bus[16*(i-1) +: 16] <= {8'd0, sram_data_in[8*(i-1) +: 8]};
                    end
                end
                2'b11: begin
                    for(i=1;i<=16;i=i+1) begin
                        routed_weight_bus[16*(i-1) +: 16] <= sram_data_in[16*(i-1) +: 16];
                    end
                end
            endcase
        end
    end

endmodule