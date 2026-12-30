// tb_delay_line.v -- depths 0, 1 and 3 against a remembered input history.
// Run with: make sim TOP=delay_line
`timescale 1ns/1ps
module tb_delay_line;
    reg clk = 0; always #18.5 clk = ~clk;
    reg rst_n = 0; reg [7:0] d = 0; wire [7:0] q0, q1, q3;
    delay_line #(.WIDTH(8), .DEPTH(0)) u0 (.clk(clk), .rst_n(rst_n), .d(d), .q(q0));
    delay_line #(.WIDTH(8), .DEPTH(1)) u1 (.clk(clk), .rst_n(rst_n), .d(d), .q(q1));
    delay_line #(.WIDTH(8), .DEPTH(3)) u3 (.clk(clk), .rst_n(rst_n), .d(d), .q(q3));
    integer checks = 0, errors = 0, k;
    reg [7:0] h [0:63];
    task check(input integer depth, input [7:0] got, input [7:0] want);
        begin checks = checks + 1;
            if (got !== want) begin errors = errors + 1; $display("FAIL depth %0d: got %h want %h", depth, got, want); end
        end
    endtask
    initial begin #100000 $display("FAIL tb_delay_line: TIMEOUT"); $finish; end
    initial begin
        $dumpfile("build/delay_line.vcd"); $dumpvars(0, tb_delay_line);
        repeat (2) @(negedge clk); check(3, q3, 0); rst_n = 1;
        for (k = 0; k < 64; k = k + 1) begin
            h[k] = $random; d = h[k]; #1;
            check(0, q0, h[k]);
            if (k >= 1) check(1, q1, h[k-1]);
            if (k >= 3) check(3, q3, h[k-3]);
            @(negedge clk);
        end
        if (checks == 0) $display("FAIL tb_delay_line: no checks performed");
        else if (errors == 0) $display("PASS tb_delay_line: %0d checks", checks);
        else $display("FAIL tb_delay_line: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule
