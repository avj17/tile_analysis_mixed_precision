`timescale 1ns / 1ps

`include "memory_payload_decoder.v"
`include "parallel_mac_lane.v"
`include "spatial_adder_tree.v"
`include "temporal_accumulator_32b.v"
`include "dequantization_unit.v"


module top_parallel_accelerator (
    input  wire         clk,
    input  wire         rst_n,          // Active-low asynchronous reset
    
    // Control Signals
    input  wire         clear_acc,      // Pulses high to clear accumulator for a new row
    input  wire         enable_dequant, // Pulses high when the row is done to trigger FP16 math
    
    // SRAM Weight & Metadata Inputs (Arrives at Cycle 0)
    input  wire [255:0] sram_wt_data,   // Raw packed weights from memory
    input  wire [1:0]   tag_in,         // Precision tag for this tile
    input  wire [15:0]  wt_scale_in,    // S_w scale factor
    
    // Activation Inputs (Arrives at Cycle 0)
    input  wire [127:0] act_bus_in,     // 16 lanes x 8-bit activations
    input  wire [15:0]  act_scale_in,   // S_a scale factor
    
    // Final Output Interface
    output wire [15:0]  final_out_fp16, // Final mathematically true value
    output wire         valid_out       // Handshake signal for the next layer
);

    // ========================================================================
    // INTERNAL SIGNALS
    // ========================================================================
    
    // Router Outputs
    wire [255:0] routed_weight_bus;
    wire [1:0]   tag_out;
    wire [15:0]  wt_scale_out;
    
    // Synchronization Registers for Activations
    reg  [127:0] act_bus_sync;
    reg  [15:0]  act_scale_sync;

    // MAC Array & Adder Tree Signals
    wire signed [23:0] lane_products [0:15];
    wire        [383:0] mac_products_flat;
    wire signed [27:0] tree_sum;
    
    // Accumulator Signals
    wire signed [31:0] final_mac_out;

    // ========================================================================
    // STAGE 1: PAYLOAD ROUTING & SYNCHRONIZATION
    // ========================================================================
    
    // The memory router takes 1 clock cycle to unpack the data.
    memory_payload_router u_router (
        .clk               (clk),
        .rst_n             (rst_n),
        .sram_data_in      (sram_wt_data),
        .tag_in            (tag_in),
        .scale_in          (wt_scale_in),
        .routed_weight_bus (routed_weight_bus),
        .tag_out           (tag_out),
        .scale_out         (wt_scale_out)
    );

    // Delay the activations by 1 clock cycle so they hit the MAC array
    // at the exact same time as the routed weights.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            act_bus_sync   <= 128'd0;
            act_scale_sync <= 16'd0;
        end else begin
            act_bus_sync   <= act_bus_in;
            act_scale_sync <= act_scale_in;
        end
    end

    // ========================================================================
    // STAGE 2: 16-LANE MULTI-PRECISION MAC ARRAY
    // ========================================================================
    
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : MAC_LANES
            parallel_mac_lane u_lane (
                .tag_in      (tag_out),
                .wt_in       ($signed(routed_weight_bus[(i*16) +: 16])),
                .act_in      ($signed(act_bus_sync[(i*8) +: 8])),
                .product_out (lane_products[i])
            );
            
            // Pack the 24-bit outputs into the 384-bit flat vector expected by the adder tree
            assign mac_products_flat[(i*24) +: 24] = lane_products[i];
        end
    endgenerate

    // ========================================================================
    // STAGE 3: SPATIAL ADDER TREE
    // ========================================================================
    
    // Purely combinational tree summing the 16 lane products
    spatial_adder_tree u_tree (
        .mac_products_flat (mac_products_flat),
        .tree_sum          (tree_sum)
    );

    // ========================================================================
    // STAGE 4: TEMPORAL ACCUMULATOR
    // ========================================================================
    
    // Clocked accumulator to sum the tiles for a complete matrix row
    temporal_accumulator_32b u_acc (
        .clk           (clk),
        .rst_n         (rst_n),
        .clear_acc     (clear_acc),
        .tree_sum_in   (tree_sum),
        .final_mac_out (final_mac_out)
    );

    // ========================================================================
    // STAGE 5: FP16 DEQUANTIZATION UNIT
    // ========================================================================
    
    // Fires when the accumulator finishes the row, applies scales, outputs FP16
    dequantization_unit u_dequant (
        .clk              (clk),
        .rst_n            (rst_n),
        .enable           (enable_dequant),
        .int32_sum        (final_mac_out),
        .wt_scale_factor  (wt_scale_out),
        .act_scale_factor (act_scale_sync),
        .final_out_fp16   (final_out_fp16),
        .valid_out        (valid_out)
    );

endmodule