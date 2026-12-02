// tb_sysarray_power.sv  (v2 of tb_sysarray_baseline.sv)
//
// Switching-activity stimulus for power estimation: 10,000 cycles of the
// real weight / activation traces, MSB-aligned for the chosen precision,
// streamed through the 8x8 array. Operand feeding and data files are
// IDENTICAL to v1, so the operand toggles are the same.
//
// What changed vs v1 is only the tile-done flag pattern:
//   v1: a_new_data[r] at (i+r)%16==15, b_new_data[c] at (i+c)%16==15.
//       On the NOVA4 flag network (flags OR-ed in each PE) that makes most
//       PEs flip their bank TWICE per 16 cycles at unrelated times.
//   v2: one 16-element tile per 16 slots, flag skewed like the operands
//       (row r / column c see it r / c cycles later), so every PE flips
//       exactly once per tile -- what the NOVA4 engine actually does.
//   +ORIG_FLAGS reproduces the v1 pattern exactly.
//
// Usage:   +BITS=8|6|4|2   [+VCD]  [+ORIG_FLAGS]   [+CYCLES=10000]
// Files:   real_{activations,weights}_int{8,6,4,2}.hex  (from generate_datasets.py)
`timescale 1ns/1ps
module tb_sysarray_power;
  parameter int ROWS = 8, COLS = 8;
  localparam int ACT_W = 8;

  logic clk = 0, rst, ce, rd_phase;
  logic [1:0] mode;
  logic [ACT_W-1:0] a_in [0:ROWS-1];
  logic [ACT_W-1:0] b_in [0:COLS-1];
  logic a_new_data [0:ROWS-1];
  logic b_new_data [0:COLS-1];
  wire [31:0] c_out [0:ROWS-1][0:COLS-1];
  wire a_nd_wire [0:ROWS-1][0:COLS-1];
  wire b_nd_wire [0:ROWS-1][0:COLS-1];

  sysarray #(.ROWS(ROWS), .COLS(COLS), .ACT_W(ACT_W), .ACC_W(32), .MAC_STAGES(3)) uut (
    .clk(clk), .rst(rst), .ce(ce), .mode(mode),
    .a_in(a_in), .b_in(b_in), .a_new_data(a_new_data), .b_new_data(b_new_data),
    .rd_phase(rd_phase), .c_out(c_out), .a_nd_wire(a_nd_wire), .b_nd_wire(b_nd_wire));

  always #5 clk = ~clk;

  logic [7:0] mem_a [0:99999];
  logic [7:0] mem_b [0:99999];
  int bits = 8, cycles = 10000;
  bit orig_flags = 0, vcd = 0;

  function automatic logic [7:0] align(input logic [7:0] v);
    case (bits)
      6: return {v[5:0], 2'b00};
      4: return {v[3:0], 4'b0000};
      2: return {v[1:0], 6'b000000};
      default: return v;
    endcase
  endfunction

  initial begin
    void'($value$plusargs("BITS=%d", bits));
    void'($value$plusargs("CYCLES=%d", cycles));
    orig_flags = $test$plusargs("ORIG_FLAGS");
    vcd = $test$plusargs("VCD");
    case (bits)
      8: begin $readmemh("real_activations_int8.hex", mem_a); $readmemh("real_weights_int8.hex", mem_b); mode = 2'b11; end
      6: begin $readmemh("real_activations_int6.hex", mem_a); $readmemh("real_weights_int6.hex", mem_b); mode = 2'b10; end
      4: begin $readmemh("real_activations_int4.hex", mem_a); $readmemh("real_weights_int4.hex", mem_b); mode = 2'b01; end
      default: begin $readmemh("real_activations_int2.hex", mem_a); $readmemh("real_weights_int2.hex", mem_b); mode = 2'b00; end
    endcase
    if (vcd) begin
      $dumpfile($sformatf("sysarray_v2_%0dx%0d.vcd", bits, bits));
      $dumpvars(0, tb_sysarray_power);
    end
    $display("tb_sysarray_power: bits=%0d mode=%b cycles=%0d flags=%s",
             bits, mode, cycles, orig_flags ? "v1" : "v2");

    rst = 1; ce = 1; rd_phase = 0;
    for (int r = 0; r < ROWS; r++) begin a_in[r] = 0; a_new_data[r] = 0; end
    for (int c = 0; c < COLS; c++) begin b_in[c] = 0; b_new_data[c] = 0; end
    #20 rst = 0;

    for (int i = 0; i < cycles; i++) begin
      @(posedge clk);
      for (int r = 0; r < ROWS; r++) begin
        a_in[r] = align(mem_a[i + r]);
        a_new_data[r] = orig_flags ? ((i + r) % 16 == 15) : (i >= r && (i - r) % 16 == 15);
      end
      for (int c = 0; c < COLS; c++) begin
        b_in[c] = align(mem_b[i + c]);
        b_new_data[c] = orig_flags ? ((i + c) % 16 == 15) : (i >= c && (i - c) % 16 == 15);
      end
      // rd_phase held at 0, exactly as in v1
    end
    #200 $finish;
  end
endmodule
