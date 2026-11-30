`timescale 1ns/1ps
module irq_controller (
    input clk,
    input rst,
    input sel,
    input [11:0] offset,
    input we,
    input [31:0] wdata,
    input [3:0] be,
    input [31:0] gpio_in,
    input timer_event,
    input uart_event,
    input spi_event,
    output [31:0] rdata,
    output irq,
    output reg [1:0] irq_id
);
    reg [3:0] pending;
    reg [3:0] enable;
    reg global_enable;
    reg [31:0] gpio_sync0;
    reg [31:0] gpio_sync1;
    reg [31:0] gpio_previous;

    wire gpio_event = |(gpio_sync1 ^ gpio_previous);
    wire [3:0] events = {spi_event, uart_event, timer_event, gpio_event};
    wire [3:0] active_interrupts = pending & enable;
    wire [3:0] clear_mask = sel && we && offset == 12'h008 && be[0] ?
                            wdata[3:0] : 4'b0000;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pending <= 0;
            enable <= 0;
            global_enable <= 0;
            gpio_sync0 <= 32'd0;
            gpio_sync1 <= 32'd0;
            gpio_previous <= 32'd0;
        end else begin
            gpio_sync0 <= gpio_in;
            gpio_sync1 <= gpio_sync0;
            gpio_previous <= gpio_sync1;

            pending <= (pending & ~clear_mask) | events;

            if (sel && we) begin
                case (offset)
                    12'h004: if (be[0]) enable <= wdata[3:0];
                    12'h00C: if (be[0]) global_enable <= wdata[0];
                endcase
            end
        end
    end

    always @* begin
        if (active_interrupts[0])
            irq_id = 2'd0;
        else if (active_interrupts[1])
            irq_id = 2'd1;
        else if (active_interrupts[2])
            irq_id = 2'd2;
        else if (active_interrupts[3])
            irq_id = 2'd3;
        else
            irq_id = 2'd0;
    end

    assign irq = global_enable && (|active_interrupts);

    assign rdata = !sel ? 32'd0 :
                   offset == 12'h000 ? {28'd0, pending} :
                   offset == 12'h004 ? {28'd0, enable} :
                   offset == 12'h00C ? {31'd0, global_enable} :
                   offset == 12'h010 ? {29'd0, (|active_interrupts), irq_id} :
                   32'd0;
endmodule
