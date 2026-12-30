// mnist_top.v -- the whole thing on the board: UART <-> commands <-> mnist_core.
// SPEC: "Phase 3 inference lab" Block F, "Phase 4 measurement lab" Block A.
//
// One command byte, then its data. All multi-byte numbers are low byte first.
//   01 n n          run the image already on the board n times  -> 4 bytes: clocks used in total
//   02 784 bytes    classify this image (raw 0..255 pixels)     -> 1 byte: the digit
//   03 51248 bytes  load weights.mem then bias.mem              -> 4 bytes: sum of all words
//   04              read the last inference's scores            -> 40 bytes: 10 signed numbers
//   05              are you there?                              -> 'K'
//
// If a command stalls halfway for about 0.6 s it is dropped, so one lost byte
// cannot leave the board waiting for ever.
//
// LEDs: led[3:0] = the last digit in binary, led[4] = weights loaded, led[5] = busy.
//
// make flash TOP=mnist_top      then   python3 host/classify.py

module mnist_top #(
    parameter integer DIV     = 234,       // 27 MHz / 115200
    parameter integer STALL   = 24,        // give up after 2^STALL clocks of silence
    parameter integer W_WORDS = 12736,     // the testbench shrinks this one
    parameter integer B_WORDS = 76
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       btn,                 // unused, but the .cst names it
    input  wire       rx,
    output wire       tx,
    output wire [5:0] led                  // active low
);
    // ---- serial ------------------------------------------------------------------
    wire [7:0] rx_data;
    wire       rx_valid, tx_busy;
    uart_rx #(.DIV(DIV)) u_rx (.clk(clk), .rst_n(rst_n), .rx(rx),
                               .data(rx_data), .valid(rx_valid), .frame_err());

    reg  [31:0] reply;                     // bytes waiting to go out, lowest first
    reg  [2:0]  reply_n;                   // how many are left
    wire        send = (reply_n != 3'd0) && !tx_busy;
    uart_tx #(.DIV(DIV)) u_tx (.clk(clk), .rst_n(rst_n), .data(reply[7:0]), .send(send),
                               .busy(tx_busy), .tx(tx));

    // ---- the accelerator -----------------------------------------------------------
    reg         wwe, dwe, start;
    reg  [13:0] waddr;
    reg  [8:0]  daddr;
    reg  [31:0] wdata;
    wire [31:0] rdata;
    wire        busy, done;
    wire [3:0]  digit;
    mnist_core u_core (
        .clk(clk), .rst_n(rst_n),
        .host_wwe(wwe), .host_waddr(waddr), .host_dwe(dwe), .host_daddr(daddr),
        .host_wdata(wdata), .host_rdata(rdata),
        .start(start), .busy(busy), .done(done), .digit(digit)
    );

    // ---- commands --------------------------------------------------------------------
    localparam [6:0] C_CMD   = 7'b0000001, // waiting for a command byte
                     C_COUNT = 7'b0000010, // the two bytes of n
                     C_IMAGE = 7'b0000100,
                     C_WEIGH = 7'b0001000,
                     C_BIAS  = 7'b0010000,
                     C_RUN   = 7'b0100000,
                     C_SCORE = 7'b1000000;
    reg [6:0]  state;
    reg        resident;                   // answer with clocks (01) or with the digit (02)
    reg [15:0] runs;
    reg [31:0] clocks;                     // counts only while the core is busy
    reg [31:0] sum;
    reg [13:0] index;                      // which word
    reg [1:0]  lane;                       // which byte of it
    reg [1:0]  wait_ram;
    reg        loaded;
    reg [STALL:0] quiet;                   // clocks since the last byte

    wire receiving = (state == C_COUNT) || (state == C_IMAGE) || (state == C_WEIGH) || (state == C_BIAS);
    wire word_done = rx_valid && (lane == 2'd3);
    // pixels are halved on the way in: 0..255 becomes 0..127, which fits a signed byte
    wire [7:0]  in_byte = (state == C_IMAGE) ? {1'b0, rx_data[7:1]} : rx_data;
    wire [31:0] in_word = {in_byte, wdata[31:8]};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= C_CMD; resident <= 1'b0; runs <= 16'd0; clocks <= 32'd0; sum <= 32'd0;
            index <= 14'd0; lane <= 2'd0; wait_ram <= 2'd0; loaded <= 1'b0; quiet <= {(STALL+1){1'b0}};
            wwe <= 1'b0; dwe <= 1'b0; start <= 1'b0; waddr <= 14'd0; daddr <= 9'd0; wdata <= 32'd0;
            reply <= 32'd0; reply_n <= 3'd0;
        end else begin
            wwe <= 1'b0; dwe <= 1'b0; start <= 1'b0;
            if (send) begin reply <= {8'd0, reply[31:8]}; reply_n <= reply_n - 3'd1; end
            if (busy) clocks <= clocks + 32'd1;
            quiet <= (receiving && !rx_valid) ? quiet + 1'b1 : {(STALL+1){1'b0}};

            if (receiving && rx_valid) begin       // collect bytes into words
                wdata <= in_word;
                lane  <= lane + 2'd1;
                if (word_done) index <= index + 14'd1;
            end

            case (state)
                C_CMD: if (rx_valid && reply_n == 3'd0) begin
                    index <= 14'd0; lane <= 2'd0; clocks <= 32'd0; sum <= 32'd0;
                    case (rx_data)
                        8'h01: state <= C_COUNT;
                        8'h02: state <= C_IMAGE;
                        8'h03: begin state <= C_WEIGH; loaded <= 1'b0; end
                        8'h04: begin state <= C_SCORE; daddr <= 9'd384; wait_ram <= 2'd2; end
                        8'h05: begin reply <= "K"; reply_n <= 3'd1; end
                        default: ;                 // not a command: ignore it
                    endcase
                end

                C_COUNT: if (rx_valid && lane == 2'd1) begin
                    runs     <= {rx_data, wdata[31:24]};
                    resident <= 1'b1;
                    state    <= C_RUN;
                    if ({rx_data, wdata[31:24]} != 16'd0) start <= 1'b1;
                    else begin reply <= 32'd0; reply_n <= 3'd4; state <= C_CMD; end
                end

                C_IMAGE: if (word_done) begin
                    dwe <= 1'b1; daddr <= index[8:0];
                    if (index == 14'd195) begin
                        runs <= 16'd1; resident <= 1'b0; state <= C_RUN; start <= 1'b1;
                    end
                end

                C_WEIGH: if (word_done) begin
                    wwe <= 1'b1; waddr <= index; sum <= sum + in_word;
                    if (index == W_WORDS - 1) begin state <= C_BIAS; index <= 14'd0; end
                end

                C_BIAS: if (word_done) begin
                    dwe <= 1'b1; daddr <= 9'd256 + index[8:0]; sum <= sum + in_word;
                    if (index == B_WORDS - 1) begin
                        reply <= sum + in_word; reply_n <= 3'd4; loaded <= 1'b1; state <= C_CMD;
                    end
                end

                C_RUN: if (done) begin
                    runs <= runs - 16'd1;
                    if (runs != 16'd1) start <= 1'b1;
                    else begin
                        reply   <= resident ? clocks : {28'd0, digit};
                        reply_n <= resident ? 3'd4 : 3'd1;
                        state   <= C_CMD;
                    end
                end

                C_SCORE: if (reply_n == 3'd0) begin
                    if (wait_ram != 2'd0) wait_ram <= wait_ram - 2'd1;
                    else begin
                        reply <= rdata; reply_n <= 3'd4;
                        daddr <= daddr + 9'd1; wait_ram <= 2'd2;
                        if (daddr == 9'd393) state <= C_CMD;
                    end
                end

                default: state <= C_CMD;
            endcase

            if (quiet[STALL]) state <= C_CMD;      // the rest never came
        end
    end

    assign led = ~{busy, loaded, digit};           // the one place the inversion lives
endmodule
