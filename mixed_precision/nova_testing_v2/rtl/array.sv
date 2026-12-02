// ------------------------------------------------------------
// array.sv — the ROWS x COLS output-stationary systolic mesh.
//
// Operands enter on the west edge (a_in, one per ROW: the weights)
// and the north edge (b_in, one per COLUMN: the activations) and
// march east and south one PE per cycle. Each PE accumulates the
// products it sees, so PE[r][c] holds the dot product of filter r
// with patch c -- output-stationary: nothing partial is ever spilled.
//
// A per-PE c_out latch captures the finished accumulator when that
// PE's own new-data flag arrives, which is what lets the engine read
// the whole tile in parallel one cycle later.
//
// ------------------------------------------------------------
// PARAMETERISED IN PLACE, DELIBERATELY
// ------------------------------------------------------------
// This file used to be literal 4x4: [0:3] on every port, four
// hardcoded `for (r = 0; r < 4; ...)` generate bounds, and [7:0] /
// [31:0] instead of the package's ACT_W / ACC_W. It was rewritten in
// place rather than left alongside a second parameterised mesh,
// because a second mesh would mean the 9/9 golden regression exercises
// code that no larger configuration ever runs. In place, that
// regression is a regression on the mesh EVERY configuration uses.
//
// What makes that safe is tb/engine/mesh_equiv_tb.sv: it drives this
// mesh and a frozen copy of the old one (tb/engine/sysarray_ref.sv)
// from identical random stimulus -- including mid-stream resets and
// stall cycles -- and compares every accumulator and both flag grids
// on every cycle.
//
// `int`, not `int unsigned`, on the parameters: a genvar is a SIGNED
// integer, so an unsigned bound turns `r < ROWS` into an unsigned
// comparison (VER-318). This is the same reason the DIM loop bounds
// elsewhere in the design are written int'(DIM).
// ------------------------------------------------------------
module sysarray #(
    parameter int ROWS       = 4,
    parameter int COLS       = 4,
    parameter int ACT_W      = 8,
    parameter int ACC_W      = 32,
    parameter int MAC_STAGES = 3
) (
    input  wire              clk,
    input  wire              rst,        // also carries the engine's arr_clr
    input  wire              ce,         // clock-enable: freezes the mesh
    input  wire [1:0]        mode,       // precision: 11=INT8 10=INT6 01=INT4 00=INT2
    input  wire [ACT_W-1:0]  a_in       [0:ROWS-1],
    input  wire [ACT_W-1:0]  b_in       [0:COLS-1],
    input  wire              a_new_data [0:ROWS-1],
    input  wire              b_new_data [0:COLS-1],
    // Which accumulator bank the drain is reading. Global, because a
    // tile's parity is the same at every PE even though each PE flips
    // at its own staggered instant.
    input  wire              rd_phase,
    output wire [ACC_W-1:0]  c_out      [0:ROWS-1][0:COLS-1],
    output wire              a_nd_wire  [0:ROWS-1][0:COLS-1],
    output wire              b_nd_wire  [0:ROWS-1][0:COLS-1]
);

  wire [ACT_W-1:0] a_wire [0:ROWS-1][0:COLS-1];
  wire [ACT_W-1:0] b_wire [0:ROWS-1][0:COLS-1];
  wire [ACC_W-1:0] c_wire [0:ROWS-1][0:COLS-1];

  genvar r, c;
  generate
    for (r = 0; r < ROWS; r = r + 1) begin : row
      for (c = 0; c < COLS; c = c + 1) begin : col
        pe #(.ACT_W(ACT_W), .ACC_W(ACC_W), .MAC_STAGES(MAC_STAGES)) pe_inst (
            .clk            (clk),
            .rst            (rst),
            .ce             (ce),
            .mode           (mode),
            .a_in           (c == 0 ? a_in[r]        : a_wire[r][c-1]),
            .b_in           (r == 0 ? b_in[c]        : b_wire[r-1][c]),
            .a_new_data_in  (c == 0 ? a_new_data[r]  : a_nd_wire[r][c-1]),
            .b_new_data_in  (r == 0 ? b_new_data[c]  : b_nd_wire[r-1][c]),
            .rd_phase       (rd_phase),
            .a_out          (a_wire[r][c]),
            .b_out          (b_wire[r][c]),
            .a_new_data_out (a_nd_wire[r][c]),
            .b_new_data_out (b_nd_wire[r][c]),
            .c              (c_wire[r][c])
        );
      end
    end
  endgenerate

  // ── the c_out latch is GONE ───────────────────────────────
  // There used to be a per-PE register here capturing the accumulator
  // when that PE's own new-data flag arrived, so the engine could read
  // a stable grid one cycle later and then wipe the array. With
  // ping-pong accumulators the INACTIVE BANK *is* that hold: it keeps
  // the finished tile for a full tile period while the other bank
  // takes the next one. So the latch, the global arr_clr broadcast and
  // the engine's central `shadow` register all disappear together --
  // three copies of every accumulator become two.
  genvar rr, cc;
  generate
    for (rr = 0; rr < ROWS; rr = rr + 1) begin : cbuf_row
      for (cc = 0; cc < COLS; cc = cc + 1) begin : cbuf_col
        assign c_out[rr][cc] = c_wire[rr][cc];
      end
    end
  endgenerate

endmodule
