`timescale 1ns/1ps
module mini_soc (
    input clk,
    input rst,
    input [15:0] addr,
    input we,
    input re,
    input [31:0] wdata,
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
    mini_soc_bus bus_backend (
        .clk(clk),
        .rst(rst),
        .addr(addr),
        .we(we),
        .re(re),
        .wdata(wdata),
        .be(4'b1111),
        .rdata(rdata),
        .gpio_in(gpio_in),
        .gpio_out(gpio_out),
        .uart_rx(uart_rx),
        .uart_tx(uart_tx),
        .spi_miso(spi_miso),
        .spi_sclk(spi_sclk),
        .spi_cs(spi_cs),
        .spi_mosi(spi_mosi),
        .irq(irq),
        .irq_id(irq_id)
    );
endmodule
