`timescale 1ns/1ps
module byte_enable_tb;
    reg clk = 0;
    reg rst = 1;
    reg [15:0] addr = 0;
    reg we = 0;
    reg re = 0;
    reg [31:0] wdata = 0;
    reg [3:0] be = 0;
    reg [31:0] gpio_in = 0;
    reg uart_rx = 1;
    reg spi_miso = 1;
    wire [31:0] rdata;
    wire [31:0] gpio_out;
    wire uart_tx;
    wire spi_sclk;
    wire spi_cs;
    wire spi_mosi;
    wire irq;
    wire [1:0] irq_id;

    reg [15:0] legacy_addr = 0;
    reg legacy_we = 0;
    reg legacy_re = 0;
    reg [31:0] legacy_wdata = 0;
    wire [31:0] legacy_rdata;
    wire [31:0] legacy_gpio_out;
    wire legacy_uart_tx;
    wire legacy_spi_sclk;
    wire legacy_spi_cs;
    wire legacy_spi_mosi;
    wire legacy_irq;
    wire [1:0] legacy_irq_id;

    integer checks = 0;
    integer errors = 0;

    always #5 clk = ~clk;

    mini_soc_bus dut (
        .clk(clk),
        .rst(rst),
        .addr(addr),
        .we(we),
        .re(re),
        .wdata(wdata),
        .be(be),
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

    mini_soc legacy (
        .clk(clk),
        .rst(rst),
        .addr(legacy_addr),
        .we(legacy_we),
        .re(legacy_re),
        .wdata(legacy_wdata),
        .rdata(legacy_rdata),
        .gpio_in(gpio_in),
        .gpio_out(legacy_gpio_out),
        .uart_rx(uart_rx),
        .uart_tx(legacy_uart_tx),
        .spi_miso(spi_miso),
        .spi_sclk(legacy_spi_sclk),
        .spi_cs(legacy_spi_cs),
        .spi_mosi(legacy_spi_mosi),
        .irq(legacy_irq),
        .irq_id(legacy_irq_id)
    );

    task check;
        input condition;
        input [511:0] label_text;
        begin
            checks = checks + 1;
            if (condition)
                $display("PASS: %0s", label_text);
            else begin
                errors = errors + 1;
                $display("FAIL: %0s", label_text);
            end
        end
    endtask

    task write_bus;
        input [15:0] address;
        input [31:0] value;
        input [3:0] lanes;
        begin
            @(negedge clk);
            addr = address;
            we = 1;
            re = 0;
            wdata = value;
            be = lanes;
            @(posedge clk);
            #1;
            @(negedge clk);
            we = 0;
            be = 0;
        end
    endtask

    task expect_read;
        input [15:0] address;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            @(negedge clk);
            addr = address;
            we = 0;
            re = 0;
            be = 0;
            #1;
            checks = checks + 1;
            if (rdata === expected)
                $display("PASS: %0s", label_text);
            else begin
                errors = errors + 1;
                $display("FAIL: %0s Expected=%08h Actual=%08h",
                         label_text, expected, rdata);
            end
        end
    endtask

    task legacy_write;
        input [15:0] address;
        input [31:0] value;
        begin
            @(negedge clk);
            legacy_addr = address;
            legacy_we = 1;
            legacy_re = 0;
            legacy_wdata = value;
            @(posedge clk);
            #1;
            @(negedge clk);
            legacy_we = 0;
        end
    endtask

    initial begin
        $display("========== BYTE ENABLE TEST ==========");
        repeat (2) @(negedge clk);
        rst = 0;

        write_bus(16'h0000, 32'h11223344, 4'b1111);
        write_bus(16'h0000, 32'h000000AA, 4'b0001);
        expect_read(16'h0000, 32'h112233AA, "RAM byte lane 0 write");
        write_bus(16'h0000, 32'h0000BB00, 4'b0010);
        expect_read(16'h0000, 32'h1122BBAA, "RAM byte lane 1 write");
        write_bus(16'h0000, 32'h00CC0000, 4'b0100);
        expect_read(16'h0000, 32'h11CCBBAA, "RAM byte lane 2 write");
        write_bus(16'h0000, 32'hDD000000, 4'b1000);
        expect_read(16'h0000, 32'hDDCCBBAA, "RAM byte lane 3 write");
        write_bus(16'h0000, 32'h00001234, 4'b0011);
        expect_read(16'h0000, 32'hDDCC1234, "RAM low halfword write");
        write_bus(16'h0000, 32'h56780000, 4'b1100);
        expect_read(16'h0000, 32'h56781234, "RAM high halfword write");
        write_bus(16'h0000, 32'hDEADBEEF, 4'b1111);
        expect_read(16'h0000, 32'hDEADBEEF, "RAM full-word write");

        write_bus(16'h1000, 32'h11223344, 4'b1111);
        write_bus(16'h1000, 32'h0000AA00, 4'b0010);
        check(gpio_out === 32'h1122AA44, "GPIO output merges byte lane 1");
        write_bus(16'h1000, 32'hBB000000, 4'b1000);
        check(gpio_out === 32'hBB22AA44, "GPIO output merges byte lane 3");

        write_bus(16'h2008, 32'h11223344, 4'b1111);
        write_bus(16'h2008, 32'h0000AA00, 4'b0010);
        expect_read(16'h2008, 32'h1122AA44, "Timer period merges byte lane 1");
        write_bus(16'h2000, 32'h00000001, 4'b0001);
        write_bus(16'h2000, 32'h00000000, 4'b0010);
        expect_read(16'h2000, 32'h00000001, "Timer control ignores nonzero lanes");
        write_bus(16'h2000, 32'h00000000, 4'b0001);
        expect_read(16'h2000, 32'h00000000, "Timer control updates from lane 0");

        write_bus(16'h3008, 32'h00001122, 4'b0011);
        write_bus(16'h3008, 32'h000000AA, 4'b0001);
        expect_read(16'h3008, 32'h000011AA, "UART baud merges low byte");
        write_bus(16'h3008, 32'h0000BB00, 4'b0010);
        expect_read(16'h3008, 32'h0000BBAA, "UART baud merges high byte");
        write_bus(16'h300C, 32'h00000002, 4'b0001);
        write_bus(16'h300C, 32'h00000001, 4'b0010);
        expect_read(16'h300C, 32'h00000002, "UART CONFIG ignores lane 1");
        write_bus(16'h300C, 32'h00000001, 4'b0001);
        expect_read(16'h300C, 32'h00000001, "UART CONFIG updates from lane 0");

        write_bus(16'h3000, 32'h00000055, 4'b0010);
        check(!dut.uart_unit.tx_start, "UART DATA does not trigger from lane 1");
        write_bus(16'h3000, 32'h0000005A, 4'b0001);
        check(dut.uart_unit.tx_start, "UART DATA lane 0 triggers TX");

        write_bus(16'h4000, 32'h0000005A, 4'b0010);
        check(dut.spi_unit.tx_data === 8'h00, "SPI DATA ignores lane 1");
        write_bus(16'h4000, 32'h000000A5, 4'b0001);
        check(dut.spi_unit.tx_data === 8'hA5, "SPI DATA updates from lane 0");

        write_bus(16'h400C, 32'h00001122, 4'b0011);
        write_bus(16'h400C, 32'h000000AA, 4'b0001);
        expect_read(16'h400C, 32'h000011AA, "SPI divider merges low byte");
        write_bus(16'h400C, 32'h0000BB00, 4'b0010);
        expect_read(16'h400C, 32'h0000BBAA, "SPI divider merges high byte");

        write_bus(16'h4008, 32'h00000007, 4'b0010);
        check(!dut.spi_unit.start && !dut.spi_unit.cpol && !dut.spi_unit.cpha,
              "SPI CONTROL ignores lane 1 including START");
        write_bus(16'h4008, 32'h00000006, 4'b0001);
        check(!dut.spi_unit.start && dut.spi_unit.cpol && dut.spi_unit.cpha,
              "SPI CONTROL lane 0 updates CPOL and CPHA without START");
        write_bus(16'h4008, 32'h00000001, 4'b0010);
        check(!dut.spi_unit.start, "SPI START does not trigger from lane 1");
        write_bus(16'h4008, 32'h00000001, 4'b0001);
        check(dut.spi_unit.start, "SPI START triggers from lane 0");

        @(negedge clk);
        dut.uart_unit.rx_ready_latched = 1;
        dut.uart_unit.tx_done_latched = 1;
        dut.uart_unit.framing_error_latched = 1;
        dut.uart_unit.parity_error_latched = 1;
        addr = 16'h3000;
        re = 1;
        we = 0;
        be = 0;
        #1;
        check(dut.uart_unit.rx_ready_latched, "UART DATA read sees ready before edge");
        @(posedge clk);
        #1;
        check(!dut.uart_unit.rx_ready_latched, "UART DATA read still clears RX ready");
        @(negedge clk);
        addr = 16'h3004;
        re = 1;
        #1;
        check(rdata[4:1] == 4'b1101,
              "UART STATUS read sees remaining sticky status before edge");
        @(posedge clk);
        #1;
        check(!dut.uart_unit.rx_ready_latched &&
              !dut.uart_unit.tx_done_latched &&
              !dut.uart_unit.framing_error_latched &&
              !dut.uart_unit.parity_error_latched,
              "UART STATUS read still clears sticky status");
        @(negedge clk);
        dut.spi_unit.done_latched = 1;
        addr = 16'h4004;
        re = 1;
        #1;
        check(rdata[1], "SPI STATUS read sees done before edge");
        @(posedge clk);
        #1;
        check(!dut.spi_unit.done_latched, "SPI STATUS read still clears done");
        @(negedge clk);
        re = 0;

        gpio_in = 32'd1;
        repeat (5) @(posedge clk);
        expect_read(16'h5000, 32'h00000001, "GPIO event becomes pending");
        write_bus(16'h5004, 32'h00000001, 4'b0010);
        expect_read(16'h5004, 32'h00000000, "IRQ ENABLE ignores lane 1");
        write_bus(16'h5004, 32'h00000001, 4'b0001);
        expect_read(16'h5004, 32'h00000001, "IRQ ENABLE updates from lane 0");
        write_bus(16'h500C, 32'h00000001, 4'b0010);
        expect_read(16'h500C, 32'h00000000, "IRQ GLOBAL ignores lane 1");
        write_bus(16'h500C, 32'h00000001, 4'b0001);
        expect_read(16'h500C, 32'h00000001, "IRQ GLOBAL updates from lane 0");
        check(irq && irq_id == 2'd0, "GPIO IRQ asserts after lane-0 enables");
        write_bus(16'h5008, 32'h00000001, 4'b0010);
        expect_read(16'h5000, 32'h00000001, "IRQ CLEAR ignores unstrobed lane 0");
        write_bus(16'h5008, 32'h00000001, 4'b0001);
        expect_read(16'h5000, 32'h00000000, "IRQ CLEAR applies lane-0 W1C");

        legacy_write(16'h0000, 32'h12345678);
        legacy_addr = 16'h0000;
        #1;
        check(legacy_rdata === 32'h12345678,
              "Legacy mini_soc full-word RAM access is preserved");
        legacy_write(16'h1000, 32'hA5A55A5A);
        check(legacy_gpio_out === 32'hA5A55A5A,
              "Legacy mini_soc full-word GPIO write is preserved");

        $display("BYTE ENABLE CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("BYTE ENABLE TEST: ALL PASSED");
        else
            $display("BYTE ENABLE TEST: FAILED");
        $finish;
    end
endmodule
