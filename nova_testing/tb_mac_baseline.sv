`timescale 1ns/1ps

module tb_mac_baseline;
    reg clk;
    reg rst;
    reg ce;
    reg [7:0] a, b;
    reg dd_in;
    reg rd_phase;
    wire [31:0] result;

    // Instantiate the UNMODIFIED, raw 8-bit MAC
    mac #(
        .ACT_W(2), 
        .ACC_W(32), 
        .MAC_STAGES(3)
    ) uut (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .a(a),
        .b(b),
        .dd_in(dd_in),
        .rd_phase(rd_phase),
        .result(result)
    );

    // Increased array size to safely hold up to 12,000 lines of test data
    reg [7:0] mem_a [0:11999];
    reg [7:0] mem_b [0:11999];
    
    integer i;
    
    // Test configuration parameter (Change this for Parts 1, 2, 3, 4)
    // 8 = 8x8 (Part 1)
    // 6 = 6x6 (Part 2)
    // 4 = 4x4 (Part 3)
    // 2 = 2x2 (Part 4)
    integer TEST_BITWIDTH = 2; 

    // 100MHz clock
    always #5 clk = ~clk;

    initial begin
        // Initialize memory to X to safely detect the end of the file
        for (i = 0; i < 12000; i = i + 1) begin
            mem_a[i] = 8'bx;
            mem_b[i] = 8'bx;
        end

        $readmemh("iso_activations.hex", mem_a);
        $readmemh("iso_weights.hex", mem_b);
        
        // Output VCD
        $dumpfile("mac_base_2x2.vcd"); // Manually update this name for 6x6, 4x4, 2x2
        $dumpvars(0, tb_mac_baseline);

        clk = 0; rst = 1; ce = 1; dd_in = 0; rd_phase = 0;
        a = 0; b = 0;
        i = 0;
        
        #20 rst = 0;

        // Replaced 'for' loop and 'break' with a standard 'while' loop
        while (i < 10000 && mem_a[i] !== 8'bx) begin
            @(posedge clk);
            
            // Format the data properly using signed extension based on the test part
            if (TEST_BITWIDTH == 8) begin
                a = mem_a[i];
                b = mem_b[i];
            end 
            else if (TEST_BITWIDTH == 6) begin
                a = { {2{mem_a[i][5]}}, mem_a[i][5:0] };
                b = { {2{mem_b[i][5]}}, mem_b[i][5:0] };
            end 
            else if (TEST_BITWIDTH == 4) begin
                a = { {4{mem_a[i][3]}}, mem_a[i][3:0] };
                b = { {4{mem_b[i][3]}}, mem_b[i][3:0] };
            end 
            else if (TEST_BITWIDTH == 2) begin
                a = { {6{mem_a[i][1]}}, mem_a[i][1:0] };
                b = { {6{mem_b[i][1]}}, mem_b[i][1:0] };
            end
            
            dd_in = (i % 16 == 15) ? 1'b1 : 1'b0; 
            i = i + 1;
        end

        #50 $finish;
    end
endmodule