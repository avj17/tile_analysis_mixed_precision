`timescale 1ns / 1ps

module accelerator_top (
    input  wire clk,
    input  wire rst_n,
    
    // Control Signals
    input  wire clear_acc,      
    input  wire acc_enable,     
    input  wire apply_relu,     
    
    // External Memory Interfaces (Launch Boundary)
    input  wire [255:0] bf16_weights_in, // 16x BF16 Weight Tile
    input  wire [255:0] bf16_acts_in,    // 16x BF16 Activation Tile
    
    // Final Output to Memory (Capture Boundary)
    output wire [15:0]  bf16_final_out   // Back to BF16 for next layer
);

    // ==========================================
    // STAGE 1: BFP Conversion & Tagging (Combinational)
    // ==========================================
    wire [255:0] int16_weights_flat;
    wire [7:0]   weight_shared_exp;
    wire [1:0]   precision_tag; 
    
    bf16_to_int16_tile_converter u_weight_prep (
        .bf16_tile_in(bf16_weights_in),
        .int16_tile_out(int16_weights_flat),
        .shared_exponent_out(weight_shared_exp)
    );

    // Assuming you have a top-level wrapper or modified tagger that takes the tile 
    // and outputs the master tag. Using a master tag for the 16-lane tile:
    lzd_precision_tagger u_master_tagger (
        .int16_in(int16_weights_flat[15:0]), // Example: Tagging based on first weight (Needs expansion for block-level tagging)
        .tag_out(precision_tag)
    );

    wire [127:0] int8_acts_flat;
    wire [7:0]   act_shared_exp;

    activation_quantizer u_act_prep (
        .bf16_acts_flat(bf16_acts_in),
        .int8_acts_flat(int8_acts_flat),
        .act_shared_exp(act_shared_exp)
    );

    // ==========================================
    // THE LAUNCH FLIP-FLOPS (Data Gating Barrier)
    // ==========================================
    reg [255:0] reg_w_int2, reg_w_int4, reg_w_int8, reg_w_int16;
    reg [127:0] reg_a_int2, reg_a_int4, reg_a_int8, reg_a_int16;
    
    // Pass-through registers for exponents (to keep them synced with data)
    reg [7:0] reg_w_exp, reg_a_exp;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_w_int2 <= 0; reg_a_int2 <= 0;
            reg_w_int4 <= 0; reg_a_int4 <= 0;
            reg_w_int8 <= 0; reg_a_int8 <= 0;
            reg_w_int16<= 0; reg_a_int16<= 0;
            reg_w_exp  <= 0; reg_a_exp  <= 0;
        end else begin
            reg_w_exp <= weight_shared_exp;
            reg_a_exp <= act_shared_exp;
            
            case (precision_tag)
                2'b00: begin reg_w_int2 <= int16_weights_flat; reg_a_int2 <= int8_acts_flat; end
                2'b01: begin reg_w_int4 <= int16_weights_flat; reg_a_int4 <= int8_acts_flat; end
                2'b10: begin reg_w_int8 <= int16_weights_flat; reg_a_int8 <= int8_acts_flat; end
                2'b11: begin reg_w_int16<= int16_weights_flat; reg_a_int16<= int8_acts_flat; end
                default: ; 
            endcase
        end
    end

    // ==========================================
    // STAGE 2 & 3: Multipliers & Spatial Tree (Combinational)
    // ==========================================
    wire [383:0] mac_results_flat; 
    
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : mac_lanes
            fat_mac_lane u_mac (
                .wt_int16_in( (precision_tag==2'b00) ? reg_w_int2[(i*16)+15:i*16] :
                              (precision_tag==2'b01) ? reg_w_int4[(i*16)+15:i*16] :
                              (precision_tag==2'b10) ? reg_w_int8[(i*16)+15:i*16] :
                                                       reg_w_int16[(i*16)+15:i*16] ),
                .act_int8_in( (precision_tag==2'b00) ? reg_a_int2[(i*8)+7:i*8] :
                              (precision_tag==2'b01) ? reg_a_int4[(i*8)+7:i*8] :
                              (precision_tag==2'b10) ? reg_a_int8[(i*8)+7:i*8] :
                                                       reg_a_int16[(i*8)+7:i*8] ),
                .product_out(mac_results_flat[(i*24)+23 : i*24])
            );
        end
    endgenerate

    wire signed [27:0] spatial_sum;

    spatial_adder_tree u_spatial_tree (
        .mac_results_flat(mac_results_flat),
        .tile_sum_out(spatial_sum)
    );

    // ==========================================
    // STAGE 4: Dequantization Unit (Combinational)
    // ==========================================
    wire [31:0] fp32_tile_result;

    dequantisation_unit u_dequant (
        .spatial_sum_in(spatial_sum),
        .weight_shared_exp(reg_w_exp),
        .act_shared_exp(reg_a_exp),
        .fp32_out(fp32_tile_result)
    );

    // ==========================================
    // STAGE 5: FP32 Accumulator (THE CAPTURE FLIP-FLOP)
    // ==========================================
    wire [31:0] fp32_running_total;

    accumulator_32b u_fp32_acc (
        .clk(clk),
        .rst_n(rst_n),
        .clear(clear_acc),
        .accumulate_enable(acc_enable),
        .fp32_in(fp32_tile_result),
        .fp32_out(fp32_running_total)
    );

    // ==========================================
    // STAGE 6: Writeback & Formatter (Combinational)
    // ==========================================
    writeback_formatter u_writeback (
        .fp32_in(fp32_running_total),
        .apply_relu(apply_relu),
        .bf16_out(bf16_final_out)
    );

endmodule