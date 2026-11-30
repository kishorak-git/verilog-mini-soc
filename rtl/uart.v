`timescale 1ns/1ps
module uart_tx (
    input clk,
    input rst,
    input start,
    input [7:0] data,
    input [1:0] parity_mode,
    input [15:0] clocks_per_bit,
    output reg tx,
    output busy,
    output reg done
);
    localparam IDLE = 3'd0;
    localparam START = 3'd1;
    localparam DATA = 3'd2;
    localparam PARITY = 3'd3;
    localparam STOP = 3'd4;

    reg [2:0] state;
    reg [15:0] clock_count;
    reg [2:0] bit_index;
    reg [7:0] shift_data;
    reg [1:0] parity_mode_latched;
    reg parity_bit;

    assign busy = (state != IDLE);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state <= IDLE;
            tx <= 1;
            clock_count <= 0;
            bit_index <= 0;
            shift_data <= 0;
            parity_mode_latched <= 0;
            parity_bit <= 0;
            done <= 0;
        end else begin
            done <= 0;

            case (state)
                IDLE: begin
                    tx <= 1;
                    clock_count <= 0;
                    bit_index <= 0;
                    if (start) begin
                        shift_data <= data;
                        parity_mode_latched <= parity_mode;
                        if (parity_mode == 2'b01)
                            parity_bit <= ^data;
                        else if (parity_mode == 2'b10)
                            parity_bit <= ~(^data);
                        tx <= 0;
                        state <= START;
                    end
                end

                START: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        tx <= shift_data[0];
                        state <= DATA;
                    end else clock_count <= clock_count + 1;
                end

                DATA: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        if (bit_index == 7) begin
                            if (parity_mode_latched == 2'b01 || parity_mode_latched == 2'b10) begin
                                tx <= parity_bit;
                                state <= PARITY;
                            end else begin
                                tx <= 1;
                                state <= STOP;
                            end
                        end else begin
                            bit_index <= bit_index + 1;
                            shift_data <= shift_data >> 1;
                            tx <= shift_data[1];
                        end
                    end else clock_count <= clock_count + 1;
                end

                PARITY: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        tx <= 1;
                        state <= STOP;
                    end else clock_count <= clock_count + 1;
                end

                STOP: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        state <= IDLE;
                        done <= 1;
                        tx <= 1;
                    end else clock_count <= clock_count + 1;
                end
            endcase
        end
    end
endmodule

module uart_rx (
    input clk,
    input rst,
    input rx,
    input [1:0] parity_mode,
    input [15:0] clocks_per_bit,
    output reg [7:0] data,
    output reg ready,
    output reg framing_error,
    output reg parity_error
);
    localparam IDLE = 3'd0;
    localparam START = 3'd1;
    localparam DATA = 3'd2;
    localparam PARITY = 3'd3;
    localparam STOP = 3'd4;

    reg [2:0] state;
    reg [15:0] clock_count;
    reg [2:0] bit_index;
    reg [7:0] shift_data;
    reg [1:0] parity_mode_latched;
    reg rx_sync0;
    reg rx_sync1;
    wire rx_synchronized = rx_sync1;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rx_sync0 <= 1;
            rx_sync1 <= 1;
            state <= IDLE;
            clock_count <= 0;
            bit_index <= 0;
            shift_data <= 0;
            parity_mode_latched <= 0;
            data <= 0;
            ready <= 0;
            framing_error <= 0;
            parity_error <= 0;
        end else begin
            rx_sync0 <= rx;
            rx_sync1 <= rx_sync0;
            framing_error <= 0;
            parity_error <= 0;
            ready <= 0;

            case (state)
                IDLE: begin
                    clock_count <= 0;
                    bit_index <= 0;
                    if (!rx_synchronized)
                        state <= START;
                end

                START: begin
                    if (clock_count == (clocks_per_bit >> 1)) begin
                        clock_count <= 0;
                        if (!rx_synchronized) begin
                            parity_mode_latched <= parity_mode;
                            state <= DATA;
                        end else
                            state <= IDLE;
                    end else clock_count <= clock_count + 1;
                end

                DATA: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        shift_data[bit_index] <= rx_synchronized;
                        if (bit_index == 7) begin
                            if (parity_mode_latched == 2'b01 || parity_mode_latched == 2'b10)
                                state <= PARITY;
                            else
                                state <= STOP;
                        end else
                            bit_index <= bit_index + 1;
                    end else clock_count <= clock_count + 1;
                end

                PARITY: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        if (rx_synchronized !=
                            (parity_mode_latched == 2'b01 ? ^shift_data : ~(^shift_data)))
                            parity_error <= 1;
                        state <= STOP;
                    end else clock_count <= clock_count + 1;
                end

                STOP: begin
                    if (clock_count >= clocks_per_bit - 1) begin
                        clock_count <= 0;
                        if (rx_synchronized) begin
                            data <= shift_data;
                            ready <= 1;
                        end else begin
                            framing_error <= 1;
                        end
                        state <= IDLE;
                    end else clock_count <= clock_count + 1;
                end
            endcase
        end
    end
endmodule

module uart_bus (
    input clk,
    input rst,
    input sel,
    input [11:0] offset,
    input we,
    input re,
    input [31:0] wdata,
    input [3:0] be,
    input rx,
    output tx,
    output [31:0] rdata,
    output irq_event
);
    reg [15:0] baud;
    reg [1:0] parity_mode;
    reg [7:0] tx_data;
    reg tx_start;
    reg rx_ready_latched;
    reg tx_done_latched;
    reg framing_error_latched;
    reg parity_error_latched;
    wire tx_busy;
    wire tx_done;
    wire [7:0] rx_data;
    wire rx_ready;
    wire rx_framing_error;
    wire rx_parity_error;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            baud <= 8;
            parity_mode <= 0;
            tx_data <= 0;
            tx_start <= 0;
            rx_ready_latched <= 0;
            tx_done_latched <= 0;
            framing_error_latched <= 0;
            parity_error_latched <= 0;
        end else begin
            tx_start <= 0;
            if (sel && re) begin
                case (offset)
                    12'h000: rx_ready_latched <= 0;
                    12'h004: begin
                        rx_ready_latched <= 0;
                        tx_done_latched <= 0;
                        framing_error_latched <= 0;
                        parity_error_latched <= 0;
                    end
                endcase
            end
            if (sel && we) begin
                case (offset)
                    12'h000: begin
                        if (be[0]) begin
                            tx_data <= wdata[7:0];
                            tx_start <= 1;
                            tx_done_latched <= 0;
                        end
                    end
                    12'h008: begin
                        if (be[0]) baud[7:0] <= wdata[7:0];
                        if (be[1]) baud[15:8] <= wdata[15:8];
                    end
                    12'h00C: if (be[0]) parity_mode <= wdata[1:0];
                endcase
            end
            if (rx_ready)
                rx_ready_latched <= 1;
            if (tx_done && !(sel && we && offset == 12'h000 && be[0]))
                tx_done_latched <= 1;
            if (rx_framing_error)
                framing_error_latched <= 1;
            if (rx_parity_error)
                parity_error_latched <= 1;
        end
    end

    uart_tx transmitter (
        .clk(clk),
        .rst(rst),
        .start(tx_start),
        .data(tx_data),
        .parity_mode(parity_mode),
        .clocks_per_bit(baud),
        .tx(tx),
        .busy(tx_busy),
        .done(tx_done)
    );

    uart_rx receiver (
        .clk(clk),
        .rst(rst),
        .rx(rx),
        .parity_mode(parity_mode),
        .clocks_per_bit(baud),
        .data(rx_data),
        .ready(rx_ready),
        .framing_error(rx_framing_error),
        .parity_error(rx_parity_error)
    );

    assign rdata = !sel ? 32'd0 :
                   offset == 12'h000 ? {24'd0, rx_data} :
                   offset == 12'h004 ? {27'd0, parity_error_latched, framing_error_latched, rx_ready_latched, tx_done_latched, tx_busy} :
                   offset == 12'h008 ? {16'd0, baud} :
                   offset == 12'h00C ? {30'd0, parity_mode} : 32'd0;
    assign irq_event = tx_done || rx_ready || rx_framing_error || rx_parity_error;
endmodule
