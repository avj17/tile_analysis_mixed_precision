module mac #(
    parameter int ACT_W      = 8,   // PERMANENTLY LOCKED TO 8
    parameter int ACC_W      = 32,
    parameter int MAC_STAGES = 3
) (
    input  wire                clk,
    input  wire                rst,
    input  wire                ce,
    input  wire [1:0]          mode,     // 2'b11=8b, 2'b10=6b, 2'b01=4b, 2'b00=2b
    input  wire [ACT_W-1:0]    a,
    input  wire [ACT_W-1:0]    b,
    input  wire                dd_in,
    input  wire                rd_phase,
    output wire [ACC_W-1:0]    result
);

  localparam int PROD_W = 2 * ACT_W;

  // OPERAND ISOLATION (DATA GATING) MASK
  reg [ACT_W-1:0] mask;
  always @(*) begin
    case(mode)
      2'b11: mask = 8'b1111_1111; // 8-bit: all bits active
      2'b10: mask = 8'b1111_1100; // 6-bit: top 6 active, bottom 2 gated
      2'b01: mask = 8'b1111_0000; // 4-bit: top 4 active, bottom 4 gated
      2'b00: mask = 8'b1100_0000; // 2-bit: top 2 active, bottom 6 gated
      default: mask = 8'b1111_1111;
    endcase
  end

  // Apply the AND-gate mask before the registers to stop flip-flops from toggling
  wire [ACT_W-1:0] a_gated = a & mask;
  wire [ACT_W-1:0] b_gated = b & mask;

  // 1D Pipeline registers
  reg [ACT_W-1:0] a_pipe0, a_pipe1;
  reg [ACT_W-1:0] b_pipe0, b_pipe1;
  reg             dd_pipe0, dd_pipe1;

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      a_pipe0  <= '0; a_pipe1  <= '0;
      b_pipe0  <= '0; b_pipe1  <= '0;
      dd_pipe0 <= 1'b0; dd_pipe1 <= 1'b0;
    end else if (ce) begin
      a_pipe0  <= a_gated;
      b_pipe0  <= b_gated;
      dd_pipe0 <= dd_in;
      a_pipe1  <= a_pipe0;
      b_pipe1  <= b_pipe0;
      dd_pipe1 <= dd_pipe0;
    end
  end

  // The fixed 8x8 Multiplier 
  wire signed [PROD_W-1:0] prod;
  wire signed [ACC_W-1:0]  prod_ext;

  assign prod     = $signed(a_pipe1) * $signed(b_pipe1);
  assign prod_ext = {{(ACC_W-PROD_W){prod[PROD_W-1]}}, prod};

  // 32-bit Ping-Pong Accumulator
  reg                    phase_r;
  reg signed [ACC_W-1:0] acc0;
  reg signed [ACC_W-1:0] acc1;

  wire flip      = dd_pipe1;
  wire phase_acc = phase_r ^ flip;

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      acc0    <= '0; acc1    <= '0;
      phase_r <= 1'b0;
    end else if (ce) begin
      phase_r <= phase_acc;
      if (phase_acc == 1'b0) begin
        if (flip) acc0 <= prod_ext;
        else      acc0 <= acc0 + prod_ext;
      end else begin
        if (flip) acc1 <= prod_ext;
        else      acc1 <= acc1 + prod_ext;
      end
    end
  end

  assign result = rd_phase ? acc1 : acc0;

endmodule