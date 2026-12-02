`timescale 1ns/1ps

module tb_sysarray_baseline;
    parameter TEST_BITWIDTH = 2; 
    parameter int ROWS = 8;
    parameter int COLS = 8;
    parameter int ACT_W = 8; // UNIFIED HARDWARE IS PERMANENTLY 8-BIT

    reg clk, rst, ce, rd_phase;
    reg [1:0] mode;
    reg [ACT_W-1:0] a_in [0:ROWS-1];
    reg [ACT_W-1:0] b_in [0:COLS-1];
    reg a_new_data [0:ROWS-1];
    reg b_new_data [0:COLS-1];

    wire [31:0] c_out     [0:ROWS-1][0:COLS-1];
    wire        a_nd_wire [0:ROWS-1][0:COLS-1];
    wire        b_nd_wire [0:ROWS-1][0:COLS-1];

    sysarray #(.ROWS(ROWS), .COLS(COLS), .ACT_W(ACT_W), .ACC_W(32), .MAC_STAGES(3)) uut (
        .clk(clk), .rst(rst), .ce(ce), .mode(mode),
        .a_in(a_in), .b_in(b_in), .a_new_data(a_new_data), .b_new_data(b_new_data),
        .rd_phase(rd_phase), .c_out(c_out), .a_nd_wire(a_nd_wire), .b_nd_wire(b_nd_wire)
    );

    reg [7:0] mem_a [0:200000]; // 8-bit memory array for the INT files
    reg [7:0] mem_b [0:200000];
    integer i, r, c;

    always #5 clk = ~clk;

    initial begin
        // LOAD THE CORRECT FILE BASED ON BITWIDTH
        if (TEST_BITWIDTH == 8) begin 
            $readmemh("real_activations_int8.hex", mem_a); 
            $readmemh("real_weights_int8.hex", mem_b); 
            $dumpfile("sysarray_unified_8x8.vcd"); 
            mode = 2'b11; 
        end
        else if (TEST_BITWIDTH == 6) begin 
            $readmemh("real_activations_int6.hex", mem_a); 
            $readmemh("real_weights_int6.hex", mem_b); 
            $dumpfile("sysarray_unified_6x6.vcd"); 
            mode = 2'b10; 
        end
        else if (TEST_BITWIDTH == 4) begin 
            $readmemh("real_activations_int4.hex", mem_a); 
            $readmemh("real_weights_int4.hex", mem_b); 
            $dumpfile("sysarray_unified_4x4.vcd"); 
            mode = 2'b01; 
        end
        else if (TEST_BITWIDTH == 2) begin 
            $readmemh("real_activations_int2.hex", mem_a); 
            $readmemh("real_weights_int2.hex", mem_b); 
            $dumpfile("sysarray_unified_2x2.vcd"); 
            mode = 2'b00; 
        end

        $dumpvars(0, tb_sysarray_baseline);

        clk = 0; rst = 1; ce = 1; rd_phase = 0;
        for (r=0; r<ROWS; r=r+1) begin a_in[r] = 0; a_new_data[r] = 0; end
        for (c=0; c<COLS; c=c+1) begin b_in[c] = 0; b_new_data[c] = 0; end
        i = 0;
        #20 rst = 0;

        while (i < 10000 && mem_a[i] !== 8'bx) begin
            @(posedge clk);
            for (r = 0; r < ROWS; r = r + 1) begin
                // ALIGN RAW DATA TO THE MSB
                if (TEST_BITWIDTH == 8) a_in[r] = mem_a[i+r];
                else if (TEST_BITWIDTH == 6) a_in[r] = {mem_a[i+r][5:0], 2'b00};
                else if (TEST_BITWIDTH == 4) a_in[r] = {mem_a[i+r][3:0], 4'b0000};
                else if (TEST_BITWIDTH == 2) a_in[r] = {mem_a[i+r][1:0], 6'b000000};
                a_new_data[r] = ((i+r) % 16 == 15) ? 1'b1 : 1'b0;
            end
            for (c = 0; c < COLS; c = c + 1) begin
                if (TEST_BITWIDTH == 8) b_in[c] = mem_b[i+c];
                else if (TEST_BITWIDTH == 6) b_in[c] = {mem_b[i+c][5:0], 2'b00};
                else if (TEST_BITWIDTH == 4) b_in[c] = {mem_b[i+c][3:0], 4'b0000};
                else if (TEST_BITWIDTH == 2) b_in[c] = {mem_b[i+c][1:0], 6'b000000};
                b_new_data[c] = ((i+c) % 16 == 15) ? 1'b1 : 1'b0;
            end
            i = i + 1;
        end
        #200 $finish;
    end
endmodule