module pe #(
    parameter int ACT_W      = 8,   // PERMANENTLY LOCKED TO 8
    parameter int ACC_W      = 32,
    parameter int MAC_STAGES = 3
) (
    input  wire                clk,
    input  wire                rst,
    input  wire                ce,
    input  wire [1:0]          mode,    // ADDED: Mode routing
    input  wire [ACT_W-1:0]    a_in,
    input  wire [ACT_W-1:0]    b_in,
    input  wire                dd_in,
    input  wire                rd_phase,
    
    output wire [ACT_W-1:0]    a_out,
    output wire [ACT_W-1:0]    b_out,
    output wire                dd_out,
    output wire [ACC_W-1:0]    c_out
);

  // Systolic forwarding registers
  reg [ACT_W-1:0] a_reg;
  reg [ACT_W-1:0] b_reg;
  reg             dd_reg;

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      a_reg  <= '0;
      b_reg  <= '0;
      dd_reg <= 1'b0;
    end else if (ce) begin
      a_reg  <= a_in;
      b_reg  <= b_in;
      dd_reg <= dd_in;
    end
  end

  assign a_out  = a_reg;
  assign b_out  = b_reg;
  assign dd_out = dd_reg;

  wire [ACC_W-1:0] c;
  
  mac #(.ACT_W(ACT_W), .ACC_W(ACC_W), .MAC_STAGES(MAC_STAGES)) mac_inst (
      .clk      (clk),
      .rst      (rst),
      .ce       (ce),
      .mode     (mode),    // ADDED: Pass mode to MAC
      .a        (a_in),
      .b        (b_in),
      .dd_in    (dd_in),
      .rd_phase (rd_phase),
      .result   (c)
  );

  assign c_out = c;

endmodule