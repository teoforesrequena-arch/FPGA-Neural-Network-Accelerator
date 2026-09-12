// tb_button_demo.v -- the half of the metastability argument that simulation CAN show.
//
// Two DUTs, same stimulus: one with the two-flop synchroniser (SAFE=1), one
// reading the pin directly (SAFE=0). Both count every press, identically, and
// this testbench passes for both.
//
// That is the entire point. Simulation gives the unsafe design a clean bill of
// health, because iverilog has no model of setup/hold violation or metastable
// resolution: a signal here is 0 or 1 at every instant, and a transition landing
// inside the flip-flop's aperture is simply resolved one way or the other. Real
// silicon has a third option -- sit between the rails for an unbounded time --
// and that is what breaks the SAFE=0 build on the board.
//
//   make sim  TOP=button_demo     <- both pass, here
//   make flash TOP=button_demo           SAFE=1, counts correctly
//   make flash TOP=button_demo SAFE=0    miscounts, unreproducibly
//
// The gap between those two lines is the lesson.

`timescale 1ns / 1ps

module tb_button_demo;

    localparam integer PRESSES = 20;
    localparam integer PERIOD  = 37;          // ~27 MHz, the onboard crystal

    reg clk   = 1'b0;
    reg rst_n = 1'b0;
    reg btn   = 1'b1;                          // active low: 1 = not pressed

    wire [5:0] led_safe, led_unsafe;

    integer errors = 0;

    always #(PERIOD/2.0) clk = ~clk;

    button_demo #(.SAFE(1)) dut_safe (
        .clk(clk), .rst_n(rst_n), .btn(btn), .led(led_safe)
    );

    button_demo #(.SAFE(0)) dut_unsafe (
        .clk(clk), .rst_n(rst_n), .btn(btn), .led(led_unsafe)
    );

    // led = ~count, so recover the count by inverting again
    wire [5:0] count_safe   = ~led_safe;
    wire [5:0] count_unsafe = ~led_unsafe;

    // One press: hold low well past a clock period, release, settle.
    // Deliberately aligned away from the clock edge -- a clean, well-behaved
    // input, which is exactly the case where the unsafe design looks fine.
    task press;
        begin
            @(negedge clk);
            btn = 1'b0;
            repeat (4) @(negedge clk);
            btn = 1'b1;
            repeat (4) @(negedge clk);
        end
    endtask

    task check(input [127:0] label, input [5:0] got, input [5:0] exp);
        begin
            if (got !== exp) begin
                $display("FAIL %0s: count=%0d expected %0d", label, got, exp);
                errors = errors + 1;
            end else begin
                $display("  ok  %0s: count=%0d", label, got);
            end
        end
    endtask

    initial begin
        $dumpfile("build/button_demo.vcd");
        $dumpvars(0, tb_button_demo);

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        check("safe   after reset", count_safe,   6'd0);
        check("unsafe after reset", count_unsafe, 6'd0);

        repeat (PRESSES) press;

        // The headline: both are correct, and both agree.
        check("safe   after 20 presses", count_safe,   PRESSES[5:0]);
        check("unsafe after 20 presses", count_unsafe, PRESSES[5:0]);

        if (count_safe !== count_unsafe) begin
            $display("FAIL: the two builds disagree in simulation -- unexpected");
            errors = errors + 1;
        end else begin
            $display("  ok  both builds agree in simulation (count=%0d)", count_safe);
        end

        // A long hold must count once, not once per cycle.
        @(negedge clk);
        btn = 1'b0;
        repeat (50) @(negedge clk);
        btn = 1'b1;
        repeat (8) @(negedge clk);

        check("safe   after one long hold",   count_safe,   PRESSES[5:0] + 6'd1);
        check("unsafe after one long hold",   count_unsafe, PRESSES[5:0] + 6'd1);

        $display("");
        if (errors == 0) begin
            $display("PASS -- %0d presses, both SAFE=1 and SAFE=0 counted correctly.", PRESSES + 1);
            $display("");
            $display("Simulation cannot fault the unsafe design. It has no metastability");
            $display("model: btn is 0 or 1 at every instant, never in between. Flash both");
            $display("to the board and press S2 twenty times to see the difference.");
        end else begin
            $display("FAIL -- %0d error(s).", errors);
        end
        $finish;
    end

endmodule
