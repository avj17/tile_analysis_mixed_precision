module sysarray #(
    parameter int ROWS       = 8,
    parameter int COLS       = 8,
    parameter int ACT_W      = 8,   // PERMANENTLY LOCKED TO 8
    parameter int ACC_W      = 32,
    parameter int MAC_STAGES = 3
) (
    input  wire              clk,
    input  wire              rst,
    input  wire              ce,
    input  wire [1:0]        mode,      // ADDED: Global mode signal
    
    input  wire [ACT_W-1:0]  a_in       [0:ROWS-1],
    input  wire [ACT_W-1:0]  b_in       [0:COLS-1],
    input  wire              a_new_data [0:ROWS-1],
    input  wire              b_new_data [0:COLS-1],
    input  wire              rd_phase,
    
    output wire [ACC_W-1:0]  c_out      [0:ROWS-1][0:COLS-1],
    output wire              a_nd_wire  [0:ROWS-1][0:COLS-1],
    output wire              b_nd_wire  [0:ROWS-1][0:COLS-1]
);

  wire [ACT_W-1:0] a_wire  [0:ROWS-1][0:COLS];
  wire [ACT_W-1:0] b_wire  [0:ROWS][0:COLS-1];
  wire             dd_wire [0:ROWS][0:COLS-1];

  genvar r, c;
  generate
    for (r = 0; r < ROWS; r = r + 1) begin : row
      assign a_wire[r][0] = a_in[r];
      
      for (c = 0; c < COLS; c = c + 1) begin : col
        if (r == 0) begin
          assign b_wire[0][c] = b_in[c];
          assign dd_wire[0][c] = a_new_data[0] & b_new_data[c];
        end

        pe #(.ACT_W(ACT_W), .ACC_W(ACC_W), .MAC_STAGES(MAC_STAGES)) pe_inst (
            .clk            (clk),
            .rst            (rst),
            .ce             (ce),
            .mode           (mode),    // ADDED: Pass mode to every PE
            .a_in           (a_wire[r][c]),
            .b_in           (b_wire[r][c]),
            .dd_in          (dd_wire[r][c]),
            .rd_phase       (rd_phase),
            
            .a_out          (a_wire[r][c+1]),
            .b_out          (b_wire[r+1][c]),
            .dd_out         (dd_wire[r+1][c]),
            .c_out          (c_out[r][c])
        );

        assign a_nd_wire[r][c] = dd_wire[r][c];
        assign b_nd_wire[r][c] = dd_wire[r][c];
      end
    end
  endgenerate

endmodule