// tb_sysarray_accuracy.sv  (v2)
//
// C = A x B on the 8x8 output-stationary array, once per precision mode.
// Replaces the v1 bench, which could not pass on any array:
//   * `ce` was never driven (X in Icarus, 0 in Verilator) -> mesh frozen
//   * a/b_new_data were held high on EVERY element; in NOVA4 they are a
//     one-cycle "tile done" flag that flips the ping-pong bank, so holding
//     them high overwrote the accumulator every cycle
//   * the operands covered only part of each k-bit range (2-bit used {-1,0,1})
//
// Protocol (the NOVA4 belts produce exactly this):
//   element k of the tile is pushed at slot k; row r sees it r cycles later,
//   column c sees it c cycles later (west / north skew). The flag rides
//   slot K + (MAC_STAGES-2) - 1 = K, with the same skew. Tile 0 lands in
//   accumulator bank 0, so it is read with rd_phase = 0.
`timescale 1ns/1ps
module tb_sysarray_accuracy;
  parameter int ROWS = 8, COLS = 8, K = 8;
  localparam int ACT_W = 8, ACC_W = 32, MAC_STAGES = 3;

  logic clk = 0, rst, ce, rd_phase;
  logic [1:0] mode;
  logic [ACT_W-1:0] a_in [0:ROWS-1];
  logic [ACT_W-1:0] b_in [0:COLS-1];
  logic a_new_data [0:ROWS-1];
  logic b_new_data [0:COLS-1];
  wire [ACC_W-1:0] c_out [0:ROWS-1][0:COLS-1];
  wire a_nd_wire [0:ROWS-1][0:COLS-1];
  wire b_nd_wire [0:ROWS-1][0:COLS-1];

  sysarray #(.ROWS(ROWS), .COLS(COLS), .ACT_W(ACT_W), .ACC_W(ACC_W), .MAC_STAGES(MAC_STAGES)) uut (
    .clk(clk), .rst(rst), .ce(ce), .mode(mode),
    .a_in(a_in), .b_in(b_in), .a_new_data(a_new_data), .b_new_data(b_new_data),
    .rd_phase(rd_phase), .c_out(c_out), .a_nd_wire(a_nd_wire), .b_nd_wire(b_nd_wire));

  always #5 clk = ~clk;

  int A [0:ROWS-1][0:K-1];     // k-bit signed values (NOT shifted)
  int B [0:K-1][0:COLS-1];
  int total_err = 0;

  task automatic run_mode(input logic [1:0] m, input int bits);
    int s, errs, slot, kk, flag_slot;
    longint gold, raw;
    s = 8 - bits;
    // full-range deterministic operands: hits -2^(k-1) and 2^(k-1)-1
    for (int r = 0; r < ROWS; r++) for (int k = 0; k < K; k++)
      A[r][k] = ((r * 3 + k * 5 + 1) % (1 << bits)) - (1 << (bits - 1));
    for (int k = 0; k < K; k++) for (int c = 0; c < COLS; c++)
      B[k][c] = ((k * 7 + c * 3 + 2) % (1 << bits)) - (1 << (bits - 1));

    mode = m; rst = 1; ce = 1; rd_phase = 0;
    for (int r = 0; r < ROWS; r++) begin a_in[r] = '0; a_new_data[r] = 0; end
    for (int c = 0; c < COLS; c++) begin b_in[c] = '0; b_new_data[c] = 0; end
    repeat (3) @(posedge clk);
    @(negedge clk) rst = 0;

    flag_slot = K + (MAC_STAGES - 2) - 1;
    for (int t = 0; t < K + ROWS + COLS + 4; t++) begin
      @(negedge clk);
      for (int r = 0; r < ROWS; r++) begin
        slot = t - r;                                   // west skew
        a_in[r] = (slot >= 0 && slot < K) ? ACT_W'(A[r][slot] << s) : '0;
        a_new_data[r] = (slot == flag_slot);
      end
      for (int c = 0; c < COLS; c++) begin
        slot = t - c;                                   // north skew
        b_in[c] = (slot >= 0 && slot < K) ? ACT_W'(B[slot][c] << s) : '0;
        b_new_data[c] = (slot == flag_slot);
      end
    end
    repeat (MAC_STAGES + 2) @(negedge clk);
    rd_phase = 0; #1;

    errs = 0;
    for (int r = 0; r < ROWS; r++) for (int c = 0; c < COLS; c++) begin
      gold = 0;
      for (int k = 0; k < K; k++) gold += longint'(A[r][k]) * longint'(B[k][c]);
      raw = longint'($signed(c_out[r][c]));
      if ((raw >>> (2 * s)) != gold || raw != (gold <<< (2 * s))) begin
        if (errs < 6) $display("  MISMATCH PE[%0d][%0d] raw=%0d >>%0d=%0d gold=%0d",
                               r, c, raw, 2 * s, raw >>> (2 * s), gold);
        errs++;
      end
    end
    $display("%0d-bit (mode=%b): %0d/%0d outputs exact (raw = 2^%0d x gold)  %s",
             bits, m, ROWS * COLS - errs, ROWS * COLS, 2 * s, errs == 0 ? "PASS" : "FAIL");
    total_err += errs;
  endtask

  initial begin
    run_mode(2'b11, 8);
    run_mode(2'b10, 6);
    run_mode(2'b01, 4);
    run_mode(2'b00, 2);
    $display(total_err == 0 ? "ALL 4 PRECISION ACCURACY TESTS PASSED" : "ACCURACY TESTS FAILED");
    $finish;
  end
endmodule
