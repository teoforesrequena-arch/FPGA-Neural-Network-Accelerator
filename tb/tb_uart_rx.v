// tb_uart_rx.v -- self-checking, per rule 1.
// SPEC: "Phase 1 UART lab" section 7 (and section 6.5 for the test byte values).
//
// Four parts:
//   1. a behavioural sender (not synthesisable, uses no DUT logic) sends the
//      five test bytes -> each must come out of uart_rx, valid for one clock
//   2. a frame with a broken stop bit -> frame_err must go high
//   3. a short glitch on the line -> must NOT produce a byte
//   4. the loopback: uart_tx wired straight into uart_rx, all 256 byte values
//
// Run with: make sim TOP=uart_rx

`timescale 1ns/1ps

module tb_uart_rx;

    // ---- knobs -----------------------------------------------------------
    localparam integer PERIOD = 37;    // ns, 27 MHz is 37.037; everything is counted in clocks
    localparam integer DIV    = 234;   // the real value: catches a counter declared too narrow

    // ---- clock and reset ---------------------------------------------------
    reg clk = 1'b0;
    always #(PERIOD/2.0) clk = ~clk;
    reg rst_n = 1'b0;

    // ---- the line into uart_rx: either the behavioural sender or uart_tx ---
    reg  use_tx   = 1'b0;              // 0 = parts 1-3, 1 = part 4 (loopback)
    reg  rx_drive = 1'b1;              // the behavioural sender's wire, idle high
    wire tx_line;                      // uart_tx's output
    wire rx = use_tx ? tx_line : rx_drive;

    // ---- DUT: the receiver -------------------------------------------------
    wire [7:0] data;
    wire       valid, frame_err;
    uart_rx #(.DIV(DIV)) dut (
        .clk(clk), .rst_n(rst_n), .rx(rx),
        .data(data), .valid(valid), .frame_err(frame_err)
    );

    // ---- the transmitter, for part 4 ---------------------------------------
    reg  [7:0] tx_data = 8'h00;
    reg        tx_send = 1'b0;
    wire       tx_busy;
    uart_tx #(.DIV(DIV)) u_tx (
        .clk(clk), .rst_n(rst_n), .data(tx_data), .send(tx_send),
        .busy(tx_busy), .tx(tx_line)
    );

    // ---- bookkeeping (declared before the monitor below uses it) ----------
    integer errors = 0;
    integer checks = 0;

    // ---- watch every valid pulse ------------------------------------------
    integer   n_valid = 0;             // how many bytes uart_rx has produced
    reg [7:0] last    = 8'h00;         // the most recent one
    reg       last_fe = 1'b0;          // its frame_err
    reg       valid_d = 1'b0;          // valid one clock ago
    always @(posedge clk) begin
        valid_d <= valid;
        if (valid) begin
            n_valid <= n_valid + 1;
            last    <= data;
            last_fe <= frame_err;
        end
        if (valid && valid_d) begin    // valid must be ONE clock, never two
            $display("FAIL valid high for more than one clock at %0t", $time);
            errors = errors + 1;
        end
    end

    task check(input [255:0] label, input cond);
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin                 // !== so x fails, not passes
                $display("FAIL %0s at %0t", label, $time);
                errors = errors + 1;
            end
        end
    endtask

    // behavioural sender: one 8N1 frame on rx_drive, bits held DIV clocks each
    task send_frame(input [7:0] body, input stop_bit);
        integer i;
        begin
            @(negedge clk) rx_drive = 1'b0;                  // start bit
            repeat (DIV) @(negedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rx_drive = body[i];                          // LSB first
                repeat (DIV) @(negedge clk);
            end
            rx_drive = stop_bit;                             // 1 normally, 0 to break the frame
            repeat (DIV) @(negedge clk);
            rx_drive = 1'b1;                                 // back to idle
            repeat (DIV) @(negedge clk);                     // one idle bit between frames
        end
    endtask

    task rx_byte(input [7:0] body);
        integer n_before;
        begin
            n_before = n_valid;
            send_frame(body, 1'b1);
            check("one byte received",  n_valid == n_before + 1);
            check("byte matches",       last === body);
            check("no frame error",     last_fe === 1'b0);
        end
    endtask

    // ---- watchdog --------------------------------------------------------------
    // parts 1-3: ~8 frames; part 4: 256 frames of 10 bits + a 2-bit gap; +50 bits slack.
    localparam integer TIMEOUT = (8*11 + 256*12 + 50) * DIV * PERIOD;
    initial begin
        #TIMEOUT;
        $display("FAIL tb_uart_rx: TIMEOUT at %0t", $time);
        $finish;
    end

    // ---- main ------------------------------------------------------------------
    integer b, n_before;
    initial begin
        $dumpfile("build/uart_rx.vcd");
        $dumpvars(0, tb_uart_rx);

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (4*DIV) @(negedge clk);                       // idle for 4 bit times

        // part 0: an idle line produces nothing
        check("idle: no byte", n_valid == 0);

        // part 1: the five test bytes, from the behavioural sender
        rx_byte(8'h00);
        rx_byte(8'hFF);
        rx_byte(8'h55);
        rx_byte(8'hAA);
        rx_byte(8'h41);

        // part 2: stop bit 0 -> frame_err
        n_before = n_valid;
        send_frame(8'h41, 1'b0);
        check("broken frame: still reports a byte", n_valid == n_before + 1);
        check("broken frame: frame_err set",         last_fe === 1'b1);
        rx_byte(8'h3C);                                      // and the next good byte clears it

        // part 3: a glitch shorter than half a bit -> rejected in START
        n_before = n_valid;
        @(negedge clk) rx_drive = 1'b0;
        repeat (DIV/4) @(negedge clk);
        rx_drive = 1'b1;
        repeat (12*DIV) @(negedge clk);
        check("glitch: no byte", n_valid == n_before);

        // part 4: loopback, uart_tx -> uart_rx, all 256 values back to back
        use_tx = 1'b1;
        for (b = 0; b < 256; b = b + 1) begin
            n_before = n_valid;
            tx_data = b[7:0];
            @(negedge clk) tx_send = 1'b1;
            @(negedge clk) tx_send = 1'b0;
            wait (!tx_busy);
            repeat (DIV) @(negedge clk);                     // let the receiver finish the stop bit
            check("loopback: one byte", n_valid == n_before + 1);
            if (last !== b[7:0]) begin
                $display("FAIL loopback: sent %02h, got %02h", b[7:0], last);
                errors = errors + 1;
            end
            checks = checks + 1;
        end

        $display("");
        if      (checks == 0) $display("FAIL tb_uart_rx: no checks performed");
        else if (errors == 0) $display("PASS tb_uart_rx: %0d checks", checks);
        else                  $display("FAIL tb_uart_rx: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule
