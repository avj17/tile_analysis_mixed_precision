`timescale 1ns / 1ps

module accelerator_top (
    input  wire clk,
    input  wire rst_n,
    
    input  wire clear_acc,      
    input  wire acc_enable,     
    input  wire apply_relu,     
    
    input  wire [255:0] bf16_weights_in, 
    input  wire [255:0] bf16_acts_in,    
    
    output wire [15:0]  bf16_final_out   
);

    // ==========================================
    // STAGE 1: BFP Conversion & 16x Independent Tagging (Combinational)
    // ==========================================
    wire [255:0] int16_weights_flat;
    wire [7:0]   weight_shared_exp;
    wire [31:0]  precision_tags_flat; // 16 tags x 2 bits = 32 bits
    
    bf16_to_int16_tile_converter u_weight_prep (
        .bf16_tile_in(bf16_weights_in),
        .int16_tile_out(int16_weights_flat),
        .shared_exponent_out(weight_shared_exp)
    );

    // Generate 16 independent LZDs (One for each weight)
    genvar t;
    generate
        for (t = 0; t < 16; t = t + 1) begin : taggers
            lzd_precision_tagger u_tagger (
                .int16_in(int16_weights_flat[(t*16)+15 : t*16]),
                .tag_out(precision_tags_flat[(t*2)+1 : t*2])
            );
        end
    endgenerate

    wire [127:0] int8_acts_flat;
    wire [7:0]   act_shared_exp;

    activation_quantiser u_act_prep (
        .bf16_acts_flat(bf16_acts_in),
        .int8_acts_flat(int8_acts_flat),
        .act_shared_exp(act_shared_exp)
    );

    // ==========================================
    // THE LAUNCH FLIP-FLOPS (Data Gating Barrier)
    // ==========================================
    reg [255:0] reg_w_int16;
    reg [127:0] reg_a_int8;
    reg [31:0]  reg_tags;      // Stores the 16 independent tags!
    reg [7:0]   reg_w_exp, reg_a_exp;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_w_int16 <= 0; reg_a_int8 <= 0; reg_tags <= 0;
            reg_w_exp   <= 0; reg_a_exp  <= 0;
        end else begin
            reg_w_int16 <= int16_weights_flat;
            reg_a_int8  <= int8_acts_flat;
            reg_tags    <= precision_tags_flat;
            reg_w_exp   <= weight_shared_exp;
            reg_a_exp   <= act_shared_exp;
        end
    end

    // ==========================================
    // STAGE 2: 16x Independent Fat MAC Lanes (Combinational)
    // ==========================================
    wire [383:0] mac_results_flat; 
    
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : mac_lanes
            fat_mac_lane u_mac (
                .precision_tag(reg_tags[(i*2)+1 : i*2]), // Feeds the specific 2-bit tag
                .wt_int16_in(reg_w_int16[(i*16)+15 : i*16]),
                .act_int8_in(reg_a_int8[(i*8)+7 : i*8]),
                .product_out(mac_results_flat[(i*24)+23 : i*24])
            );
        end
    endgenerate

    // ==========================================
    // STAGE 3: Spatial Adder Tree
    // ==========================================
    wire signed [27:0] spatial_sum;

    spatial_adder_tree u_spatial_tree (
        .mac_results_flat(mac_results_flat),
        .tile_sum_out(spatial_sum)
    );

    // ==========================================
    // STAGE 4: Dequantization Unit
    // ==========================================
    wire [31:0] fp32_tile_result;

    dequantisation_unit u_dequant (
        .spatial_sum_in(spatial_sum),
        .weight_shared_exp(reg_w_exp),
        .act_shared_exp(reg_a_exp),
        .fp32_out(fp32_tile_result)
    );

    // ==========================================
    // STAGE 5: FP32 Accumulator (CAPTURE FLIP-FLOP)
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
    // STAGE 6: Writeback & Formatter
    // ==========================================
    writeback_formatter u_writeback (
        .fp32_in(fp32_running_total),
        .apply_relu(apply_relu),
        .bf16_out(bf16_final_out)
    );

endmodule