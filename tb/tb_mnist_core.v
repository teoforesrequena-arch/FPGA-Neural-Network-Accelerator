// tb_mnist_core.v -- 4 real test images, all 10 raw scores compared with nn/quantise.py.
// Not "close": every bit. The full 10,000 images run in `make testset` (Verilator).
// Run with: make sim TOP=mnist_core
`timescale 1ns/1ps
module tb_mnist_core;
    reg clk = 0; always #18.5 clk = ~clk;
    reg rst_n = 0, wwe = 0, dwe = 0, start = 0; reg [13:0] waddr = 0; reg [8:0] daddr = 0; reg [31:0] wdata = 0;
    wire [31:0] rdata; wire busy, done; wire [3:0] digit;
    mnist_core dut (.clk(clk), .rst_n(rst_n), .host_wwe(wwe), .host_waddr(waddr), .host_dwe(dwe),
        .host_daddr(daddr), .host_wdata(wdata), .host_rdata(rdata),
        .start(start), .busy(busy), .done(done), .digit(digit));
    reg [31:0] img [0:4*196-1]; reg [31:0] exp [0:4*11-1]; reg [31:0] bias [0:75]; reg [31:0] wts [0:12735];
    integer checks = 0, errors = 0, n, k, clocks;
    task check(input [255:0] label, input [31:0] got, input [31:0] want);
        begin checks = checks + 1;
            if (got !== want) begin errors = errors + 1; $display("FAIL image %0d %0s: got %h want %h", n, label, got, want); end
        end
    endtask
    initial begin #20000000 $display("FAIL tb_mnist_core: TIMEOUT"); $finish; end
    initial begin
        $readmemh("nn/weights.mem", wts);
        $readmemh("nn/bias.mem", bias); $readmemh("tb/mnist_img.mem", img); $readmemh("tb/mnist_exp.mem", exp);
        n = 0; repeat (2) @(negedge clk); rst_n = 1; @(negedge clk);
        wwe = 1;
        for (k = 0; k < 12736; k = k + 1) begin waddr = k; wdata = wts[k]; @(negedge clk); end
        wwe = 0; dwe = 1;
        for (k = 0; k < 76; k = k + 1) begin daddr = 256 + k; wdata = bias[k]; @(negedge clk); end
        for (n = 0; n < 4; n = n + 1) begin
            dwe = 1;
            for (k = 0; k < 196; k = k + 1) begin
                daddr = k; wdata = (img[n*196 + k] >> 1) & 32'h7F7F7F7F; @(negedge clk);
            end
            dwe = 0; start = 1; @(negedge clk); start = 0; clocks = 1;
            while (busy) begin @(negedge clk); clocks = clocks + 1; end
            for (k = 0; k < 10; k = k + 1) begin
                daddr = 384 + k; @(negedge clk); check("score", rdata, exp[n*11 + k]);
            end
            check("digit", {28'd0, digit}, exp[n*11 + 10]);
        end
        $display("      %0d clocks per image", clocks);
        if (checks == 0) $display("FAIL tb_mnist_core: no checks performed");
        else if (errors == 0) $display("PASS tb_mnist_core: %0d checks, bit-exact", checks);
        else $display("FAIL tb_mnist_core: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule
