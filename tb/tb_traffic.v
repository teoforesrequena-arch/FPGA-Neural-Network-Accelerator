// tb_traffic.v -- testbench kind 2 from L5: SELF-CHECKING.
// Silence means success. Run it after every edit.
//
// Note `!==` and not `!=` -- the four-state comparison, so an uninitialised
// x compares as a failure instead of silently passing.

`timescale 1ns/1ps

module tb_traffic;

    reg        clk = 0;
    reg        reset = 1;
    reg        ta = 1, tb = 1;
    wire [1:0] la, lb;

    integer errors = 0;

    traffic dut (.clk(clk), .reset(reset), .ta(ta), .tb(tb), .la(la), .lb(lb));

    always #5 clk = ~clk;

    // check(expected_la, expected_lb, label)
    task check(input [1:0] exp_la, input [1:0] exp_lb, input [127:0] label);
        begin
            if (la !== exp_la || lb !== exp_lb) begin
                $display("FAIL %0s: la=%b lb=%b (expected la=%b lb=%b) at %0t",
                         label, la, lb, exp_la, exp_lb, $time);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/traffic.vcd");
        $dumpvars(0, tb_traffic);

        @(negedge clk); reset = 1;
        @(negedge clk); reset = 0;
        check(2'b00, 2'b10, "S0 after reset");

        // Road A stays busy -> hold in S0
        ta = 1; tb = 1;
        @(negedge clk);
        check(2'b00, 2'b10, "hold in S0 while ta high");

        // Road A clears -> S1 (yellow), then S2 unconditionally
        ta = 0;
        @(negedge clk);
        check(2'b01, 2'b10, "S1 yellow on A");
        @(negedge clk);
        check(2'b10, 2'b00, "S2 green on B");

        // Road B busy -> hold in S2
        tb = 1;
        @(negedge clk);
        check(2'b10, 2'b00, "hold in S2 while tb high");

        // Road B clears -> S3 then back to S0
        tb = 0;
        @(negedge clk);
        check(2'b10, 2'b01, "S3 yellow on B");
        @(negedge clk);
        check(2'b00, 2'b10, "back to S0");

        if (errors == 0) $display("tb_traffic: PASS");
        else             $display("tb_traffic: %0d FAILURES", errors);
        $finish;
    end

endmodule
