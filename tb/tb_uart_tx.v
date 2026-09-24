// tb_uart_tx.v -- the testbench comes before the module (rule 1).
//
// SPEC LIVES IN THE VAULT, NOT HERE.
//
//   "Phase 1 UART lab" section 6.5 is the source of truth for this file:
//   the five checks, the frame around them, the behavioural receiver model,
//   the build order, and the table of test byte values (0x00, 0xFF, 0x55,
//   0xAA, 0x41) with the reason each one is there.
//
//   Section 6.4 covers shrinking DIV for simulation -- and the trap that
//   makes it dangerous: a baud counter declared too narrow passes every
//   test at DIV=8 and fails on the board. 234 needs 8 bits.
//
//   Section 6.3 lists the three synthesis traps in uart_tx itself.
//
// Run with: make sim TOP=uart_tx
// Expected right now: FAIL, no checks performed. That is the correct
// starting state -- src/uart_tx.v drives nothing, so tx is x.

// tb_uart_tx.v -- self-checking, per rule 1.
// SPEC: "Phase 1 UART lab" section 6.5. Do not restate it here.

`timescale 1ns/1ps

module tb_uart_tx;

    // ---- knobs -----------------------------------------------------------
    localparam integer PERIOD  = 37;   // ns. 27 MHz is 37.037 -- see 6.5 item 2
    localparam integer DIV     = 234;    // shrunk for sim; 6.4 wants 234 too
    localparam integer N_BYTES = 5;    // 0x00 0xFF 0x55 0xAA 0x41

    // ---- clock -----------------------------------------------------------
    reg clk = 1'b0;
    always #(PERIOD/2.0) clk = ~clk;

    // ---- DUT -------------------------------------------------------------
    reg        rst_n = 1'b0;
    reg  [7:0] data  = 8'h00;
    reg        send  = 1'b0;
    wire       busy;
    wire       tx;

    uart_tx #(.DIV(DIV)) dut (
        .clk(clk), .rst_n(rst_n), .data(data), .send(send),
        .busy(busy), .tx(tx)
    );

    // ---- bookkeeping -----------------------------------------------------
    integer errors = 0;
    integer checks = 0;
    reg [7:0] got;                   // what recv decoded

    task check(input [127:0] label, input cond);
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin                 // !== so x fails, not passes
                $display("FAIL %0s at %0t", label, $time);
                errors = errors + 1;
            end
        end
    endtask

    task send_byte(input [7:0] body);   // send the byte
        begin
            data = body;       // the DUT copies data into shreg when it loads
            @(negedge clk);    // change send away from the rising edge the DUT reads on
            send <= 1'b1;      // says go
            @(negedge clk);    // one rising edge happens in between, so the DUT sees send high once
            send = 1'b0;       // a one-clock pulse, not held
        end
    endtask

    task recv(output [7:0] got);   // stores the byte received
        integer i;
        begin
            @(negedge tx);
            repeat (DIV/2) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                repeat (DIV) @(posedge clk);
                got[i] = tx;
            end
        end
    endtask

    task test_byte(input [7:0] body);
        begin
            fork
                begin
                    send_byte(body);
                    check("busy rose", busy === 1'b1);
                end
                recv(got);
            join

            check("decode", got === body);
            wait (!busy);
            check("busy fell", busy === 1'b0);
        end
    endtask

    // ---- watchdog --------------------------------------------------------
    // Longest legitimate run: N_BYTES frames of 10 bits, +2 bits slack each,
    // plus ~20 bit-times of reset and settling. Scales with DIV automatically.

    localparam integer TIMEOUT = (N_BYTES*12 + 20) * DIV * PERIOD;

    initial begin
        #TIMEOUT;
        $display("FAIL tb_uart_tx: TIMEOUT at %0t -- DUT never finished", $time);
        $finish;
    end

    // ---- main ------------------------------------------------------------
    initial begin
        $dumpfile("build/uart_tx.vcd");
        $dumpvars(0, tb_uart_tx);      // 0 = this scope and everything below it

        repeat (4) @(negedge clk);     // release away from a posedge
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        check("idle high", tx === 1'b1);

        test_byte(8'h00);
        test_byte(8'hff);
        test_byte(8'h55);
        test_byte(8'hAA);
        test_byte(8'h41);
    
        // tx returns high and STAYS high
        check("idle after", tx === 1'b1);
        repeat (2*DIV) @(posedge clk);
        check("still idle", tx === 1'b1);

        $display("");
        if      (checks == 0) $display("FAIL tb_uart_tx: no checks performed");
        else if (errors == 0) $display("PASS tb_uart_tx: %0d checks", checks);
        else                  $display("FAIL tb_uart_tx: %0d of %0d checks failed",
                                       errors, checks);
        $finish;
    end

endmodule