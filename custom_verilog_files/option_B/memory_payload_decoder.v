module memory_payload_decoder(
    input  wire         clk,
    input  wire         reset,
    input  wire [255:0] data_in,
    input  wire [1:0]   tag_in,
    input  wire [15:0]  scale,
    output reg  [255:0] weight_bus,
    output reg  [1:0]   tag_out,
    output reg  [15:0]  scale_out
);

    integer i;

    always @(posedge clk or negedge reset) begin
        if (!reset) begin
            weight_bus <= 256'd0;
            tag_out    <= 2'b00;
            scale_out  <= 16'd0;
        end else begin
            // Pipeline the metadata to stay perfectly in sync with the weights
            tag_out   <= tag_in;
            scale_out <= scale;

            // Decode and sign-extend based on the tag
            case (tag_in)
                2'b00: begin // INT2
                    for (i = 0; i < 16; i = i + 1) begin
                        weight_bus[i*16 +: 16] <= {{14{data_in[i*2 + 1]}}, data_in[i*2 +: 2]};
                    end
                end
                
                2'b01: begin // INT4
                    for (i = 0; i < 16; i = i + 1) begin
                        weight_bus[i*16 +: 16] <= {{12{data_in[i*4 + 3]}}, data_in[i*4 +: 4]};
                    end
                end
                
                2'b10: begin // INT8
                    for (i = 0; i < 16; i = i + 1) begin
                        weight_bus[i*16 +: 16] <= {{8{data_in[i*8 + 7]}}, data_in[i*8 +: 8]};
                    end
                end
                
                2'b11: begin // INT16
                    // No sign extension needed, just pass the raw 256-bit bus
                    weight_bus <= data_in;
                end
                
                default: weight_bus <= 256'd0;
            endcase
        end
    end   

endmodule