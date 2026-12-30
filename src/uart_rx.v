// uart_rx.v -- receive one 8N1 byte from the laptop.
// SPEC: "Phase 1 UART lab" section 5 and section 7; walkthrough in "uart_rx line by line".
//
// Falling edge on rx -> wait half a bit (DIV/2) -> still low? -> sample every DIV, 8 times
// -> check the stop bit is high -> pulse valid for one clock.

module uart_rx #(
    parameter integer DIV = 234            // ticks per bit, same as uart_tx
)(
    input  wire       clk,                 // 27 MHz
    input  wire       rst_n,               // reset, active low
    input  wire       rx,                  // pin 18, from the laptop
    output reg  [7:0] data,                // the received byte
    output reg        valid,               // 1 for one clock when data is new
    output reg        frame_err            // 1 if the stop bit was 0
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;  // names for the 4 states

    reg [1:0] state;                       // which state we're in (2 bits = 4 values)
    reg [1:0] next;                        // which state we go to at the next clock edge
    reg [7:0] baud_cnt;                    // counts 0..233, same as in uart_tx
    reg [2:0] bit_cnt;                     // counts 0..7, which data bit we're on
    reg [7:0] shreg;                       // collects the bits as they arrive

    wire rx_s, rx_fell;                    // safe copy of rx, and its falling edge
    sync_edge u_sync (.clk(clk), .async_in(rx), .level(rx_s), .rise(), .fall(rx_fell));
    // ^ the ONLY place rx is read. Everything below uses rx_s.

    localparam integer HALF = DIV/2 - 1;          // 116: the counter value after 117 ticks
    localparam integer FULL = DIV - 1;            // 233: the counter value after 234 ticks
    wire half_tick = (baud_cnt == HALF[7:0]);     // 117 ticks have passed: middle of the start bit
    wire tick      = (baud_cnt == FULL[7:0]);     // 234 ticks have passed: middle of the next bit
                                                  // [7:0]: compare 8 bits with 8 bits (keeps lint quiet)

    // ---- block 1: the state register ----------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;         // reset: wait for a byte
        else        state <= next;         // otherwise take whatever block 2 decided
    end

    // ---- block 2: next-state logic (combinational) --------------------------
    always @(*) begin
        next = state;                      // default first: stay put. Without this line -> latch
        case (state)
            IDLE : if (rx_fell)                 next = START;                  // line went low: maybe a start bit
            START: if (half_tick)               next = rx_s ? IDLE : DATA;     // still low at mid-bit? real start bit; high = glitch
            DATA : if (tick && bit_cnt == 3'd7) next = STOP;                   // 8th data bit just stored
            STOP : if (tick)                    next = IDLE;                   // middle of the stop bit: done
        endcase
    end

    // ---- block 3: the datapath (counters, shift register, outputs) ----------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            baud_cnt  <= 8'd0;
            bit_cnt   <= 3'd0;
            shreg     <= 8'd0;
            data      <= 8'd0;
            valid     <= 1'b0;
            frame_err <= 1'b0;
        end else begin
            valid <= 1'b0;                 // default: valid is a one-clock pulse

            case (state)
                IDLE: begin
                    baud_cnt <= 8'd0;      // start counting from 0 when a byte begins
                    bit_cnt  <= 3'd0;
                end

                START: begin
                    if (half_tick) baud_cnt <= 8'd0;            // half a bit done: restart for full bits
                    else           baud_cnt <= baud_cnt + 8'd1;
                end

                DATA: begin
                    if (tick) begin
                        baud_cnt <= 8'd0;
                        shreg    <= {rx_s, shreg[7:1]};         // new bit enters at the top; LSB arrives first,
                                                                // so after 8 shifts it has walked to bit 0
                        bit_cnt  <= bit_cnt + 3'd1;
                    end else begin
                        baud_cnt <= baud_cnt + 8'd1;
                    end
                end

                STOP: begin
                    if (tick) begin
                        baud_cnt  <= 8'd0;
                        data      <= shreg;                     // hand the byte out
                        valid     <= 1'b1;                      // ...and say so, for exactly one clock
                        frame_err <= ~rx_s;                     // stop bit must be 1; 0 means a broken frame
                    end else begin
                        baud_cnt <= baud_cnt + 8'd1;
                    end
                end
            endcase
        end
    end
endmodule
