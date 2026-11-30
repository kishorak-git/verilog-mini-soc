`timescale 1ns/1ps
module irq_controller_tb;
    reg clk = 0;
    reg rst = 1;
    reg sel = 0;
    reg [11:0] offset = 0;
    reg we = 0;
    reg [31:0] wdata = 0;
    reg [3:0] be = 4'b1111;
    reg [31:0] gpio_in = 0;
    reg timer_event = 0;
    reg uart_event = 0;
    reg spi_event = 0;
    wire [31:0] rdata;
    wire irq;
    wire [1:0] irq_id;
    integer checks = 0;
    integer errors = 0;

    always #5 clk = ~clk;

    irq_controller dut (
        .clk(clk),
        .rst(rst),
        .sel(sel),
        .offset(offset),
        .we(we),
        .wdata(wdata),
        .be(be),
        .gpio_in(gpio_in),
        .timer_event(timer_event),
        .uart_event(uart_event),
        .spi_event(spi_event),
        .rdata(rdata),
        .irq(irq),
        .irq_id(irq_id)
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

    task write_reg;
        input [11:0] address;
        input [31:0] value;
        begin
            @(negedge clk);
            sel = 1;
            we = 1;
            offset = address;
            wdata = value;
            @(negedge clk);
            we = 0;
            sel = 0;
        end
    endtask

    task read_expect;
        input [11:0] address;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            @(negedge clk);
            sel = 1;
            we = 0;
            offset = address;
            #1;
            checks = checks + 1;
            if (rdata === expected)
                $display("PASS: %0s", label_text);
            else begin
                errors = errors + 1;
                $display("FAIL: %0s Expected=%08h Actual=%08h",
                         label_text, expected, rdata);
            end
            @(negedge clk);
            sel = 0;
        end
    endtask

    task pulse_events;
        input [2:0] event_bits;
        begin
            @(negedge clk);
            {spi_event, uart_event, timer_event} = event_bits;
            @(negedge clk);
            timer_event = 0;
            uart_event = 0;
            spi_event = 0;
        end
    endtask

    initial begin
        $display("========== INTERRUPT CONTROLLER TEST ==========");
        repeat (3) @(negedge clk);
        gpio_in = 32'h00000001;
        #1;
        check(dut.gpio_sync0 == 0 && dut.gpio_sync1 == 0 &&
              dut.gpio_previous == 0,
              "GPIO synchronizer reset uses constant values");
        read_expect(12'h000, 32'd0, "PENDING reset default");
        read_expect(12'h004, 32'd0, "ENABLE reset default");
        read_expect(12'h00C, 32'd0, "GLOBAL reset default");
        read_expect(12'h010, 32'd0, "CAUSE reset default");
        check(!irq, "IRQ reset default is deasserted");
        read_expect(12'h008, 32'd0, "CLEAR register reads as zero");
        read_expect(12'h014, 32'd0, "invalid offset reads as zero");
        @(negedge clk);
        sel = 0;
        offset = 12'h000;
        #1;
        check(rdata == 0, "deselected PENDING read returns zero");
        @(negedge clk);

        gpio_in = 0;
        rst = 0;
        gpio_in = 32'h00000001;
        repeat (4) @(negedge clk);
        read_expect(12'h000, 32'h00000001,
                    "GPIO rising transition immediately after reset is captured");
        write_reg(12'h008, 32'h00000001);
        gpio_in = 0;
        repeat (4) @(negedge clk);
        read_expect(12'h000, 32'h00000001,
                    "GPIO falling transition immediately after reset is captured");
        write_reg(12'h008, 32'h00000001);

        pulse_events(3'b111);
        gpio_in = 32'h00000001;
        repeat (4) @(negedge clk);
        read_expect(12'h000, 32'h0000000F,
                    "disabled timer, UART, SPI and GPIO events remain pending");
        check(!irq, "disabled pending events do not assert IRQ");

        write_reg(12'h004, 32'h00000004);
        read_expect(12'h010, 32'h00000006,
                    "CAUSE shows enabled UART despite masked higher-priority sources");
        check(!irq, "GLOBAL reset state masks enabled pending interrupt");
        write_reg(12'h00C, 32'h00000001);
        check(irq && irq_id == 2'd2, "GLOBAL enable asserts selected UART IRQ");
        read_expect(12'h010, 32'h00000006, "CAUSE valid and UART ID");
        write_reg(12'h00C, 32'h00000000);
        check(!irq && irq_id == 2'd2,
              "disabling GLOBAL masks a pending enabled source");
        read_expect(12'h010, 32'h00000006,
                    "CAUSE remains valid while GLOBAL is disabled");
        write_reg(12'h00C, 32'h00000001);
        check(irq && irq_id == 2'd2,
              "re-enabling GLOBAL exposes the still-pending source");
        write_reg(12'h004, 32'h00000000);
        check(!irq && irq_id == 2'd0,
              "disabling individual source masks its pending event");
        read_expect(12'h010, 32'h00000000,
                    "CAUSE is invalid when all pending sources are disabled");
        write_reg(12'h004, 32'h00000004);
        check(irq && irq_id == 2'd2,
              "re-enabling individual source exposes pending event");

        write_reg(12'h004, 32'h0000000F);
        check(irq && irq_id == 2'd0, "GPIO has highest fixed priority");
        read_expect(12'h010, 32'h00000004, "CAUSE selects GPIO");
        write_reg(12'h008, 32'h00000001);
        check(irq && irq_id == 2'd1, "Timer becomes highest after GPIO clear");
        read_expect(12'h010, 32'h00000005, "CAUSE selects Timer");
        write_reg(12'h008, 32'h00000002);
        check(irq && irq_id == 2'd2, "UART becomes highest after Timer clear");
        write_reg(12'h008, 32'h00000004);
        check(irq && irq_id == 2'd3, "SPI becomes highest after UART clear");
        read_expect(12'h010, 32'h00000007, "CAUSE selects SPI");
        write_reg(12'h008, 32'h00000008);
        check(!irq && irq_id == 2'd0, "clearing last pending source deasserts IRQ");
        read_expect(12'h000, 32'd0, "W1C clears selected pending sources");

        gpio_in = 0;
        repeat (4) @(negedge clk);
        read_expect(12'h000, 32'h00000001,
                    "GPIO falling edge creates a pending event");
        write_reg(12'h008, 32'h00000001);
        check(!irq, "GPIO falling-edge pending clears and deasserts IRQ");

        pulse_events(3'b000);
        @(negedge clk);
        timer_event = 1;
        @(negedge clk);
        timer_event = 0;
        spi_event = 1;
        @(negedge clk);
        spi_event = 0;
        read_expect(12'h000, 32'h0000000A,
                    "back-to-back Timer and SPI events accumulate");
        write_reg(12'h008, 32'h0000000A);
        read_expect(12'h000, 32'd0, "back-to-back event pending bits clear");

        @(negedge clk);
        sel = 1;
        we = 1;
        offset = 12'h008;
        wdata = 32'h00000004;
        uart_event = 1;
        @(posedge clk);
        #1;
        check(dut.pending[2], "new UART event wins over simultaneous W1C");
        @(negedge clk);
        we = 0;
        uart_event = 0;
        sel = 0;
        read_expect(12'h000, 32'h00000004,
                    "simultaneous clear and event retain pending bit");
        write_reg(12'h008, 32'h00000004);
        repeat (3) @(negedge clk);
        read_expect(12'h000, 32'd0,
                    "cleared one-cycle event does not repeat from a sticky source");
        check(!irq, "IRQ remains deasserted after final W1C");

        $display("IRQ CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("IRQ TEST: ALL PASSED");
        else
            $display("IRQ TEST: FAILED");
        $finish;
    end
endmodule
