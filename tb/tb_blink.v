// tb_blink.v -- simple testbench: drive the clock, dump a waveform, eyeball it.
// This is testbench kind 1 from L5: you are the checker. Fine for first light,
// useless past about five vectors -- which is why tb_traffic.v is self-checking.

`timescale 1ns/1ps

module tb_blink;

    reg        clk = 0;
    reg        rst_n = 0;
    wire [5:0] led;

    // TICK shrunk from 4.5 million to 4 so a full rotation takes nanoseconds.
    blink #(.TICK(4)) dut (
        .clk   (clk),
        .rst_n (rst_n),
        .led   (led)
    );

    always #5 clk = ~clk;                    // 100 MHz in simulation -- sim time is free

    initial begin
        $dumpfile("build/blink.vcd");
        $dumpvars(0, tb_blink);

        #12 rst_n = 1;                       // release reset
        #500;
        $display("tb_blink: done -- open the waveform with `make wave TOP=blink`");
        $finish;
    end

    // Print every change so the run is readable without a viewer too.
    always @(led) $display("%0t ns  led = %b  (lit: %b)", $time, led, ~led);

endmodule
