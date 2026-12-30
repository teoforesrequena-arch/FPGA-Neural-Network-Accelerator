// tb_mnist_top.v -- every command, through the serial pins, as the laptop would send them.
// Loading 51 KB bit by bit is slow in iverilog, so W_WORDS is shrunk to 8 here and the rest
// of the weights are placed directly. `make testset` loads all of them over the wire.
// Run with: make sim TOP=mnist_top
`timescale 1ns/1ps
module tb_mnist_top;
    localparam integer DIV = 8, WW = 8;
    reg clk = 0; always #18.5 clk = ~clk;
    reg rst_n = 0, rx = 1; wire tx; wire [5:0] led;
    mnist_top #(.DIV(DIV), .STALL(12), .W_WORDS(WW)) dut (
        .clk(clk), .rst_n(rst_n), .btn(1'b1), .rx(rx), .tx(tx), .led(led));
    reg [31:0] img [0:4*196-1]; reg [31:0] exp [0:4*11-1]; reg [31:0] bias [0:75]; reg [31:0] wts [0:12735];
    integer checks = 0, errors = 0, k, n; reg [31:0] sum, got32;
    task check(input [255:0] label, input [31:0] got, input [31:0] want);
        begin checks = checks + 1;
            if (got !== want) begin errors = errors + 1; $display("FAIL %0s: got %h want %h", label, got, want); end
        end
    endtask
    task put(input [7:0] body); integer i;
        begin rx = 0; repeat (DIV) @(negedge clk);
            for (i = 0; i < 8; i = i + 1) begin rx = body[i]; repeat (DIV) @(negedge clk); end
            rx = 1; repeat (DIV) @(negedge clk); end
    endtask
    task put32(input [31:0] v); begin put(v[7:0]); put(v[15:8]); put(v[23:16]); put(v[31:24]); end endtask

    // the laptop's receiver, always listening, into a queue
    reg [7:0] q [0:255]; integer qw = 0, qr = 0, i;
    reg [7:0] b;
    initial forever begin
        @(negedge tx); repeat (DIV/2) @(posedge clk);
        for (i = 0; i < 8; i = i + 1) begin repeat (DIV) @(posedge clk); b[i] = tx; end
        repeat (DIV) @(posedge clk); q[qw] = b; qw = qw + 1;
    end
    task get(output [7:0] v); begin wait (qw > qr); v = q[qr]; qr = qr + 1; end endtask
    reg [7:0] t;
    task get32(output [31:0] v);
        begin get(t); v[7:0] = t; get(t); v[15:8] = t; get(t); v[23:16] = t; get(t); v[31:24] = t; end
    endtask

    initial begin #60000000 $display("FAIL tb_mnist_top: TIMEOUT"); $finish; end
    initial begin
        $readmemh("nn/weights.mem", wts); $readmemh("nn/bias.mem", bias);
        $readmemh("tb/mnist_img.mem", img); $readmemh("tb/mnist_exp.mem", exp);
        repeat (4) @(negedge clk); rst_n = 1; repeat (20) @(negedge clk);
        force dut.wwe = 1'b1;                                  // the shortcut for words WW and up
        for (k = WW; k < 12736; k = k + 1) begin
            force dut.waddr = k[13:0]; force dut.wdata = wts[k]; @(negedge clk);
        end
        release dut.wwe; release dut.waddr; release dut.wdata; repeat (2) @(negedge clk);

        put(8'h05); get(t); check("ping", t, "K");
        put(8'hEE);                                            // not a command: must be ignored
        put(8'h02); put(1); put(2); repeat (5000) @(negedge clk);   // image cut short: must be dropped
        put(8'h05); get(t); check("ping after stall", t, "K");

        sum = 0; put(8'h03);
        for (k = 0; k < WW; k = k + 1) begin put32(wts[k]);  sum = sum + wts[k];  end
        for (k = 0; k < 76; k = k + 1) begin put32(bias[k]); sum = sum + bias[k]; end
        get32(got32); check("checksum", got32, sum);
        check("loaded LED", led[4], 0);

        for (n = 0; n < 2; n = n + 1) begin
            put(8'h02); for (k = 0; k < 196; k = k + 1) put32(img[n*196 + k]);
            get(t); check("digit", t, exp[n*11 + 10]);
            check("digit LEDs", ~led[3:0] & 4'hF, exp[n*11 + 10]);
            put(8'h04);
            for (k = 0; k < 10; k = k + 1) begin get32(got32); check("score", got32, exp[n*11 + k]); end
        end
        put(8'h01); put(8'd1); put(8'd0); get32(sum);
        put(8'h01); put(8'd3); put(8'd0); get32(got32); check("3 runs = 3x the clocks", got32, 3*sum);
        $display("      board reports %0d clocks per image", sum);
        put(8'h01); put(8'd0); put(8'd0); get32(got32); check("0 runs", got32, 0);
        put(8'h04); get32(got32); check("score after re-runs", got32, exp[11]);

        if (checks == 0) $display("FAIL tb_mnist_top: no checks performed");
        else if (errors == 0) $display("PASS tb_mnist_top: %0d checks", checks);
        else $display("FAIL tb_mnist_top: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule
