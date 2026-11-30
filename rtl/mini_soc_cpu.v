module mini_soc_cpu #(
    parameter INIT_FILE = ""
) (
    input clk,
    input rst,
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
    wire [31:0] imem_addr;
    wire [31:0] imem_data;
    wire imem_fault;
    wire imem_misaligned;

    wire dmem_req;
    wire dmem_we;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire [1:0] dmem_size;
    wire dmem_unsigned;
    wire [31:0] dmem_rdata;
    wire dmem_fault;

    wire [15:0] bus_addr;
    wire bus_we;
    wire bus_re;
    wire [31:0] bus_wdata;
    wire [3:0] bus_be;
    wire [31:0] bus_rdata;

    rv32i_core core (
        .clk(clk),
        .rst(rst),
        .imem_addr(imem_addr),
        .imem_data(imem_data),
        .imem_fault(imem_fault),
        .dmem_req(dmem_req),
        .dmem_we(dmem_we),
        .dmem_addr(dmem_addr),
        .dmem_wdata(dmem_wdata),
        .dmem_size(dmem_size),
        .dmem_unsigned(dmem_unsigned),
        .dmem_rdata(dmem_rdata),
        .dmem_fault(dmem_fault),
        .irq(irq)
    );

    rv32i_imem #(
        .INIT_FILE(INIT_FILE)
    ) imem (
        .addr(imem_addr),
        .instr(imem_data),
        .access_fault(imem_fault),
        .misaligned(imem_misaligned)
    );

    cpu_soc_adapter adapter (
        .req(dmem_req),
        .we(dmem_we),
        .addr(dmem_addr),
        .store_data(dmem_wdata),
        .size(dmem_size),
        .unsigned_load(dmem_unsigned),
        .bus_rdata(bus_rdata),
        .load_data(dmem_rdata),
        .fault(dmem_fault),
        .bus_addr(bus_addr),
        .bus_we(bus_we),
        .bus_re(bus_re),
        .bus_wdata(bus_wdata),
        .bus_be(bus_be)
    );

    mini_soc_bus bus_backend (
        .clk(clk),
        .rst(rst),
        .addr(bus_addr),
        .we(bus_we),
        .re(bus_re),
        .wdata(bus_wdata),
        .be(bus_be),
        .rdata(bus_rdata),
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
