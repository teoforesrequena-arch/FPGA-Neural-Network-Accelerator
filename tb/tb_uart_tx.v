// tb_uart_tx.v -- STUB. The testbench comes before the module (rule 1).
//
// src/uart_tx.v does not exist yet. This file is the specification for it:
// write the checks here first, watch them fail to compile, then write the DUT.
//
// What it has to prove:
//   1. Frame shape -- idle high, one start bit (0), 8 data bits LSB first,
//      one stop bit (1). Sample at the middle of each bit, not the edge.
//   2. Baud timing -- at 27 MHz with divisor 234, one bit is 234 clocks.
//      27e6 / 115200 = 234.375, so the 234 rounding is 0.16% error. Check that
//      the accumulated skew across a whole 10-bit frame is still well inside
//      half a bit period; that is the claim the divisor rests on.
//   3. Back-to-back bytes -- `busy` high for exactly the frame, `start`
//      ignored while busy, and the next byte's start bit lands where expected.
//   4. A receiver model in the testbench that decodes the line back to a byte
//      and compares. Self-checking: print PASS, or the specific byte that
//      came back wrong. Never print "done".
//
// Run with: make sim TOP=uart_tx

`timescale 1ns/1ps

module tb_uart_tx;
    initial begin
        $display("tb_uart_tx: STUB -- no checks yet. See the header of this file.");
        $finish;
    end
endmodule
