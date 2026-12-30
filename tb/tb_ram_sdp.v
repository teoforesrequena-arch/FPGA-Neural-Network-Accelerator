// tb_ram_sdp.v -- the block RAM with 25 banks (weights) and with 1 (data).
// Every word gets a different value, then every word is read back in order, one per clock,
// so each crossing from one bank to the next is checked too.
// Run with: make sim TOP=ram_sdp
`timescale 1ns/1ps
module tb_ram_sdp;
    reg clk = 0; always #18.5 clk = ~clk;
    reg we = 0; reg [13:0] wa = 0, ra = 0; reg [31:0] wd = 0; wire [31:0] many, one;
    ram_sdp #(.BANKS(25), .AW(14)) u_many   (.clk(clk), .we(we), .waddr(wa), .wdata(wd), .raddr(ra), .rdata(many));
    ram_sdp #(.BANKS(1),  .AW(9))  u_one (.clk(clk), .we(we && wa < 512), .waddr(wa[8:0]), .wdata(~wd), .raddr(ra[8:0]), .rdata(one));
    function [31:0] val(input integer k); val = k * 32'h9E3779B1; endfunction
    integer checks = 0, errors = 0, k;
    task check(input [31:0] got, input [31:0] want);
        begin checks = checks + 1;
            if (got !== want) begin errors = errors + 1; if (errors < 6) $display("FAIL word %0d: got %h want %h", k, got, want); end
        end
    endtask
    initial begin #5000000 $display("FAIL tb_ram_sdp: TIMEOUT"); $finish; end
    initial begin
        for (k = 0; k < 12800; k = k + 1) begin @(negedge clk); we = 1; wa = k; wd = val(k); end
        @(negedge clk); we = 0; wa = 5; wd = 0;            // we is low: must not be written
        for (k = 0; k < 12800; k = k + 1) begin
            ra = k; @(negedge clk); check(many, val(k));
            if (k < 512) check(one, ~val(k));
        end
        k = 5; ra = 5; @(negedge clk); check(many, val(5));
        if (checks == 0) $display("FAIL tb_ram_sdp: no checks performed");
        else if (errors == 0) $display("PASS tb_ram_sdp: %0d checks", checks);
        else $display("FAIL tb_ram_sdp: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule
