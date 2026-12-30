// tb_uart_array.v -- the 4x4 matrix test end to end, through the serial pins.
// Uses the N=4 vectors from tb/fixed_point_model.py. DIV is shrunk to 8 to keep it quick.
// Run with: make sim TOP=uart_array
`timescale 1ns/1ps
module tb_uart_array;
    localparam integer DIV = 8, V = 8;
    reg clk = 0; always #18.5 clk = ~clk;
    reg rst_n = 0, rx = 1; wire tx; wire [5:0] led;
    uart_array #(.DIV(DIV)) dut (.clk(clk), .rst_n(rst_n), .btn(1'b1), .rx(rx), .tx(tx), .led(led));
    reg [19:0] m [0:8*48-1];            // 8 tiles: 16 w, 4 vectors x, 4 vectors y
    integer checks = 0, errors = 0, v, k;
    reg [7:0] b; reg [23:0] y;
    task put(input [7:0] body); integer i;
        begin rx = 0; repeat (DIV) @(negedge clk);
            for (i = 0; i < 8; i = i + 1) begin rx = body[i]; repeat (DIV) @(negedge clk); end
            rx = 1; repeat (DIV) @(negedge clk); end
    endtask
    task get(output [7:0] body); integer i;
        begin @(negedge tx); repeat (DIV/2) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin repeat (DIV) @(posedge clk); body[i] = tx; end
            repeat (DIV) @(posedge clk); end
    endtask
    initial begin #20000000 $display("FAIL tb_uart_array: TIMEOUT"); $finish; end
    initial begin
        $dumpfile("build/uart_array.vcd"); $dumpvars(0, tb_uart_array);
        $readmemh("tb/array_n4.mem", m);
        repeat (4) @(negedge clk); rst_n = 1; repeat (20) @(negedge clk);
        for (v = 0; v < V; v = v + 1) begin
            fork
                begin : s integer i;
                    for (i = 0; i < 16; i = i + 1) put(m[v*48 + i][7:0]);
                    for (i = 0; i < 4;  i = i + 1) put(m[v*48 + 16 + i][7:0]);
                end
                for (k = 0; k < 4; k = k + 1) begin
                    get(b); y[7:0] = b; get(b); y[15:8] = b; get(b); y[23:16] = b;
                    checks = checks + 1;
                    if (y !== {{4{m[v*48+32+k][19]}}, m[v*48+32+k]}) begin
                        errors = errors + 1; $display("FAIL vector %0d y%0d: got %h want %h", v, k, y, m[v*48+32+k]);
                    end
                end
            join
        end
        if (checks == 0) $display("FAIL tb_uart_array: no checks performed");
        else if (errors == 0) $display("PASS tb_uart_array: %0d checks", checks);
        else $display("FAIL tb_uart_array: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule
