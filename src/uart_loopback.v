// uart_loopback.v -- Phase 1's last board test: type a character, get it back.
// SPEC: "Phase 1 UART lab" section 7 (loopback).
//
//   laptop --pin 18--> uart_rx --byte--> uart_tx --pin 17--> laptop
//
// LEDs (active low): led[4:0] = low 5 bits of the last byte received,
//                    led[5]   = frame_err of the last byte (lit = broken frame).
//
// make flash TOP=uart_loopback      then   screen /dev/cu.usbserial-* 115200

module uart_loopback #(
    parameter integer DIV = 234            // 27 MHz / 115200; the testbench may shrink it
)(
    input  wire       clk,                 // 27 MHz, pin 52
    input  wire       rst_n,               // S1, active low
    input  wire       btn,                 // S2 -- unused, but the .cst names it
    input  wire       rx,                  // pin 18, laptop -> FPGA (raw; uart_rx synchronises it)
    output wire       tx,                  // pin 17, FPGA -> laptop
    output wire [5:0] led                  // active low
);
    // receive
    wire [7:0] rx_data;
    wire       rx_valid, rx_ferr;
    uart_rx #(.DIV(DIV)) u_rx (
        .clk(clk), .rst_n(rst_n), .rx(rx),
        .data(rx_data), .valid(rx_valid), .frame_err(rx_ferr)
    );

    // a one-byte holding register: if a byte arrives while uart_tx is still
    // sending the previous one, keep it until uart_tx is free
    reg  [7:0] hold;
    reg        pending;
    wire       tx_busy;
    wire       send = pending && !tx_busy;   // go as soon as uart_tx is idle

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hold    <= 8'd0;
            pending <= 1'b0;
        end else begin
            if (rx_valid) begin              // new byte: remember it
                hold    <= rx_data;
                pending <= 1'b1;
            end else if (send) begin         // handed to uart_tx this clock
                pending <= 1'b0;
            end
        end
    end

    // transmit
    uart_tx #(.DIV(DIV)) u_tx (
        .clk(clk), .rst_n(rst_n), .data(hold), .send(send),
        .busy(tx_busy), .tx(tx)
    );

    // LEDs: the one place the active-low inversion lives
    reg [5:0] show;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)        show <= 6'd0;
        else if (rx_valid) show <= {rx_ferr, rx_data[4:0]};
    end
    assign led = ~show;

endmodule
