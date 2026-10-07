// ------------------------------------------------------------
// mac.sv — the PE's multiply-accumulate, with PING-PONG accumulators.
//
// PIPELINE: MAC_STAGES deep, and the depth is a real knob.
//   MAC_STAGES-1 operand register stages, then the accumulator.
// im2col_pkg derives DD_OFFSET = MAC_STAGES - 1 and TAIL_LEN from it,
// so re-pipelining this module is a config change rather than a
// silent breakage of the streaming contract.
//
// ------------------------------------------------------------
// WHY `*` AND NOT THE BOOTH RADIX-4 TREE
// ------------------------------------------------------------
// This module used to build the product by hand: a Booth radix-4
// encoder emitting exactly FOUR partial products, four sign-extending
// wired shifters and a 3:2 compressor tree (MAC/adder.sv, MAC/sla.sv,
// both deleted). That was hardwired to an 8-bit multiplier in three
// places, so ACT_W was un-parameterisable whatever the package said.
// An exact signed product is an exact signed product, so `*` is
// behaviour-identical and lets Genus pick the architecture.
//
// ------------------------------------------------------------
// PING-PONG: TWO BANKS, AND WHY IT COSTS NOTHING
// ------------------------------------------------------------
// A tile's accumulators used to be held in THREE places: this
// accumulator, a c_out latch per PE in array.sv, and a central
// `shadow` register in im2col_engine. The engine snapshotted the
// whole grid on collect_done and then wiped the array with a global
// `arr_clr`, and TAIL_LEN existed to give that wipe somewhere to
// happen -- 12 dead cycles on every tile at 4x4, growing as 2*DIM.
//
// Two banks per PE replace all three. Tile N accumulates into bank
// N%2 while the drain reads bank (N-1)%2, so the finished value holds
// itself and there is nothing to snapshot and nothing to clear:
//
//    2 * ROWS*COLS*ACC_W flops   (two banks)
//  vs  3 * ROWS*COLS*ACC_W flops (accumulator + latch + shadow)
//
// -- a NET SAVING of one full grid, 512 flops at 4x4 and 8192 at
// 16x16, plus the global arr_clr broadcast net disappears.
//
// ------------------------------------------------------------
// HOW THE BANK IS SELECTED, AND WHY THERE IS NO NEW BELT WIRE
// ------------------------------------------------------------
// The obvious implementation gives the belts a second shadow bit
// marking each tile's first element. It is not necessary: the
// data_done flag ALREADY rides the belts beside the data and is
// already forwarded PE to PE, so it arrives at every PE with exactly
// the operands' latency. Pipelining it to the accumulate stage and
// toggling the bank there is sufficient.
//
// Writing L = BELT_BASE + r + c for PE[r][c] and T for the cycle a
// tile's element 0 is pushed:
//
//   last real element (k = K-1)  reaches the accumulate stage at
//                                T + K + L + MAC_STAGES - 2
//   data_done (pushed at index K + DD_OFFSET - 1)   at
//                                T + K + L + DD_OFFSET + MAC_STAGES - 2
//   next tile's element 0        at
//                                T + K + TAIL_LEN + L + MAC_STAGES - 1
//
// The flip must land strictly after the first and no later than the
// third, which reduces to
//
//        DD_OFFSET > 0     and     TAIL_LEN >= DD_OFFSET - 1
//
// so the tail floor is DD_OFFSET-1 = 1, set by the MAC's own pipeline
// depth rather than by the mesh diameter. It no longer grows with the
// array. Getting to a tail of ZERO would need that extra belt bit and
// buys one cycle per tile (~0.2% here), which does not pay for the
// flops.
//
// On the flip cycle the bank is WRITTEN rather than accumulated, so
// the new tile starts from its own first product. At TAIL_LEN = 1 the
// flip cycle IS the next tile's first accumulate; at larger TAIL_LEN
// it lands on a tail zero and the bank is simply zeroed early. One
// rule covers both.
// ------------------------------------------------------------
module mac #(
    parameter int ACT_W      = 2,
    parameter int ACC_W      = 32,
    parameter int MAC_STAGES = 3
) (
    input  wire                clk,
    input  wire                rst,
    input  wire                ce,       // 1 = advance, 0 = hold for a stall
    input  wire [ACT_W-1:0]    a,
    input  wire [ACT_W-1:0]    b,
    input  wire                dd_in,    // this PE's data-done flag, at its input
    input  wire                rd_phase, // which bank the drain is reading
    output wire [ACC_W-1:0]    result    // = acc[rd_phase]
);

  localparam int OPS    = MAC_STAGES - 1;   // operand stages ahead of the multiply
  localparam int PROD_W = 2 * ACT_W;

`ifndef SYNTHESIS
  initial begin
    if (MAC_STAGES < 2)
      $fatal(1, "mac: MAC_STAGES=%0d needs at least one operand stage plus \
the accumulator", MAC_STAGES);
    if (ACC_W < PROD_W)
      $fatal(1, "mac: ACC_W=%0d cannot even hold one %0dx%0d product",
             ACC_W, ACT_W, ACT_W);
  end
`endif

  // ── operand + flag pipeline ───────────────────────────────
  // The flag is pipelined to exactly the same depth as the operands,
  // which is what aligns the bank flip with the products.
  reg [ACT_W-1:0] a_pipe  [0:OPS-1];
  reg [ACT_W-1:0] b_pipe  [0:OPS-1];
  reg             dd_pipe [0:OPS-1];

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      for (int unsigned i = 0; i < OPS; i++) begin
        a_pipe[i]  <= '0;
        b_pipe[i]  <= '0;
        dd_pipe[i] <= 1'b0;
      end
    end else if (ce) begin
      a_pipe[0]  <= a;
      b_pipe[0]  <= b;
      dd_pipe[0] <= dd_in;
      for (int unsigned i = 1; i < OPS; i++) begin
        a_pipe[i]  <= a_pipe[i-1];
        b_pipe[i]  <= b_pipe[i-1];
        dd_pipe[i] <= dd_pipe[i-1];
      end
    end
  end

  // ── the multiply, sign-extended into the accumulator ──────
  wire signed [PROD_W-1:0] prod;
  wire signed [ACC_W-1:0]  prod_ext;

  assign prod     = $signed(a_pipe[OPS-1]) * $signed(b_pipe[OPS-1]);
  assign prod_ext = {{(ACC_W-PROD_W){prod[PROD_W-1]}}, prod};

  // ── ping-pong accumulators ────────────────────────────────
  // phase_acc is the bank THIS cycle's product belongs to: the flag
  // reaching the accumulate stage is exactly the tile boundary.
  reg                    phase_r;
  reg signed [ACC_W-1:0] acc [0:1];

  wire flip      = dd_pipe[OPS-1];
  wire phase_acc = phase_r ^ flip;

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      acc[0]  <= '0;
      acc[1]  <= '0;
      phase_r <= 1'b0;
    end else if (ce) begin
      phase_r <= phase_acc;
      // On the boundary the bank starts a NEW tile, so write rather
      // than accumulate. Off the boundary, accumulate as usual.
      if (flip) acc[phase_acc] <= prod_ext;
      else      acc[phase_acc] <= acc[phase_acc] + prod_ext;
    end
  end

  // The drain reads the bank the engine names. Tiles complete in
  // order, so that is the parity of the tile being drained -- a
  // GLOBAL choice, even though each PE flips at its own staggered
  // instant, because a tile's parity is the same at every PE.
  assign result = acc[rd_phase];

endmodule
