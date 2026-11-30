`timescale 1ns/1ps
module mini_soc_bus (
    input clk,
    input rst,
    input [15:0] addr,
    input we,
    input re,
    input [31:0] wdata,
    input [3:0] be,
    output [31:0] rdata,
    input [31:0] gpio_in,
    output [31:0] gpio_out,
    input uart_rx,
    output uart_tx,
    input spi_miso,
    output spi_sclk,
    output spi_cs,
    output spi_mosi,
    output irq,
    output [1:0] irq_id
);
    wire sel_ram = (addr[15:12] == 4'h0);
    wire sel_gpio = (addr[15:12] == 4'h1);
    wire sel_timer = (addr[15:12] == 4'h2);
    wire sel_uart = (addr[15:12] == 4'h3);
    wire sel_spi = (addr[15:12] == 4'h4);
    wire sel_irq = (addr[15:12] == 4'h5);

    wire [31:0] ram_rdata;
    wire [31:0] gpio_rdata;
    wire [31:0] timer_rdata;
    wire [31:0] uart_rdata;
    wire [31:0] spi_rdata;
    wire [31:0] irq_rdata;
    wire timer_irq_event;
    wire uart_irq_event;
    wire spi_irq_event;

    ram ram_unit (
        .clk(clk),
        .sel(sel_ram),
        .offset(addr[11:0]),
        .we(we),
        .wdata(wdata),
        .be(be),
        .rdata(ram_rdata)
    );

    gpio gpio_unit (
        .clk(clk),
        .rst(rst),
        .sel(sel_gpio),
        .offset(addr[11:0]),
        .we(we),
        .wdata(wdata),
        .be(be),
        .pin_in(gpio_in),
        .pin_out(gpio_out),
        .rdata(gpio_rdata)
    );

    timer timer_unit (
        .clk(clk),
        .rst(rst),
        .sel(sel_timer),
        .offset(addr[11:0]),
        .we(we),
        .wdata(wdata),
        .be(be),
        .rdata(timer_rdata),
        .irq_event(timer_irq_event)
    );

    uart_bus uart_unit (
        .clk(clk),
        .rst(rst),
        .sel(sel_uart),
        .offset(addr[11:0]),
        .we(we),
        .re(re),
        .wdata(wdata),
        .be(be),
        .rx(uart_rx),
        .tx(uart_tx),
        .rdata(uart_rdata),
        .irq_event(uart_irq_event)
    );

    spi_bus spi_unit (
        .clk(clk),
        .rst(rst),
        .sel(sel_spi),
        .offset(addr[11:0]),
        .we(we),
        .re(re),
        .wdata(wdata),
        .be(be),
        .miso(spi_miso),
        .sclk(spi_sclk),
        .cs(spi_cs),
        .mosi(spi_mosi),
        .rdata(spi_rdata),
        .irq_event(spi_irq_event)
    );

    irq_controller interrupt_controller (
        .clk(clk),
        .rst(rst),
        .sel(sel_irq),
        .offset(addr[11:0]),
        .we(we),
        .wdata(wdata),
        .be(be),
        .gpio_in(gpio_in),
        .timer_event(timer_irq_event),
        .uart_event(uart_irq_event),
        .spi_event(spi_irq_event),
        .rdata(irq_rdata),
        .irq(irq),
        .irq_id(irq_id)
    );

    assign rdata = sel_ram ? ram_rdata :
                   sel_gpio ? gpio_rdata :
                   sel_timer ? timer_rdata :
                   sel_uart ? uart_rdata :
                   sel_spi ? spi_rdata :
                   sel_irq ? irq_rdata : 32'd0;
endmodule
