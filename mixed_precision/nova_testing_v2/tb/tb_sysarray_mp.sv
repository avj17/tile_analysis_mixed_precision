// ============================================================
// tb_sysarray_mp.sv — mixed-precision tile-stream bench (from NOVA4 tb/engine/mesh_equiv_tb.sv)
//
// WHY THIS REPLACED THE MITER
// ------------------------------------------------------------
// Through Phase 2 this bench was a MITER: it drove the live mesh and a
// frozen copy of the pre-parameterisation one (tb/engine/sysarray_ref.sv)
// from identical stimulus and compared them cycle for cycle. That was
// exactly right for a change that was supposed to alter nothing --
// Booth radix-4 becoming a `*`, and the literal 4s becoming ROWS/COLS.
//
// Ping-pong accumulators deliberately change what the mesh IS. There
// is no per-PE c_out latch any more, there is no global clear, and a
// finished tile is held in the inactive accumulator bank instead of
// being snapshotted. A bit-for-bit comparison against the old mesh is
// no longer a meaningful question, so the reference has been retired
// and this bench now checks the thing that actually matters:
//
//   for a stream of back-to-back tiles, does reading bank[tile % 2]
//   yield exactly the dot products that tile's operands imply?
//
// It computes the expected sums itself, so it is stronger than a
// comparison against another RTL implementation: both could be wrong
// in the same way.
//
// WHAT IT STRESSES
//   * back-to-back tiles with NO gap beyond TAIL_LEN, which is the
//     whole point of ping-pong
//   * TAIL_LEN at its floor, where the bank flip and the next tile's
//     first accumulate land on the SAME cycle
//   * random tile lengths, so tile boundaries land at every phase
//   * random ce deassertion, i.e. stall bubbles mid-tile
//   * that the bank being drained is not disturbed while the other
//     one is being written
//
// +TAIL=<n> overrides the tail length so the floor can be tested
// directly. +NTILES=<n> sets how many tiles to stream.
// ============================================================
`timescale 1ns/1ps

module tb_sysarray_mp;
  // Standalone: the NOVA4 package constants for the 8x8w design point,
  // inlined so this bench runs with only mac.sv, pe.sv and array.sv.
  parameter int ROWS       = 8;
  parameter int COLS       = 8;
  localparam int ACT_W      = 8;
  localparam int ACC_W      = 32;
  localparam int MAC_STAGES = 3;
  localparam int BELT_BASE  = 1;               // any value >= 0 works here
  localparam int DD_OFFSET  = MAC_STAGES - 2;  // flag slot after last element
  localparam int TAIL_LEN   = 1;

  localparam int MAXK   = 48;
  localparam int L_MAX  = int'(BELT_BASE) + int'(ROWS) - 1 + int'(COLS) - 1;

  // THE BANK-REUSE DEADLINE.
  // Tile t's result must be read before tile t+1's flip reuses that
  // bank -- the parity repeats every two tiles. Tile t is readable
  // from slot t_dd[t] + L_MAX + 1 and the earliest PE (L = BELT_BASE)
  // overwrites it at t_dd[t+1] + BELT_BASE + 2, so the stream needs
  //
  //     K_next >= L_MAX - TAIL - BELT_BASE - 1
  //
  // This is the mesh-side statement of exactly the deadline the engine
  // already asserts as its drain overrun (TILE_ELEMS <= K + TAIL_LEN);
  // generating tiles shorter than this would be generating illegal
  // stimulus, not finding a bug. At the shipped TAIL_LEN it is no
  // restriction at all; at the tail floor it bites, which is precisely
  // why the wide drain and the backpressure are the next phase.
  int MINK;

  int NTILES = 400;
  int TAIL   = int'(TAIL_LEN);

  logic clk = 1'b0, rst, ce;
  always #5 clk = ~clk;

  // ── mesh under test ───────────────────────────────────────
  logic [ACT_W-1:0] a_in [0:ROWS-1];
  logic [ACT_W-1:0] b_in [0:COLS-1];
  logic             a_nd [0:ROWS-1];
  logic             b_nd [0:COLS-1];
  logic             rd_phase;
  logic [1:0]       mode;
  int KB = 8, JUNK = 0;   // +KBITS=<8|6|4|2>  +JUNK=1 random LSBs

  wire  [ACC_W-1:0] c_out [0:ROWS-1][0:COLS-1];   // wire, not logic: Icarus needs it
  wire              a_ndw [0:ROWS-1][0:COLS-1];
  wire              b_ndw [0:ROWS-1][0:COLS-1];

  // The belts are NOT instantiated here: this bench drives the mesh's
  // west and north edges directly, so the operands for PE[r][c] have
  // to be applied with the stagger the belts would have produced.
  // That is what a_dly / b_dly below do.
  sysarray #(.ROWS(int'(ROWS)), .COLS(int'(COLS)), .ACT_W(int'(ACT_W)),
             .ACC_W(int'(ACC_W)), .MAC_STAGES(int'(MAC_STAGES))) u_mesh (
      .clk(clk), .rst(rst), .ce(ce),
`ifndef NO_MODE
      .mode(mode),
`endif
      .a_in(a_in), .b_in(b_in),
      .a_new_data(a_nd), .b_new_data(b_nd),
      .rd_phase(rd_phase),
      .c_out(c_out), .a_nd_wire(a_ndw), .b_nd_wire(b_ndw));

  // ── the tile stream, precomputed ──────────────────────────
  localparam int MAXT = 2000;
  localparam int MAXC = MAXT * (MAXK + 40) + 64;

  int  t_k    [0:MAXT-1];       // K of each tile
  int  t_start[0:MAXT-1];       // push cycle of its element 0
  int  t_dd   [0:MAXT-1];       // push cycle its data_done rides
  longint expect_c [0:MAXT-1][0:ROWS-1][0:COLS-1];

  // per push slot: which tile, which k, and whether real
  int  s_tile [0:MAXC-1];
  int  s_k    [0:MAXC-1];
  bit  s_real [0:MAXC-1];
  bit  s_dd   [0:MAXC-1];

  logic signed [ACT_W-1:0] Amat [0:MAXT-1][0:ROWS-1][0:MAXK-1];
  logic signed [ACT_W-1:0] Bmat [0:MAXT-1][0:COLS-1][0:MAXK-1];

  // ── the seed is an INPUT, and it is always reported ─────
  // This was a hard-coded constant, which made the bench
  // deterministic -- good -- but also meant it explored exactly one
  // stream forever, and that a failure found by changing it could not
  // be handed to anyone. +SEED=<n> varies it and the banner prints
  // whichever was used, so a failing run is reproducible from its own
  // log rather than from whoever ran it.
  //
  // The default is unchanged, so the regression keeps checking the
  // same stream it always has.
  int unsigned seed = 32'hC0FFEE11;
  initial begin
    void'($value$plusargs("SEED=%d", seed));
    $display("mesh_equiv_tb: seed=%0d (0x%08h)", seed, seed);
  end

  function automatic int unsigned rnd();
    rnd  = $urandom(seed);
    seed = seed + 32'h9E37_79B9;
  endfunction


  logic [7:0] MASK = 8'hFF;
  function automatic logic [7:0] gen_op();
    int v; logic [7:0] byt;
    v   = int'(rnd() % (1 << KB)) - (1 << (KB-1));
    byt = 8'(v << (8-KB));
    if (JUNK) byt = byt | 8'(rnd() & ((1 << (8-KB)) - 1));
    return byt;
  endfunction

  int total_push = 0;
  int errs = 0, checked = 0, stalls = 0;

  task automatic build_stream();
    int c; int K;
    c = 0;
    for (int t = 0; t < NTILES; t++) begin
      K = MINK + (rnd() % (MAXK - MINK + 1));
      t_k[t] = K; t_start[t] = c;
      for (int r = 0; r < ROWS; r++)
        for (int k = 0; k < K; k++) Amat[t][r][k] = gen_op();
      for (int cc = 0; cc < COLS; cc++)
        for (int k = 0; k < K; k++) Bmat[t][cc][k] = gen_op();
      for (int r = 0; r < ROWS; r++)
        for (int cc = 0; cc < COLS; cc++) begin
          expect_c[t][r][cc] = 0;
          for (int k = 0; k < K; k++)
            expect_c[t][r][cc] += longint'($signed(Amat[t][r][k] & MASK))
                                * longint'($signed(Bmat[t][cc][k] & MASK));
        end
      for (int k = 0; k < K; k++) begin
        s_tile[c] = t; s_k[c] = k; s_real[c] = 1'b1; c++;
      end
      for (int z = 0; z < TAIL; z++) begin
        s_tile[c] = t; s_k[c] = 0; s_real[c] = 1'b0; c++;
      end
      // data_done rides DD_OFFSET-1 slots after the last real element.
      // At the tail floor that slot belongs to the NEXT tile's data,
      // which is fine: the flag is its own wire.
      t_dd[t] = t_start[t] + K + int'(DD_OFFSET) - 1;
    end
    total_push = c;
    for (int i = 0; i < total_push; i++) s_dd[i] = 1'b0;
    for (int t = 0; t < NTILES; t++)
      if (t_dd[t] < total_push) s_dd[t_dd[t]] = 1'b1;
  endtask

  // ── drive ─────────────────────────────────────────────────
  // Operands for PE[r][c] must arrive with the belts' stagger, so a
  // value destined for row r is applied (BELT_BASE + r) cycles after
  // its push slot, and column c likewise. Applying the slot index
  // minus that offset reproduces it.
  int push_idx = 0;
  int cyc = 0;

  function automatic int slot_for(input int lane_delay);
    slot_for = push_idx - lane_delay;
  endfunction

  task automatic drive_edges();
    int sl; int t; int k;
    for (int r = 0; r < ROWS; r++) begin
      sl = push_idx - (int'(BELT_BASE) + r);
      if (sl >= 0 && sl < total_push) begin
        t = s_tile[sl]; k = s_k[sl];
        a_in[r] = s_real[sl] ? Amat[t][r][k] : '0;
        a_nd[r] = s_dd[sl];
      end else begin
        a_in[r] = '0; a_nd[r] = 1'b0;
      end
    end
    for (int c2 = 0; c2 < COLS; c2++) begin
      sl = push_idx - (int'(BELT_BASE) + c2);
      if (sl >= 0 && sl < total_push) begin
        t = s_tile[sl]; k = s_k[sl];
        b_in[c2] = s_real[sl] ? Bmat[t][c2][k] : '0;
        b_nd[c2] = s_dd[sl];
      end else begin
        b_in[c2] = '0; b_nd[c2] = 1'b0;
      end
    end
  endtask

  // ── expected completion schedule ──────────────────────────
  // collect_done for tile t asserts (L_MAX + 1) cycles after its
  // data_done slot is applied at the west/north edge. The bench
  // tracks that in PUSH-SLOT space and checks one slot later still,
  // which is comfortably inside the bank's validity window (a full
  // tile period).
  int check_at [0:MAXT-1];

  initial begin
    if (!$value$plusargs("NTILES=%d", NTILES)) NTILES = 400;
    if (!$value$plusargs("TAIL=%d",   TAIL))   TAIL   = int'(TAIL_LEN);
    if (NTILES > MAXT) NTILES = MAXT;
    void'($value$plusargs("KBITS=%d", KB));
    void'($value$plusargs("JUNK=%d", JUNK));
    case (KB) 8: begin mode = 2'b11; MASK = 8'hFF; end
              6: begin mode = 2'b10; MASK = 8'hFC; end
              4: begin mode = 2'b01; MASK = 8'hF0; end
              default: begin mode = 2'b00; MASK = 8'hC0; end endcase
`ifdef NO_MODE
    MASK = 8'hFF;   // mesh has no gate: expected = plain product
`endif
    $display("tb_sysarray_mp: k=%0d mode=%b junk_lsbs=%0d  ROWS=%0d COLS=%0d", KB, mode, JUNK, ROWS, COLS);
    // Bank-reuse deadline: the check must land before tile t+1's flip
    // reuses this bank at the EARLIEST PE (L = BELT_BASE), which is at
    // t_dd[t+1] + BELT_BASE + (MAC_STAGES-1). Solving against check_at
    // above gives the shortest legal successor tile.
    MINK = L_MAX - int'(DD_OFFSET) - TAIL - int'(BELT_BASE) + 1;
    if (MINK < 1) MINK = 1;
    build_stream();
    // When is tile t's bank readable? Derive it from the LAST REAL
    // ELEMENT, not from the flag slot -- the flag's position moves
    // with DD_OFFSET, and anchoring to it silently goes one cycle wrong
    // the moment DD_OFFSET changes (which ping-pong just did, 2 -> 1).
    //
    //   last real slot        = t_dd - DD_OFFSET
    //   its accumulate        = + L + (MAC_STAGES-1)
    //   readable one later    = + 1
    // worst case is the far corner, L = L_MAX.
    for (int t = 0; t < NTILES; t++)
      check_at[t] = t_dd[t] - int'(DD_OFFSET) + L_MAX + int'(MAC_STAGES);

    rst = 1'b1; ce = 1'b1; rd_phase = 1'b0;
    for (int r = 0; r < ROWS; r++) begin a_in[r] = '0; a_nd[r] = 1'b0; end
    for (int c2 = 0; c2 < COLS; c2++) begin b_in[c2] = '0; b_nd[c2] = 1'b0; end
    repeat (4) @(posedge clk);
    rst = 1'b0;

    // Walk the push schedule. push_idx only advances when ce is high,
    // which is exactly what the engine's arr_ce does to belts and mesh
    // together.
    while (push_idx < total_push + L_MAX + 8) begin
      @(negedge clk);
      ce = ((rnd() % 16) != 0);
      if (!ce) stalls++;
      drive_edges();
      @(posedge clk);
      if (ce) push_idx++;
    end

    $display("MESH MP CHECK k=%0d %s  (%0d tiles, %0d checks, %0d stall cycles, TAIL=%0d, K>=%0d)",
             KB, errs == 0 ? "PASSED" : "FAILED", NTILES, checked, stalls, TAIL, MINK);
    if (errs != 0) $display("  %0d mismatches", errs);
    $finish;
  end

  // Check each tile the cycle after its bank is final, reading the
  // bank its parity says it landed in.
  int next_t = 0;
  always @(negedge clk) begin
    if (!rst && next_t < NTILES && push_idx == check_at[next_t]) begin
      rd_phase = next_t[0];
      #1;
      for (int r = 0; r < ROWS; r++)
        for (int c2 = 0; c2 < COLS; c2++) begin
          checked++;
          if ($signed(c_out[r][c2]) !== ACC_W'(expect_c[next_t][r][c2])) begin
            if (errs < 12)
              $display("MISMATCH tile %0d PE[%0d][%0d]: got %0d expected %0d",
                       next_t, r, c2, $signed(c_out[r][c2]),
                       expect_c[next_t][r][c2]);
            errs++;
          end
        end
      next_t++;
    end
  end

endmodule
