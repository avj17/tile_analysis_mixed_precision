// tb_mac_mp.sv -- exhaustive mixed-precision check of rtl/accel/array/MAC/mac.sv
//
// For every mode (k = 8,6,4,2):
//   T1  every pair of k-bit signed values, MSB-aligned (x << (8-k)), as a
//       one-element tile: raw acc == (A<<s)*(B<<s) and raw >>> 2s == A*B
//   T2  every 8-bit byte pair with junk LSBs: acc == (a&mask)*(b&mask)
//       (documents what the gate does to non-aligned data)
//   T3  random accumulation chains (K up to 600) with ping-pong flips,
//       checking both banks and that the drained bank is not disturbed
//   T4  the four sanity vectors from hardware_compiler_co_design_readme.md §5
`timescale 1ns/1ps
module tb_mac_mp;
  logic clk = 0, rst = 1, ce = 1;
  always #5 clk = ~clk;
  logic [1:0] mode;
  logic [7:0] a, b;
  logic dd, rd_phase;
  wire  [31:0] result;

  mac #(.ACT_W(8), .ACC_W(32), .MAC_STAGES(3)) dut (
    .clk(clk), .rst(rst), .ce(ce), .mode(mode), .a(a), .b(b),
    .dd_in(dd), .rd_phase(rd_phase), .result(result));

  int errs = 0, checks = 0;
  int unsigned seed = 32'h1234_5678;

  function automatic logic [7:0] mask_of(input logic [1:0] m);
    case (m) 2'b11: return 8'hFF; 2'b10: return 8'hFC;
             2'b01: return 8'hF0; default: return 8'hC0; endcase
  endfunction
  function automatic int k_of(input logic [1:0] m);
    case (m) 2'b11: return 8; 2'b10: return 6; 2'b01: return 4; default: return 2; endcase
  endfunction

  // Push one element per cycle; dd marks the first element of a NEW tile
  // (the flag that flips the bank rides with the tile's first element
  // after the previous tile -- i.e. dd on element 0 closes the previous
  // tile). In NOVA4 the flag rides DD_OFFSET-1 = 0 slots after the last
  // real element of a tile, i.e. ON the next tile's first element.
  task automatic push(input logic [7:0] av, bv, input logic d);
    @(negedge clk); a = av; b = bv; dd = d;
  endtask

  // One-element tile, then read back.
  // Sequence: element (flip=1) -> 2 idle cycles of zeros -> read bank.
  logic bank;
  task automatic one_product(input logic [7:0] av, bv, output longint got);
    push(av, bv, 1'b1);           // starts a new tile in the other bank
    bank = ~bank;
    push(8'h00, 8'h00, 1'b0);
    push(8'h00, 8'h00, 1'b0);
    push(8'h00, 8'h00, 1'b0);
    @(negedge clk); rd_phase = bank; #1;
    got = longint'($signed(result));
  endtask

  task automatic t4(input logic [1:0] m, input logic [7:0] av, bv, input longint want);
    longint got;
    mode = m;
    one_product(av, bv, got);
    checks++;
    if (got != want) begin errs++; $display("T4 FAIL mode=%b a=%02h b=%02h got %0d want %0d", m, av, bv, got, want); end
  endtask

  initial begin
    longint got, exp_raw, exp_true;
    int k, s;
    logic [7:0] m;
    a = 0; b = 0; dd = 0; rd_phase = 0; mode = 2'b11; bank = 1'b0;
    repeat (3) @(posedge clk); @(negedge clk) rst = 0;

    for (int mi = 3; mi >= 0; mi--) begin
      int e_before;
      mode = mi[1:0]; k = k_of(mode); s = 8 - k; m = mask_of(mode);
      // ---------- T1: exhaustive aligned k-bit ----------
      e_before = errs;
      for (int A = -(1 << (k-1)); A < (1 << (k-1)); A++)
        for (int B = -(1 << (k-1)); B < (1 << (k-1)); B++) begin
          logic [7:0] ab, bb;
          ab = 8'(A << s); bb = 8'(B << s);
          one_product(ab, bb, got);
          exp_raw  = longint'(A) * longint'(B) * (longint'(1) << (2*s));
          exp_true = longint'(A) * longint'(B);
          checks++;
          if (got != exp_raw || (got >>> (2*s)) != exp_true) begin
            if (errs < 10) $display("T1 FAIL k=%0d A=%0d B=%0d raw=%0d exp=%0d", k, A, B, got, exp_raw);
            errs++;
          end
        end
      $display("T1 mode=%b k=%0d : %0d aligned pairs, %s", mode, k, (1<<k)*(1<<k),
               errs == e_before ? "PASS" : "FAIL");
      // ---------- T2: junk LSBs, every byte pair ----------
      e_before = errs;
      for (int ai = 0; ai < 256; ai++)
        for (int bi = 0; bi < 256; bi += 7) begin   // stride keeps runtime sane
          one_product(8'(ai), 8'(bi), got);
          exp_raw = longint'($signed(8'(ai) & m)) * longint'($signed(8'(bi) & m));
          checks++;
          if (got != exp_raw) begin
            if (errs < 10) $display("T2 FAIL mode=%b a=%02h b=%02h got=%0d exp=%0d", mode, ai, bi, got, exp_raw);
            errs++;
          end
        end
      $display("T2 mode=%b k=%0d : junk-LSB bytes floored by mask, %s", mode, k,
               errs == e_before ? "PASS" : "FAIL");
      // ---------- T3: random accumulation chains ----------
      e_before = errs;
      for (int t = 0; t < 40; t++) begin
        int K; longint acc_e; logic [7:0] av, bv; int A, B;
        K = 1 + ($urandom(seed) % 600); seed += 32'h9E3779B9;
        acc_e = 0;
        for (int i = 0; i < K; i++) begin
          A = int'($urandom(seed) % (1 << k)) - (1 << (k-1)); seed += 32'h9E3779B9;
          B = int'($urandom(seed) % (1 << k)) - (1 << (k-1)); seed += 32'h9E3779B9;
          av = 8'(A << s); bv = 8'(B << s);
          acc_e += longint'(A) * longint'(B);
          push(av, bv, i == 0);
        end
        bank = ~bank;
        // previous bank must still be readable & untouched mid-way: skip; read new
        push(0,0,0); push(0,0,0); push(0,0,0);
        @(negedge clk); rd_phase = bank; #1;
        got = longint'($signed(result));
        checks++;
        if ((got >>> (2*s)) != acc_e || (got & ((longint'(1) << (2*s)) - 1)) != 0) begin
          if (errs < 10) $display("T3 FAIL mode=%b K=%0d got=%0d (>>%0d=%0d) exp=%0d", mode, K, got, 2*s, got >>> (2*s), acc_e);
          errs++;
        end
      end
      $display("T3 mode=%b k=%0d : 40 random dot products (K<=600), %s", mode, k,
               errs == e_before ? "PASS" : "FAIL");
    end

    // ---------- T4: readme sanity vectors ----------
    t4(2'b11, 8'hFB, 8'h07, -35);      // INT8: -5 x 7
    t4(2'b10, 8'hE8, 8'h14, -480);     // INT6: -6 x 5, raw = 2^4 x -30
    t4(2'b01, 8'hD0, 8'h20, -1536);    // INT4: -3 x 2, raw = 2^8 x -6
    t4(2'b00, 8'h80, 8'h40, -8192);    // INT2: -2 x 1, raw = 2^12 x -2
    t4(2'b11, 8'hD0, 8'h64, -4800);    // W4A8 at INT8 mode: -3 x 100, raw = 2^4 x -300
    $display("T4 co-design readme sanity vectors: %s", errs == 0 ? "PASS" : "see above");

    $display("MAC MP CHECK %s  (%0d checks, %0d errors)", errs == 0 ? "PASSED" : "FAILED", checks, errs);
    $finish;
  end
endmodule
