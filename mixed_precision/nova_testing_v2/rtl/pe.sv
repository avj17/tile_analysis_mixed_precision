// ------------------------------------------------------------
// pe.sv — Processing Element.
//
// One MAC plus the forwarding registers that pass operands and the
// new-data flags on to the next PE. The forwarding registers are what
// make the mesh systolic: an operand entering column 0 reaches column
// c after c hops, which combined with the belts' +i stagger is what
// makes A[r][k] and B[c][k] meet at PE[r][c] when pushed on the same
// cycle. See the alignment derivation in im2col_pkg.
//
// Widths are parameters rather than the literal [7:0]/[31:0] this
// file used to carry. It no longer imports nova_pkg -- it never used
// anything from it, and staying package-free keeps it usable in any
// compile order (tb/engine/Makefile lists the array before the
// packages).
// ------------------------------------------------------------
module pe #(
    parameter int ACT_W      = 8,
    parameter int ACC_W      = 32,
    parameter int MAC_STAGES = 3
) (
    input  wire                clk,
    input  wire                rst,
    input  wire                ce,     // freezes PE + MAC on a stall bubble
    input  wire [1:0]          mode,
    input  wire [ACT_W-1:0]    a_in,
    input  wire [ACT_W-1:0]    b_in,
    input  wire                a_new_data_in,
    input  wire                b_new_data_in,
    input  wire                rd_phase,      // which accumulator bank to read out
    output wire [ACC_W-1:0]    c,
    output reg  [ACT_W-1:0]    a_out,
    output reg  [ACT_W-1:0]    b_out,
    output reg                 a_new_data_out,
    output reg                 b_new_data_out
);

  // The data-done flag is what flips the MAC's accumulator bank. It is
  // taken from the PE's INPUT (not its registered output) so it lines
  // up with the operands arriving on the same cycle, and ORed across
  // both belts exactly as the old c_out latch condition was -- the two
  // arrive together by the belts' construction, so either would do.
  wire dd_in = a_new_data_in | b_new_data_in;

  mac #(.ACT_W(ACT_W), .ACC_W(ACC_W), .MAC_STAGES(MAC_STAGES)) mac_inst (
      .clk      (clk),
      .rst      (rst),
      .ce       (ce),
      .mode     (mode),
      .a        (a_in),
      .b        (b_in),
      .dd_in    (dd_in),
      .rd_phase (rd_phase),
      .result   (c)
  );

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      a_out          <= '0;
      b_out          <= '0;
      a_new_data_out <= 1'b0;
      b_new_data_out <= 1'b0;
    end else if (ce) begin
      a_out          <= a_in;
      b_out          <= b_in;
      a_new_data_out <= a_new_data_in;
      b_new_data_out <= b_new_data_in;
    end
  end

endmodule
