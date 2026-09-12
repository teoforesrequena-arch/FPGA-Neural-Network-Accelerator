// tb_timing_probe.v -- does the pipelined adder still compute the right thing?
//
// The pipelined split accumulator is skewed by one cycle: acc_hi lags acc_lo.
// Since the LEDs tap the top bits, the claim to check is exactly
//
//     led_pipe(N) == led_flat(N-1)
//
// i.e. same answer, one cycle later. That is the latency 1 -> 2 trade, and if
// the carry between the halves were dropped or misaligned this check fails.

`timescale 1ns/1ps

module tb_timing_probe;

    localparam integer W = 64;

    reg clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    wire [5:0] led_flat, led_pipe;

    timing_probe #(.W(W), .PIPE(0)) u_flat
        (.clk(clk), .rst_n(rst_n), .btn(1'b1), .led(led_flat));
    timing_probe #(.W(W), .PIPE(1)) u_pipe
        (.clk(clk), .rst_n(rst_n), .btn(1'b1), .led(led_pipe));

    reg [5:0] led_flat_d;                       // flat output, delayed one cycle
    always @(posedge clk) led_flat_d <= led_flat;

    integer cycle = 0, errors = 0, checked = 0;

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (rst_n && cycle > 4) begin           // let both pipelines fill
            checked = checked + 1;
            if (led_pipe !== led_flat_d) begin
                errors = errors + 1;
                if (errors <= 5)
                    $display("  MISMATCH cycle %0d: pipe=%b expected(flat delayed)=%b",
                             cycle, led_pipe, led_flat_d);
            end
        end
    end

    initial begin
        $dumpfile("build/timing_probe.vcd");
        $dumpvars(0, tb_timing_probe);
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        repeat (3000) @(posedge clk);

        $display("");
        $display("W=%0d  cycles checked: %0d", W, checked);
        if (errors == 0)
            $display("PASS: led_pipe(N) == led_flat(N-1) -- pipelined adder agrees, one cycle later.");
        else
            $display("FAIL: %0d mismatches.", errors);
        $finish;
    end

endmodule
