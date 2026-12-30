// tb_pe.v -- self-checking. The table in "Phase 2 explained" section 4, plus random cases.
// Run with: make sim TOP=pe
`timescale 1ns/1ps
module tb_pe;
    reg clk = 0; always #18.5 clk = ~clk;
    reg rst_n = 0, load = 0;
    reg  signed [7:0]  w_in = 0, x_in = 0;
    wire signed [7:0]  x_out; wire load_out;
    reg  signed [19:0] psum_in = 0;
    wire signed [19:0] psum_out;
    pe #(.W(8), .ACC(20)) dut (.clk(clk), .rst_n(rst_n), .load_in(load), .load_out(load_out), .w_in(w_in),
        .x_in(x_in), .x_out(x_out), .psum_in(psum_in), .psum_out(psum_out));

    integer checks = 0, errors = 0, k, e;
    reg signed [7:0] held;
    task check(input [255:0] label, input integer got, input integer want);
        begin
            checks = checks + 1;
            if (got !== want) begin
                errors = errors + 1;
                $display("FAIL %0s: got %0d, want %0d", label, got, want);
            end
        end
    endtask
    task put_w(input signed [7:0] v);      // afterwards w_in carries garbage, which must be ignored
        begin @(negedge clk) load = 1; w_in = v; @(negedge clk) load = 0; w_in = ~v; check("load pulse passes right", load_out, 1); end
    endtask
    task mac(input [255:0] label, input signed [7:0] x, input signed [19:0] p, input integer want);
        begin
            x_in = x; psum_in = p; @(negedge clk);
            check(label, psum_out, want);
            check("x passes right", x_out, x);
        end
    endtask

    initial begin #1000000 $display("FAIL tb_pe: TIMEOUT"); $finish; end
    initial begin
        $dumpfile("build/pe.vcd"); $dumpvars(0, tb_pe);
        repeat (2) @(negedge clk);
        check("reset psum", psum_out, 0); check("reset x", x_out, 0); check("reset load", load_out, 0);
        rst_n = 1;
        put_w(24);   mac("hand-checked",   -36, 100, -764);
                    mac("zero input",       0, 100, 100);
        put_w(0);    mac("zero weight",    -36, 100, 100);
        put_w(-128); mac("min times min", -128, 0, 16384);
                    mac("min times max",  127, 0, -16256);
                    mac("negative psum",    1, -500, -628);
        for (k = 0; k < 200; k = k + 1) begin
            if (k % 20 == 0) begin held = $random; put_w(held); end   // then hold it for 20 clocks
            x_in = $random; psum_in = $random; psum_in = psum_in >>> 2;
            e = psum_in + held * x_in;
            mac("random", x_in, psum_in, e);
            check("load pulse is short", load_out, 0);
        end
        if (checks == 0) $display("FAIL tb_pe: no checks performed");
        else if (errors == 0) $display("PASS tb_pe: %0d checks", checks);
        else $display("FAIL tb_pe: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule
