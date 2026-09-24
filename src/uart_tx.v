module uart_tx #(
    parameter integer DIV = 234
)(
    input wire       clk,
    input wire       rst_n,
    input wire [7:0] data,
    input wire       send,
    output reg       busy,
    output reg       tx
);
    reg [7:0] baud_cnt; 
    reg [3:0] bit_cnt;
    reg [9:0] shreg;
    wire tick;
    assign tick = busy && (baud_cnt == DIV-1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bit_cnt  <= 1'b0;
            baud_cnt <= 8'd0;
            busy     <= 1'b0;
            shreg    <= 10'h3FF;
            tx       <= 1'b1;
        end else begin
            if (send && !busy) begin
                bit_cnt  <= 1'b0;
                baud_cnt <= 8'd0;
                busy     <= 1'b1;
                shreg    <= {1'b1, data, 1'b0};
                tx       <= 1'b0;
            end else if (tick) begin
                baud_cnt <= 8'd0;
                bit_cnt <= bit_cnt + 4'd1;
                if (bit_cnt == 4'd9) busy <= 1'b0;

                tx     <= shreg[1];
                shreg  <= {1'b1, shreg[9:1]};
            end else if (busy) begin
                baud_cnt <= baud_cnt + 8'd1;

            end    
        end
    end
endmodule

// make sim TOP=uart_tx to confirm it compiles and runs






















































































