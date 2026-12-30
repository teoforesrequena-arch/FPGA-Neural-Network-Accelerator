// tb_array.v -- file-driven: 2x2, 4x4 and 8x8 against tb/fixed_point_model.py.
// 8 different weight tiles run back to back with no gap: while one tile's inputs are still
// crossing the grid, the next tile's weights are already coming in behind them. An input
// goes in on every single clock, so a cell that swaps its weight one clock early or late
// gets caught.
// Run with: make sim TOP=array      (open build/array.vcd to see the diagonal wavefront)
`timescale 1ns/1ps
module array_check #(parameter integer N = 2, parameter integer T = 8) (
    input wire clk, input wire [8*15-1:0] file, output reg done, output integer checks, output integer errors
);
    localparam integer LAT = 2*N - 1;
    localparam integer V   = (N < 3) ? 3 : N;            // x vectors stored per tile (N=2 uses 2 of its 3)
    localparam integer REC = N*N + 2*V*N;                // words per tile in the file
    reg rst_n = 0, w_start = 0;
    reg  [N*8-1:0] w_in = 0, x_in = 0;
    wire [N*20-1:0] y;
    array #(.N(N)) dut (.clk(clk), .rst_n(rst_n), .w_start(w_start), .w_in(w_in), .x_in(x_in), .y_out(y));
    reg [19:0] m [0:T*REC-1];
    integer i, t, k, base;
    initial begin
        done = 0; checks = 0; errors = 0; #1;
        $readmemh(file, m);
        repeat (2) @(negedge clk); rst_n = 1;
        for (t = 0; t < T*N + 1 + LAT; t = t + 1) begin
            // weights: tile t/N, column t%N
            w_start = (t < T*N) && (t % N == 0);
            for (i = 0; i < N; i = i + 1)
                w_in[i*8 +: 8] = (t < T*N) ? m[(t/N)*REC + i*N + (t%N)][7:0] : 8'h5A;
            // inputs: one clock behind, vector (t-1)%N of tile (t-1)/N
            for (i = 0; i < N; i = i + 1)
                x_in[i*8 +: 8] = (t >= 1 && t <= T*N) ? m[((t-1)/N)*REC + N*N + ((t-1)%N)*N + i][7:0] : 8'd0;
            #1;
            k = t - 1 - LAT;                             // the vector whose answer is out now
            if (k >= 0) for (i = 0; i < N; i = i + 1) begin
                checks = checks + 1;
                base = (k/N)*REC + N*N + V*N + (k%N)*N;
                if (y[i*20 +: 20] !== m[base + i]) begin
                    errors = errors + 1;
                    if (errors < 6) $display("FAIL N=%0d tile %0d vector %0d column %0d: got %h want %h",
                                             N, k/N, k%N, i, y[i*20 +: 20], m[base + i]);
                end
            end
            @(negedge clk);
        end
        done = 1;
    end
endmodule

module tb_array;
    reg clk = 0; always #18.5 clk = ~clk;
    wire d2, d4, d8; wire [31:0] c2, c4, c8, e2, e4, e8;
    array_check #(.N(2)) u2 (clk, "tb/array_n2.mem", d2, c2, e2);
    array_check #(.N(4)) u4 (clk, "tb/array_n4.mem", d4, c4, e4);
    array_check #(.N(8)) u8 (clk, "tb/array_n8.mem", d8, c8, e8);
    initial begin #100000 $display("FAIL tb_array: TIMEOUT"); $finish; end
    initial begin
        $dumpfile("build/array.vcd"); $dumpvars(0, tb_array);
        wait (d2 && d4 && d8);
        if (c2 != 32 || c4 != 128 || c8 != 512) $display("FAIL tb_array: wrong number of checks (%0d %0d %0d)", c2, c4, c8);
        else if (e2 + e4 + e8 == 0) $display("PASS tb_array: %0d checks over N = 2, 4, 8", c2 + c4 + c8);
        else $display("FAIL tb_array: errors N=2: %0d, N=4: %0d, N=8: %0d", e2, e4, e8);
        $finish;
    end
endmodule
