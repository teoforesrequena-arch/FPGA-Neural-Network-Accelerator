// array.v -- N x N weight-stationary systolic array, with both staircases inside.
// SPEC: "Phase 2 array lab" Blocks D-F; walkthrough in "Systolic array line by line".
//
//   y[j] = sum over i of  w[i][j] * x[i]
//
// Present all of x in one clock; all of y appears together 2N-1 clocks later.
// A new x may go in every clock.
//
// Loading: pulse w_start for one clock together with column 0's weights (one per row),
// then give column 1, 2, ... N-1 on the following clocks. The new weights apply to any x
// presented from the clock AFTER w_start on, and never to an earlier one. So a new tile
// can start every N clocks, while the previous tile is still on its way through.
//
// Buses are flat because Verilog-2001 ports cannot be arrays, and because
// not every tool accepts a 2D array of wires. Element k sits at bit k*width.

module array #(
    parameter integer N   = 4,
    parameter integer W   = 8,
    parameter integer ACC = 2*W + 4
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             w_start,
    input  wire [N*W-1:0]   w_in,          // one column of weights: one per row
    input  wire [N*W-1:0]   x_in,          // one input per row, not skewed
    output wire [N*ACC-1:0] y_out          // one result per column, already de-skewed
);
    // N cells have N+1 boundaries, so each bus has one extra element in the flow direction.
    wire [N*(N+1)*W-1:0]   xb;             // xb(i,j) enters cell (i,j) from the left
    wire [N*(N+1)-1:0]     lb;             // same for the walking load pulse
    wire [N*W-1:0]         wr;             // the weight wires of each row
    wire [(N+1)*N*ACC-1:0] pb;             // pb(i,j) enters cell (i,j) from above

    genvar i, j;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_row
            // input staircase: row i goes in i clocks late
            delay_line #(.WIDTH(W), .DEPTH(i)) u_skew (
                .clk(clk), .rst_n(rst_n), .d(x_in[i*W +: W]), .q(xb[i*(N+1)*W +: W])
            );
            // weights and load pulse take the same staircase, so they stay in step with x
            delay_line #(.WIDTH(W+1), .DEPTH(i)) u_wskew (
                .clk(clk), .rst_n(rst_n), .d({w_start, w_in[i*W +: W]}), .q({lb[i*(N+1)], wr[i*W +: W]})
            );

            for (j = 0; j < N; j = j + 1) begin : g_col
                pe #(.W(W), .ACC(ACC)) u_pe (
                    .clk(clk), .rst_n(rst_n),
                    .load_in (lb[i*(N+1)+j]),
                    .load_out(lb[i*(N+1)+j+1]),
                    .w_in    (wr[i*W +: W]),
                    .x_in    (xb[(i*(N+1)+j)*W   +: W]),
                    .x_out   (xb[(i*(N+1)+j+1)*W +: W]),
                    .psum_in (pb[(i*N+j)*ACC     +: ACC]),
                    .psum_out(pb[((i+1)*N+j)*ACC +: ACC])
                );
            end
        end

        for (j = 0; j < N; j = j + 1) begin : g_out
            assign pb[j*ACC +: ACC] = {ACC{1'b0}};     // every column starts from zero
            // output staircase: column j comes out j clocks late, so delay the others to match
            delay_line #(.WIDTH(ACC), .DEPTH(N-1-j)) u_deskew (
                .clk(clk), .rst_n(rst_n), .d(pb[(N*N+j)*ACC +: ACC]), .q(y_out[j*ACC +: ACC])
            );
        end
    endgenerate
endmodule
