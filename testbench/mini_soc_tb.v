`timescale 1ns/1ps
module spi_slave_model (
    input rst,
    input cs,
    input sclk,
    input mosi,
    input cpol,
    input cpha,
    output reg miso,
    output reg [7:0] rx_data,
    output reg rx_done
);
    reg [7:0] rx_shift;
    reg [3:0] rx_count;
    reg [3:0] tx_count;
    reg [7:0] tx_data;
    reg frame_active;
    reg previous_sclk;
    reg previous_cs;

    always @(posedge sclk or negedge sclk or posedge cs or negedge cs or posedge rst) begin
        if (rst) begin
            rx_shift <= 0;
            rx_data <= 0;
            rx_count <= 0;
            rx_done <= 0;
            tx_count <= 0;
            miso <= 1;
            frame_active <= 0;
            previous_sclk <= 0;
            previous_cs <= 1;
        end else begin
            if (sclk !== previous_sclk) begin
                previous_sclk <= sclk;
                if (frame_active) begin
                    if (((sclk != cpol) ^ cpha) == 1'b1) begin
                        if (rx_count < 8) begin
                            rx_shift <= {rx_shift[6:0], mosi};
                            if (rx_count == 7) begin
                                rx_data <= {rx_shift[6:0], mosi};
                                rx_count <= 8;
                                rx_done <= 1;
                            end else begin
                                rx_count <= rx_count + 1'b1;
                            end
                        end
                    end else if (tx_count < 8) begin
                        miso <= tx_data[7-tx_count];
                        tx_count <= tx_count + 1'b1;
                    end
                end
            end
            if (cs !== previous_cs) begin
                previous_cs <= cs;
                if (!cs) begin
                    frame_active <= 1;
                    rx_shift <= 0;
                    rx_count <= 0;
                    rx_done <= 0;
                    if (cpha) begin
                        tx_count <= 0;
                        miso <= 1;
                    end else begin
                        tx_count <= 1;
                        miso <= tx_data[7];
                    end
                end else begin
                    frame_active <= 0;
                    tx_count <= 0;
                    miso <= 1;
                end
            end
        end
    end

    initial begin
        tx_data = 8'h3C;
        rx_data = 0;
        rx_done = 0;
        rx_shift = 0;
        rx_count = 0;
        tx_count = 0;
        miso = 1;
        frame_active = 0;
        previous_sclk = 0;
        previous_cs = 1;
    end
endmodule

module mini_soc_tb;

    reg clk;
    reg rst;
    reg [15:0] addr;
    reg we;
    reg re;
    reg [31:0] wdata;
    wire [31:0] rdata;

    reg [31:0] gpio_in;
    wire [31:0] gpio_out;

    wire uart_rx;
    wire uart_tx;

    wire spi_sclk;
    wire spi_cs;
    wire spi_mosi;
    wire spi_miso;
    wire irq;
    wire [1:0] irq_id;

    wire [7:0] spi_rx_data;
    wire spi_rx_done;
    reg spi_slave_cpol;
    reg spi_slave_cpha;

    integer checks;
    integer errors;
    integer uart_seen;
    integer spi_seen;
    integer region_index;
    integer reset_wait;

    assign uart_rx = uart_tx;

    mini_soc dut (
        .clk(clk),
        .rst(rst),
        .addr(addr),
        .we(we),
        .re(re),
        .wdata(wdata),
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

    spi_slave_model spi_slave (
        .rst(rst),
        .cs(spi_cs),
        .sclk(spi_sclk),
        .mosi(spi_mosi),
        .cpol(spi_slave_cpol),
        .cpha(spi_slave_cpha),
        .miso(spi_miso),
        .rx_data(spi_rx_data),
        .rx_done(spi_rx_done)
    );

    always #5 clk = ~clk;

    task write_reg;
        input [15:0] address;
        input [31:0] value;
        begin
            @(negedge clk);
            addr = address;
            wdata = value;
            we = 1;
            re = 0;
            @(negedge clk);
            we = 0;
        end
    endtask

    task read_check;
        input [15:0] address;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            @(negedge clk);
            addr = address;
            we = 0;
            re = 1;
            #1;
            checks = checks + 1;
            if (rdata === expected) begin
                $display("PASS: %0s", label_text);
            end else begin
                errors = errors + 1;
                $display("FAIL: %0s Expected=%h Actual=%h",
                         label_text, expected, rdata);
            end
            @(negedge clk);
            re = 0;
        end
    endtask

    task check_decoder;
        input [15:0] address;
        input [5:0] expected_select;
        input [511:0] label_text;
        reg [5:0] actual_select;
        begin
            addr = address;
            we = 0;
            re = 0;
            #1;
            actual_select = {dut.bus_backend.sel_irq, dut.bus_backend.sel_spi,
                             dut.bus_backend.sel_uart, dut.bus_backend.sel_timer,
                             dut.bus_backend.sel_gpio, dut.bus_backend.sel_ram};
            checks = checks + 1;
            if (actual_select === expected_select) begin
                $display("PASS: %0s at 0x%04h selects %b",
                         label_text, address, actual_select);
            end else begin
                errors = errors + 1;
                $display("FAIL: %0s at 0x%04h Expected select=%b Actual select=%b",
                         label_text, address, expected_select, actual_select);
            end
        end
    endtask

    task check_bus_read_now;
        input [15:0] address;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            addr = address;
            we = 0;
            re = 0;
            #1;
            checks = checks + 1;
            if (rdata === expected) begin
                $display("PASS: %0s", label_text);
            end else begin
                errors = errors + 1;
                $display("FAIL: %0s Expected=%h Actual=%h",
                         label_text, expected, rdata);
            end
        end
    endtask

    task record_check;
        input condition;
        input [511:0] label_text;
        begin
            checks = checks + 1;
            if (condition) begin
                $display("PASS: %0s", label_text);
            end else begin
                errors = errors + 1;
                $display("FAIL: %0s", label_text);
            end
        end
    endtask

    initial begin
        $dumpfile("simulation/waves/mini_soc_tb.vcd");
        $dumpvars(0, mini_soc_tb);

        clk = 0;
        rst = 1;
        addr = 0;
        we = 0;
        re = 0;
        wdata = 0;
        gpio_in = 0;
        spi_slave_cpol = 0;
        spi_slave_cpha = 0;
        checks = 0;
        errors = 0;
        uart_seen = 0;
        spi_seen = 0;

        $display("========================================");
        $display("       MINI SOC FULL VERIFICATION");
        $display("========================================");

        repeat (5) @(negedge clk);
        rst = 0;

        $display("\n========== RAM TEST ==========");
        write_reg(16'h0000, 32'h12345678);
        write_reg(16'h0004, 32'hAABBCCDD);
        read_check(16'h0000, 32'h12345678, "RAM first word");
        read_check(16'h0004, 32'hAABBCCDD, "RAM second word");

        $display("\n========== GPIO TEST ==========");
        write_reg(16'h1000, 32'h000000A5);
        read_check(16'h1000, 32'h000000A5, "GPIO output register");

        gpio_in = 32'h0000005A;
        repeat (2) @(negedge clk);
        read_check(16'h1004, 32'h0000005A, "GPIO input register");

        $display("\n========== TIMER TEST ==========");
        write_reg(16'h2008, 32'd5);
        read_check(16'h2008, 32'd5, "Timer period register");

        write_reg(16'h2000, 32'd1);
        read_check(16'h2000, 32'd1, "Timer enabled");

        repeat (2) begin
            @(negedge clk);
            addr = 16'h2004;
            re = 0;
            we = 0;
            #1;
        end
        checks = checks + 1;
        if (rdata > 0 && rdata <= 5)
            $display("PASS: Timer counter is operating");
        else begin
            errors = errors + 1;
            $display("FAIL: Timer counter value=%d", rdata);
        end

        $display("\n========== UART TEST ==========");
        write_reg(16'h3008, 32'd8);
        read_check(16'h3008, 32'd8, "UART divider register");

        write_reg(16'h3000, 32'h41);

        repeat (150) begin
            @(negedge clk);
            if (dut.bus_backend.uart_unit.rx_ready_latched)
                uart_seen = 1;
        end

        checks = checks + 1;
        if (uart_seen) begin
            $display("PASS: UART loopback reception completed");
            read_check(16'h3000, 32'h41, "UART received ASCII A");
        end else begin
            errors = errors + 1;
            $display("FAIL: UART loopback reception timed out");
        end

        $display("\n========== SPI TEST ==========");
        write_reg(16'h400C, 32'd2);
        read_check(16'h400C, 32'd2, "SPI divider register");

        write_reg(16'h4000, 32'hA5);
        write_reg(16'h4008, 32'd1);

        repeat (120) begin
            @(negedge clk);
            if (dut.bus_backend.spi_unit.done_latched)
                spi_seen = 1;
        end

        checks = checks + 1;
        if (spi_seen)
            $display("PASS: SPI transfer completed");
        else begin
            errors = errors + 1;
            $display("FAIL: SPI transfer timed out");
        end

        if (spi_seen) begin
            read_check(16'h4000, 32'h3C, "SPI master received 3C");

            checks = checks + 1;
            if (spi_rx_data === 8'hA5)
                $display("PASS: SPI slave received A5");
            else begin
                errors = errors + 1;
                $display("FAIL: SPI slave received %h", spi_rx_data);
            end
        end

        $display("\n========== ADDRESS DECODER TEST ==========");
        read_check(16'h6000, 32'd0, "Invalid address returns zero");

        for (region_index = 0; region_index < 16; region_index = region_index + 1) begin
            check_decoder({region_index[3:0], 12'h000},
                          region_index < 6 ? (6'b000001 << region_index) : 6'b000000,
                          "high-nibble address decode");
            if (region_index >= 6)
                read_check({region_index[3:0], 12'h000}, 32'd0,
                           "unmapped high-nibble read returns zero");
        end

        check_decoder(16'h0FFF, 6'b000001, "0FFF selects RAM");
        check_decoder(16'h1000, 6'b000010, "1000 selects GPIO");
        check_decoder(16'h1FFF, 6'b000010, "1FFF selects GPIO");
        check_decoder(16'h2000, 6'b000100, "2000 selects Timer");
        check_decoder(16'h2FFF, 6'b000100, "2FFF selects Timer");
        check_decoder(16'h3000, 6'b001000, "3000 selects UART");
        check_decoder(16'h3FFF, 6'b001000, "3FFF selects UART");
        check_decoder(16'h4000, 6'b010000, "4000 selects SPI");
        check_decoder(16'h4FFF, 6'b010000, "4FFF selects SPI");
        check_decoder(16'h5000, 6'b100000, "5000 selects interrupt controller");

        read_check(16'h5004, 32'd0, "interrupt ENABLE resets to zero");

        for (region_index = 6; region_index < 16; region_index = region_index + 1)
            write_reg({region_index[3:0], 12'h000}, 32'hDEAD0000 | region_index);

        read_check(16'h0000, 32'h12345678, "unmapped writes preserve RAM");
        read_check(16'h1000, 32'h000000A5, "unmapped writes preserve GPIO output");
        read_check(16'h2008, 32'd5, "unmapped writes preserve Timer period");
        read_check(16'h3008, 32'd8, "unmapped writes preserve UART divider");
        read_check(16'h400C, 32'd2, "unmapped writes preserve SPI divider");

        $display("\n========== BUS TRANSACTION TEST ==========");
        @(negedge clk);
        addr = 16'h0020;
        wdata = 32'h11223344;
        we = 1;
        re = 0;
        @(negedge clk);
        addr = 16'h1000;
        wdata = 32'h5A5AA5A5;
        @(negedge clk);
        addr = 16'h2008;
        wdata = 32'd100;
        @(negedge clk);
        addr = 16'h3008;
        wdata = 32'd12;
        @(negedge clk);
        addr = 16'h400C;
        wdata = 32'd3;
        @(negedge clk);
        we = 0;

        check_bus_read_now(16'h0020, 32'h11223344,
                           "back-to-back writes isolated RAM word");
        check_bus_read_now(16'h1000, 32'h5A5AA5A5,
                           "back-to-back writes isolated GPIO output");
        check_bus_read_now(16'h2008, 32'd100,
                           "back-to-back writes isolated Timer period");
        check_bus_read_now(16'h3008, 32'd12,
                           "back-to-back writes isolated UART divider");
        check_bus_read_now(16'h400C, 32'd3,
                           "back-to-back writes isolated SPI divider");

        @(negedge clk);
        addr = 16'h1000;
        wdata = 32'hC0FFEE11;
        we = 1;
        re = 0;
        #1;
        record_check(rdata === 32'h5A5AA5A5,
                     "GPIO write is not visible before the active clock edge");
        @(posedge clk);
        #1;
        record_check(rdata === 32'hC0FFEE11,
                     "GPIO write becomes visible after the active clock edge");
        @(negedge clk);
        we = 0;

        check_bus_read_now(16'h0020, 32'h11223344,
                           "RAM read responds combinationally");
        check_bus_read_now(16'h1000, 32'hC0FFEE11,
                           "address change selects GPIO read without a clock");

        @(negedge clk);
        addr = 16'h1000;
        wdata = 32'hA55A6996;
        we = 1;
        re = 1;
        #1;
        record_check(rdata === 32'hC0FFEE11,
                     "GPIO simultaneous read/write returns old value before edge");
        @(posedge clk);
        #1;
        record_check(rdata === 32'hA55A6996,
                     "GPIO write proceeds with simultaneous read enable");
        @(negedge clk);
        we = 0;
        re = 0;

        @(negedge clk);
        addr = 16'h4004;
        wdata = 32'hFFFFFFFF;
        we = 1;
        re = 1;
        #1;
        record_check(rdata[1] === 1'b1,
                     "SPI done is set before simultaneous STATUS read/write");
        @(posedge clk);
        #1;
        record_check(rdata[1] === 1'b0,
                     "SPI STATUS read clears done with write enable asserted");
        @(negedge clk);
        we = 0;
        re = 0;

        check_bus_read_now(16'h1008, 32'd0, "GPIO invalid offset returns zero");
        check_bus_read_now(16'h200C, 32'd0, "Timer invalid offset returns zero");
        check_bus_read_now(16'h3010, 32'd0, "UART invalid offset returns zero");
        check_bus_read_now(16'h4010, 32'd0, "SPI invalid offset returns zero");

        write_reg(16'h0020, 32'h89ABCDEF);
        check_bus_read_now(16'h0020, 32'h89ABCDEF, "RAM aligned word address");
        check_bus_read_now(16'h0021, 32'h89ABCDEF, "RAM address +1 aliases same word");
        check_bus_read_now(16'h0022, 32'h89ABCDEF, "RAM address +2 aliases same word");
        check_bus_read_now(16'h0023, 32'h89ABCDEF, "RAM address +3 aliases same word");
        write_reg(16'h0024, 32'h76543210);
        check_bus_read_now(16'h0024, 32'h76543210, "RAM next word has independent data");
        check_bus_read_now(16'h0020, 32'h89ABCDEF, "RAM adjacent word remains unchanged");

        @(negedge clk);
        addr = 16'h1000;
        wdata = 32'h11111111;
        we = 1;
        re = 0;
        @(posedge clk);
        #1;
        record_check(rdata === 32'h11111111,
                     "sustained GPIO write-enable writes first clock value");
        @(negedge clk);
        wdata = 32'h22222222;
        @(posedge clk);
        #1;
        record_check(rdata === 32'h22222222,
                     "sustained GPIO write-enable writes next clock value");
        @(negedge clk);
        we = 0;

        $display("\n========== RESET AND CONTROL TEST ==========");
        write_reg(16'h3008, 32'd4);
        write_reg(16'h400C, 32'd2);
        write_reg(16'h3000, 32'h000000A5);
        write_reg(16'h4000, 32'h0000005A);
        write_reg(16'h4008, 32'd1);

        reset_wait = 0;
        while (reset_wait < 20 &&
               !(dut.bus_backend.uart_unit.tx_busy &&
                 dut.bus_backend.spi_unit.busy)) begin
            @(negedge clk);
            reset_wait = reset_wait + 1;
        end
        record_check(reset_wait < 20 && dut.bus_backend.uart_unit.tx_busy &&
                     dut.bus_backend.spi_unit.busy && !spi_cs,
                     "UART and SPI are active before reset");

        @(negedge clk);
        rst = 1;
        we = 0;
        re = 0;
        #1;
        record_check(!dut.bus_backend.uart_unit.tx_busy &&
                     !dut.bus_backend.spi_unit.busy &&
                     uart_tx && spi_cs && !spi_sclk && !spi_mosi,
                     "reset aborts active transfers and restores serial idle outputs");

        check_bus_read_now(16'h1000, 32'd0, "GPIO output reset default");
        check_bus_read_now(16'h1004, 32'd0, "GPIO input reset default");
        check_bus_read_now(16'h2000, 32'd0, "Timer control reset default");
        check_bus_read_now(16'h2004, 32'd0, "Timer counter reset default");
        check_bus_read_now(16'h2008, 32'd0, "Timer period reset default");
        check_bus_read_now(16'h3000, 32'd0, "UART receive-data reset default");
        check_bus_read_now(16'h3004, 32'd0, "UART status reset default");
        check_bus_read_now(16'h3008, 32'd8, "UART baud reset default");
        check_bus_read_now(16'h300C, 32'd0, "UART parity configuration reset default");
        check_bus_read_now(16'h4000, 32'd0, "SPI receive-data reset default");
        check_bus_read_now(16'h4004, 32'd0, "SPI status reset default");
        check_bus_read_now(16'h4008, 32'd0, "SPI control reset default");
        check_bus_read_now(16'h400C, 32'd2, "SPI divider reset default");
        check_bus_read_now(16'h5000, 32'd0, "interrupt PENDING reset default");
        check_bus_read_now(16'h5004, 32'd0, "interrupt ENABLE reset default");
        check_bus_read_now(16'h500C, 32'd0, "interrupt GLOBAL reset default");
        check_bus_read_now(16'h5010, 32'd0, "interrupt CAUSE reset default");
        record_check(!irq && irq_id == 2'd0,
                     "interrupt CPU outputs reset default");

        check_bus_read_now(16'h0000, 32'h12345678,
                           "RAM contents persist through reset");
        check_bus_read_now(16'h0004, 32'hAABBCCDD,
                           "second RAM word persists through reset");

        write_reg(16'h0030, 32'h55AA33CC);
        write_reg(16'h1000, 32'hFFFFFFFF);
        write_reg(16'h2008, 32'hFFFFFFFF);
        write_reg(16'h3008, 32'd1);
        write_reg(16'h400C, 32'd1);
        check_bus_read_now(16'h0030, 32'h55AA33CC,
                           "RAM accepts a selected write while reset is asserted");
        check_bus_read_now(16'h1000, 32'd0,
                           "GPIO write is overridden while reset is asserted");
        check_bus_read_now(16'h2008, 32'd0,
                           "Timer write is overridden while reset is asserted");
        check_bus_read_now(16'h3008, 32'd8,
                           "UART write is overridden while reset is asserted");
        check_bus_read_now(16'h400C, 32'd2,
                           "SPI write is overridden while reset is asserted");

        @(negedge clk);
        rst = 0;
        #1;
        check_bus_read_now(16'h1000, 32'd0,
                           "GPIO reset default remains after reset release");
        check_bus_read_now(16'h2008, 32'd0,
                           "Timer reset default remains after reset release");
        check_bus_read_now(16'h3008, 32'd8,
                           "UART reset default remains after reset release");
        check_bus_read_now(16'h400C, 32'd2,
                           "SPI reset default remains after reset release");
        check_bus_read_now(16'h0030, 32'h55AA33CC,
                           "RAM reset-time write remains after reset release");

        write_reg(16'h1000, 32'h0BADF00D);
        write_reg(16'h2008, 32'd17);
        write_reg(16'h3008, 32'd6);
        write_reg(16'h400C, 32'd5);
        check_bus_read_now(16'h1000, 32'h0BADF00D,
                           "GPIO accepts writes after reset release");
        check_bus_read_now(16'h2008, 32'd17,
                           "Timer accepts writes after reset release");
        check_bus_read_now(16'h3008, 32'd6,
                           "UART accepts writes after reset release");
        check_bus_read_now(16'h400C, 32'd5,
                           "SPI accepts writes after reset release");

        @(negedge clk);
        rst = 1;
        #1;
        record_check(gpio_out == 0 && dut.bus_backend.timer_unit.enable == 0 &&
                     dut.bus_backend.uart_unit.tx_busy == 0 &&
                     dut.bus_backend.spi_unit.busy == 0,
                     "second reset cycle clears peripheral state");
        check_bus_read_now(16'h1000, 32'd0,
                           "GPIO default restored by repeated reset");
        check_bus_read_now(16'h2008, 32'd0,
                           "Timer default restored by repeated reset");
        check_bus_read_now(16'h3008, 32'd8,
                           "UART default restored by repeated reset");
        check_bus_read_now(16'h400C, 32'd2,
                           "SPI default restored by repeated reset");
        check_bus_read_now(16'h5000, 32'd0,
                           "interrupt pending resets on repeated reset");
        check_bus_read_now(16'h0000, 32'h12345678,
                           "RAM remains unchanged after repeated reset");
        repeat (2) @(negedge clk);
        rst = 0;

        $display("\n========== INTERRUPT INTEGRATION TEST ==========");
        write_reg(16'h5008, 32'h0000000F);
        write_reg(16'h5004, 32'h0000000F);
        write_reg(16'h500C, 32'h00000001);

        gpio_in = 32'h0000005B;
        repeat (5) @(negedge clk);
        check_bus_read_now(16'h5000, 32'h00000001,
                           "GPIO rising edge sets GPIO pending");
        record_check(irq && irq_id == 2'd0,
                     "GPIO interrupt reaches CPU with highest priority");
        write_reg(16'h5008, 32'h00000001);
        gpio_in = 32'h0000005A;
        repeat (5) @(negedge clk);
        check_bus_read_now(16'h5000, 32'h00000001,
                           "GPIO falling edge sets GPIO pending");
        write_reg(16'h5008, 32'h00000001);

        write_reg(16'h2008, 32'd1);
        write_reg(16'h2000, 32'd1);
        repeat (3) @(negedge clk);
        write_reg(16'h2000, 32'd0);
        check_bus_read_now(16'h5000, 32'h00000002,
                           "Timer terminal count sets Timer pending");
        record_check(irq && irq_id == 2'd1,
                     "Timer interrupt reaches CPU after GPIO is cleared");
        write_reg(16'h5008, 32'h00000002);

        write_reg(16'h3008, 32'd4);
        write_reg(16'h3000, 32'h00000035);
        reset_wait = 0;
        while (reset_wait < 200 &&
               (!dut.bus_backend.interrupt_controller.pending[2] ||
                dut.bus_backend.uart_unit.tx_busy)) begin
            @(negedge clk);
            reset_wait = reset_wait + 1;
        end
        repeat (2) @(negedge clk);
        record_check(reset_wait < 200 &&
                     dut.bus_backend.interrupt_controller.pending[2] &&
                     !dut.bus_backend.uart_unit.tx_busy,
                     "UART TX/RX event sets UART pending after frame completion");
        record_check(irq && irq_id == 2'd2,
                     "UART interrupt reaches CPU after higher-priority sources clear");
        write_reg(16'h5008, 32'h00000004);

        write_reg(16'h400C, 32'd1);
        write_reg(16'h4000, 32'h000000A5);
        write_reg(16'h4008, 32'd1);
        reset_wait = 0;
        while (reset_wait < 120 &&
               !dut.bus_backend.interrupt_controller.pending[3]) begin
            @(negedge clk);
            reset_wait = reset_wait + 1;
        end
        record_check(reset_wait < 120 &&
                     dut.bus_backend.interrupt_controller.pending[3],
                     "SPI completion event sets SPI pending");
        record_check(irq && irq_id == 2'd3,
                     "SPI interrupt reaches CPU after higher-priority sources clear");
        write_reg(16'h5008, 32'h00000008);
        record_check(!irq, "clearing integrated SPI pending deasserts CPU IRQ");

        $display("\n========================================");
        if (errors == 0)
            $display("MINI SOC: ALL TESTS PASSED");
        else
            $display("MINI SOC: %0d TESTS FAILED", errors);

        $display("Checks: %0d  Errors: %0d", checks, errors);
        $display("========================================");

        $finish;
    end
endmodule
