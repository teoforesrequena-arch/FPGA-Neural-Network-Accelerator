// pe.v -- one cell of the systolic array (weight-stationary).
// SPEC: "Phase 2 array lab" Block C; walkthrough in "PE line by line".
//
// Every clock: psum_out <= psum_in + w * x_in,  and x_in moves one cell right.
//
// Loading: w_in is one wire bundle shared by the whole row. load_in is a single 1 that
// walks along the row, one cell per clock; the cell it reaches takes the weight that is
// on the wires at that moment. That is the same speed at which the inputs walk, so each
// cell changes its weight just before the first input that needs it, and just after the
// last input that needed the old one. Nothing has to stop while weights are loaded.

module pe #(
    parameter integer W   = 8,             // operand width, QI + QF
    parameter integer ACC = 2*W + 4        // partial-sum width: full product + headroom for 16 rows
)(
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire                  load_in,  // 1 = take the weight on w_in now
    output reg                   load_out, // the same, one clock later, for the next cell
    input  wire signed [W-1:0]   w_in,     // shared by the row

    input  wire signed [W-1:0]   x_in,
    output reg  signed [W-1:0]   x_out,

    input  wire signed [ACC-1:0] psum_in,
    output reg  signed [ACC-1:0] psum_out
);
    reg  signed [W-1:0]   w;                       // the stationary weight
    wire signed [2*W-1:0] prod = w * x_in;         // both operands signed, or -1 reads as 255

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w        <= {W{1'b0}};
            load_out <= 1'b0;
            x_out    <= {W{1'b0}};
            psum_out <= {ACC{1'b0}};
        end else begin
            if (load_in) w <= w_in;
            load_out <= load_in;
            x_out    <= x_in;
            psum_out <= psum_in + {{(ACC-2*W){prod[2*W-1]}}, prod};   // explicit sign extension
        end
    end
endmodule
