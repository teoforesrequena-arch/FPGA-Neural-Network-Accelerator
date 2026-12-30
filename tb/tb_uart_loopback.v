// tb_uart_loopback.v -- self-checking, per rule 1.
// The board-level echo: what goes in on rx must come back out on tx.
// A behavioural sender plays the laptop typing; a behavioural receiver plays
// the laptop's terminal. Bytes are also sent back to back, with no idle gap,
// which is what pasting text into `screen` does.
//
// Run with: make sim TOP=uart_loopback

`timescale 1ns/1ps

module tb_uart_loopback;

    localparam integer PERIOD = 37;    // ns
    localparam integer DIV    = 234;   // the real value
    localparam integer N      = 10;    // bytes in the test message

    reg clk = 1'b0;
    always #(PERIOD/2.0) clk = ~clk;
    reg rst_n = 1'b0;

    reg        rx  = 1'b1;             // laptop -> FPGA, idle high
    wire       tx;                     // FPGA -> laptop
    wire [5:0] led;

    uart_loopback #(.DIV(DIV)) dut (
        .clk(clk), .rst_n(rst_n), .btn(1'b1), .rx(rx), .tx(tx), .led(led)
    );

    integer errors = 0;
    integer checks = 0;

    task check(input [255:0] label, input cond);
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                $display("FAIL %0s at %0t", label, $time);
                errors = errors + 1;
            end
        end
    endtask

    // the test message: the five section 6.5 bytes, then "Hello"
    reg [7:0] msg [0:N-1];
    initial begin
        msg[0] = 8'h00; msg[1] = 8'hFF; msg[2] = 8'h55; msg[3] = 8'hAA; msg[4] = 8'h41;
        msg[5] = "H";   msg[6] = "e";   msg[7] = "l";   msg[8] = "l";   msg[9] = "o";
    end

    // laptop typing: one 8N1 frame, no gap after it
    task send_frame(input [7:0] body);
        integer i;
        begin
            @(negedge clk) rx = 1'b0;                        // start
            repeat (DIV) @(negedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rx = body[i];                                // LSB first
                repeat (DIV) @(negedge clk);
            end
            rx = 1'b1;                                       // stop
            repeat (DIV) @(negedge clk);
        end
    endtask

    // laptop terminal: decode one frame from tx, sampling mid-bit
    task recv(output [7:0] got, output stop_ok);
        integer i;
        begin
            @(negedge tx);
            repeat (DIV/2) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                repeat (DIV) @(posedge clk);
                got[i] = tx;
            end
            repeat (DIV) @(posedge clk);
            stop_ok = tx;
        end
    endtask

    // pass 1: each byte goes in (10 bits) then comes back (10 bits); pass 2: ~11 bits per byte; +60 bits slack
    localparam integer TIMEOUT = (N*21 + N*12 + 60) * DIV * PERIOD;
    initial begin
        #TIMEOUT;
        $display("FAIL tb_uart_loopback: TIMEOUT at %0t", $time);
        $finish;
    end

    integer k;
    reg [7:0] got;
    reg       stop_ok;

    initial begin
        $dumpfile("build/uart_loopback.vcd");
        $dumpvars(0, tb_uart_loopback);

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (2*DIV) @(negedge clk);
        check("tx idle high", tx === 1'b1);

        // pass 1: one byte at a time
        for (k = 0; k < N; k = k + 1) begin
            fork
                send_frame(msg[k]);
                recv(got, stop_ok);
            join
            check("echo, one at a time", got === msg[k]);
            check("stop bit high",       stop_ok === 1'b1);
        end
        check("LEDs show last byte", led === ~{1'b0, msg[N-1][4:0]});

        repeat (4*DIV) @(negedge clk);

        // pass 2: the whole message back to back, like a paste
        fork
            begin : sender
                integer s;
                for (s = 0; s < N; s = s + 1) send_frame(msg[s]);
            end
            begin : listener
                integer r;
                for (r = 0; r < N; r = r + 1) begin
                    recv(got, stop_ok);
                    check("echo, back to back", got === msg[r]);
                    if (got !== msg[r]) $display("      byte %0d: sent %02h got %02h", r, msg[r], got);
                end
            end
        join

        repeat (4*DIV) @(negedge clk);
        check("tx idle again", tx === 1'b1);

        $display("");
        if      (checks == 0) $display("FAIL tb_uart_loopback: no checks performed");
        else if (errors == 0) $display("PASS tb_uart_loopback: %0d checks", checks);
        else                  $display("FAIL tb_uart_loopback: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule
