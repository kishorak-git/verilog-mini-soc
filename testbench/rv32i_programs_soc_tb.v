`timescale 1ns/1ps
module rv32i_programs_soc_tb;
    reg clk;
    reg rst;
    reg [31:0] gpio_in;
    reg uart_rx;
    reg spi_miso;

    wire [31:0] arithmetic_gpio;
    wire arithmetic_irq;
    wire [1:0] arithmetic_irq_id;
    wire [31:0] branches_gpio;
    wire branches_irq;
    wire [1:0] branches_irq_id;
    wire [31:0] ram_gpio;
    wire ram_irq;
    wire [1:0] ram_irq_id;
    wire [31:0] io_gpio;
    wire io_irq;
    wire [1:0] io_irq_id;
    wire [31:0] interrupt_gpio;
    wire interrupt_irq;
    wire [1:0] interrupt_irq_id;

    wire arithmetic_uart_tx;
    wire arithmetic_spi_sclk;
    wire arithmetic_spi_cs;
    wire arithmetic_spi_mosi;
    wire branches_uart_tx;
    wire branches_spi_sclk;
    wire branches_spi_cs;
    wire branches_spi_mosi;
    wire ram_uart_tx;
    wire ram_spi_sclk;
    wire ram_spi_cs;
    wire ram_spi_mosi;
    wire io_uart_tx;
    wire io_spi_sclk;
    wire io_spi_cs;
    wire io_spi_mosi;
    wire interrupt_uart_tx;
    wire interrupt_spi_sclk;
    wire interrupt_spi_cs;
    wire interrupt_spi_mosi;

    integer checks;
    integer errors;
    integer interrupt_traps;
    reg [31:0] interrupt_trap_pc;
    reg [1:0] interrupt_source_id;

    always #5 clk = ~clk;

    mini_soc_cpu #(
        .INIT_FILE("software/programs/arithmetic_logic.hex")
    ) arithmetic_soc (
        .clk(clk), .rst(rst), .gpio_in(gpio_in), .gpio_out(arithmetic_gpio),
        .uart_rx(uart_rx), .uart_tx(arithmetic_uart_tx),
        .spi_miso(spi_miso), .spi_sclk(arithmetic_spi_sclk),
        .spi_cs(arithmetic_spi_cs), .spi_mosi(arithmetic_spi_mosi),
        .irq(arithmetic_irq), .irq_id(arithmetic_irq_id)
    );

    mini_soc_cpu #(
        .INIT_FILE("software/programs/branches_loop.hex")
    ) branches_soc (
        .clk(clk), .rst(rst), .gpio_in(gpio_in), .gpio_out(branches_gpio),
        .uart_rx(uart_rx), .uart_tx(branches_uart_tx),
        .spi_miso(spi_miso), .spi_sclk(branches_spi_sclk),
        .spi_cs(branches_spi_cs), .spi_mosi(branches_spi_mosi),
        .irq(branches_irq), .irq_id(branches_irq_id)
    );

    mini_soc_cpu #(
        .INIT_FILE("software/programs/ram_access.hex")
    ) ram_soc (
        .clk(clk), .rst(rst), .gpio_in(gpio_in), .gpio_out(ram_gpio),
        .uart_rx(uart_rx), .uart_tx(ram_uart_tx),
        .spi_miso(spi_miso), .spi_sclk(ram_spi_sclk),
        .spi_cs(ram_spi_cs), .spi_mosi(ram_spi_mosi),
        .irq(ram_irq), .irq_id(ram_irq_id)
    );

    mini_soc_cpu #(
        .INIT_FILE("software/programs/gpio_timer.hex")
    ) gpio_timer_soc (
        .clk(clk), .rst(rst), .gpio_in(gpio_in), .gpio_out(io_gpio),
        .uart_rx(uart_rx), .uart_tx(io_uart_tx),
        .spi_miso(spi_miso), .spi_sclk(io_spi_sclk),
        .spi_cs(io_spi_cs), .spi_mosi(io_spi_mosi),
        .irq(io_irq), .irq_id(io_irq_id)
    );

    mini_soc_cpu #(
        .INIT_FILE("software/programs/interrupt_handling.hex")
    ) interrupt_soc (
        .clk(clk), .rst(rst), .gpio_in(gpio_in), .gpio_out(interrupt_gpio),
        .uart_rx(uart_rx), .uart_tx(interrupt_uart_tx),
        .spi_miso(spi_miso), .spi_sclk(interrupt_spi_sclk),
        .spi_cs(interrupt_spi_cs), .spi_mosi(interrupt_spi_mosi),
        .irq(interrupt_irq), .irq_id(interrupt_irq_id)
    );

    always @(posedge clk) begin
        if (!rst && interrupt_soc.core.trap_valid &&
            interrupt_soc.core.trap_interrupt) begin
            interrupt_traps = interrupt_traps + 1;
            interrupt_trap_pc = interrupt_soc.core.pc;
            interrupt_source_id = interrupt_irq_id;
        end
    end

    task check_value;
        input [255:0] label;
        input [31:0] actual;
        input [31:0] expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                $display("FAIL: %0s expected %08x got %08x", label, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    task check_flag;
        input [255:0] label;
        input actual;
        input expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                $display("FAIL: %0s expected %b got %b", label, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        rst = 1'b1;
        gpio_in = 32'd0;
        uart_rx = 1'b1;
        spi_miso = 1'b0;
        checks = 0;
        errors = 0;
        interrupt_traps = 0;
        interrupt_trap_pc = 32'd0;
        interrupt_source_id = 2'd0;

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        wait (interrupt_soc.bus_backend.interrupt_controller.enable[0] &&
              interrupt_soc.bus_backend.interrupt_controller.global_enable &&
              interrupt_soc.core.csr_unit.mie_meie &&
              interrupt_soc.core.csr_unit.status_mie);
        @(negedge clk);
        gpio_in = 32'd1;

        wait (interrupt_soc.bus_backend.ram_unit.memory[16] === 32'h00000044);
        wait (arithmetic_soc.core.pc == 32'h00000054);
        wait (branches_soc.core.pc == 32'h00000048);
        wait (ram_soc.core.pc == 32'h0000003C);
        wait (gpio_timer_soc.core.pc == 32'h00000044);
        wait (interrupt_soc.core.pc == 32'h00000060);
        repeat (2) @(posedge clk);
        #1;

        check_value("Arithmetic ADD result", arithmetic_soc.core.regfile_unit.registers[3],
                    32'd7);
        check_value("Arithmetic SUB result", arithmetic_soc.core.regfile_unit.registers[4],
                    32'd17);
        check_value("Arithmetic bitwise and shift results",
                    arithmetic_soc.bus_backend.ram_unit.memory[4], 32'd96);
        check_value("Arithmetic signed shift", arithmetic_soc.core.regfile_unit.registers[10],
                    32'hFFFFFFFD);
        check_value("Arithmetic signed comparison", arithmetic_soc.core.regfile_unit.registers[11],
                    32'd1);
        check_value("Arithmetic unsigned comparison", arithmetic_soc.core.regfile_unit.registers[12],
                    32'd0);
        check_value("Arithmetic immediate unsigned boundary",
                    arithmetic_soc.core.regfile_unit.registers[15], 32'd1);
        check_value("AUIPC reports its instruction address",
                    arithmetic_soc.core.regfile_unit.registers[17], 32'd60);
        check_value("Arithmetic result stored to RAM",
                    arithmetic_soc.bus_backend.ram_unit.memory[0], 32'd7);
        check_value("Arithmetic program loop PC", arithmetic_soc.core.pc, 32'h54);

        check_value("Loop reaches arithmetic sum", branches_soc.core.regfile_unit.registers[2],
                    32'd15);
        check_value("BNE loop terminates", branches_soc.core.regfile_unit.registers[1],
                    32'd0);
        check_value("JAL skips sequential instruction",
                    branches_soc.core.regfile_unit.registers[3], 32'd1);
        check_value("JAL link address", branches_soc.core.regfile_unit.registers[4],
                    32'd32);
        check_value("Signed BLT boundary false path",
                    branches_soc.core.regfile_unit.registers[8], 32'd1);
        check_value("Signed BGE boundary true path",
                    branches_soc.core.regfile_unit.registers[9], 32'd2);
        check_value("Loop sum stored to RAM",
                    branches_soc.bus_backend.ram_unit.memory[0], 32'd15);

        check_value("RAM byte and halfword writes merge",
                    ram_soc.bus_backend.ram_unit.memory[64], 32'h0055FF23);
        check_value("RAM LBU result", ram_soc.core.regfile_unit.registers[4],
                    32'h000000FF);
        check_value("RAM LB sign extension", ram_soc.core.regfile_unit.registers[5],
                    32'hFFFFFFFF);
        check_value("RAM halfword load", ram_soc.core.regfile_unit.registers[7],
                    32'h00000055);
        check_value("RAM word readback stored", ram_soc.bus_backend.ram_unit.memory[67],
                    32'h0055FF23);

        check_value("GPIO full and byte-lane output", io_gpio, 32'h0000335A);
        check_value("GPIO output readback", gpio_timer_soc.core.regfile_unit.registers[4],
                    32'h0000335A);
        check_value("Timer period register", gpio_timer_soc.bus_backend.timer_unit.period,
                    32'h00000123);
        check_value("Timer period readback stored",
                    gpio_timer_soc.bus_backend.ram_unit.memory[1], 32'h00000123);
        check_value("Timer is disabled after demo",
                    {31'd0, gpio_timer_soc.bus_backend.timer_unit.enable}, 32'd0);
        check_value("Timer control readback is disabled",
                    gpio_timer_soc.core.regfile_unit.registers[10], 32'd0);

        check_value("Interrupt handler trap count", interrupt_traps, 32'd1);
        check_value("Machine external interrupt cause",
                    interrupt_soc.core.csr_unit.mcause_reg, 32'h8000000B);
        check_value("Controller reports GPIO source",
                    interrupt_soc.core.regfile_unit.registers[21], 32'd4);
        check_value("Handler marks interrupt service in RAM",
                    interrupt_soc.bus_backend.ram_unit.memory[0], 32'd1);
        check_value("MRET resumes and executes main continuation",
                    interrupt_soc.bus_backend.ram_unit.memory[16], 32'h44);
        check_flag("Trap PC lies in interrupt wait region",
                   interrupt_trap_pc >= 32'd36 && interrupt_trap_pc <= 32'd80,
                   1'b1);
        check_value("Captured controller source ID", interrupt_source_id, 32'd0);
        check_value("GPIO pending cleared by handler",
                    {28'd0, interrupt_soc.bus_backend.interrupt_controller.pending},
                    32'd0);
        check_flag("CPU IRQ deasserted after service", interrupt_irq, 1'b0);
        check_flag("MRET restores global interrupt enable",
                   interrupt_soc.core.csr_unit.status_mie, 1'b1);
        check_value("Arithmetic program held at terminal loop",
                    arithmetic_soc.core.pc, 32'h54);
        check_value("Branch program held at terminal loop",
                    branches_soc.core.pc, 32'h48);
        check_value("RAM program held at terminal loop",
                    ram_soc.core.pc, 32'h3C);
        check_value("GPIO/Timer program held at terminal loop",
                    gpio_timer_soc.core.pc, 32'h44);
        check_value("Interrupt program held at terminal loop",
                    interrupt_soc.core.pc, 32'h60);

        if (errors == 0)
            $display("RV32I PROGRAMS SOC TESTS PASSED");
        else
            $display("RV32I PROGRAMS SOC TESTS FAILED");
        $display("CHECKS: %0d", checks);
        $display("ERRORS: %0d", errors);
        $finish;
    end

    initial begin
        #50000;
        $display("FAIL: RV32I programs SoC test timeout");
        $display("PCs arithmetic=%08x branches=%08x ram=%08x io=%08x irq=%08x",
                 arithmetic_soc.core.pc, branches_soc.core.pc,
                 ram_soc.core.pc, gpio_timer_soc.core.pc, interrupt_soc.core.pc);
        $display("IRQ state line=%b enable=%b global=%b mie=%b status_mie=%b pending=%b",
                 interrupt_irq,
                 interrupt_soc.bus_backend.interrupt_controller.enable,
                 interrupt_soc.bus_backend.interrupt_controller.global_enable,
                 interrupt_soc.core.csr_unit.mie_meie,
                 interrupt_soc.core.csr_unit.status_mie,
                 interrupt_soc.bus_backend.interrupt_controller.pending);
        $display("IRQ demo markers x14=%08x x20=%08x x21=%08x RAM0=%08x RAM16=%08x",
                 interrupt_soc.core.regfile_unit.registers[14],
                 interrupt_soc.core.regfile_unit.registers[20],
                 interrupt_soc.core.regfile_unit.registers[21],
                 interrupt_soc.bus_backend.ram_unit.memory[0],
                 interrupt_soc.bus_backend.ram_unit.memory[16]);
        $display("CHECKS: %0d", checks);
        $display("ERRORS: %0d", errors + 1);
        $finish;
    end
    initial begin
        $dumpfile("simulation/waves/rv32i_programs_soc_tb.vcd");
        $dumpvars(0, rv32i_programs_soc_tb);
    end
endmodule
