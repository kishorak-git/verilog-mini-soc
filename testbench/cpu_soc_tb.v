`timescale 1ns/1ps
module cpu_soc_tb;
    reg clk;
    reg rst;
    reg [31:0] gpio_in;
    wire [31:0] gpio_out;
    reg uart_rx;
    wire uart_tx;
    reg spi_miso;
    wire spi_sclk;
    wire spi_cs;
    wire spi_mosi;
    wire irq;
    wire [1:0] irq_id;

    integer checks;
    integer errors;
    integer trap_count;
    reg saw_misaligned_load;
    reg saw_misaligned_store;
    reg saw_upper_load;
    reg saw_upper_store;
    reg [30:0] trap_cause_log [0:7];
    reg trap_interrupt_log [0:7];
    reg [31:0] trap_pc_log [0:7];

    mini_soc_cpu #(
        .INIT_FILE("testbench/cpu_soc_program.hex")
    ) dut (
        .clk(clk),
        .rst(rst),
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

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!rst && dut.core.trap_valid) begin
            if (trap_count < 8) begin
                trap_cause_log[trap_count] = dut.core.trap_cause;
                trap_interrupt_log[trap_count] = dut.core.trap_interrupt;
                trap_pc_log[trap_count] = dut.core.pc;
            end
            trap_count = trap_count + 1;

            if (!dut.core.trap_interrupt && dut.core.trap_cause == 31'd4) begin
                saw_misaligned_load = dut.adapter.fault;
                checks = checks + 1;
                if (dut.core.dmem_req || dut.adapter.bus_re || dut.adapter.bus_we) begin
                    $display("FAIL: misaligned load issued a bus transaction");
                    errors = errors + 1;
                end
            end
            if (!dut.core.trap_interrupt && dut.core.trap_cause == 31'd6) begin
                saw_misaligned_store = dut.adapter.fault;
                checks = checks + 1;
                if (dut.core.dmem_req || dut.adapter.bus_re || dut.adapter.bus_we) begin
                    $display("FAIL: misaligned store issued a bus transaction");
                    errors = errors + 1;
                end
            end
            if (!dut.core.trap_interrupt && dut.core.trap_cause == 31'd5) begin
                saw_upper_load = dut.adapter.fault;
                checks = checks + 1;
                if (dut.core.dmem_req || dut.adapter.bus_re || dut.adapter.bus_we) begin
                    $display("FAIL: upper-address load issued a bus transaction");
                    errors = errors + 1;
                end
            end
            if (!dut.core.trap_interrupt && dut.core.trap_cause == 31'd7) begin
                saw_upper_store = dut.adapter.fault;
                checks = checks + 1;
                if (dut.core.dmem_req || dut.adapter.bus_re || dut.adapter.bus_we) begin
                    $display("FAIL: upper-address store issued a bus transaction");
                    errors = errors + 1;
                end
            end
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
        trap_count = 0;
        saw_misaligned_load = 1'b0;
        saw_misaligned_store = 1'b0;
        saw_upper_load = 1'b0;
        saw_upper_store = 1'b0;

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        wait (dut.bus_backend.interrupt_controller.enable[0] &&
              dut.bus_backend.interrupt_controller.global_enable &&
              dut.core.csr_unit.mie_meie &&
              dut.core.csr_unit.status_mie);
        @(negedge clk);
        gpio_in = 32'd1;

        wait (dut.core.regfile_unit.registers[19] === 32'h00000055);
        repeat (4) @(posedge clk);
        #1;

        check_value("RAM byte/halfword merge", dut.bus_backend.ram_unit.memory[0],
                    32'h0123ff5a);
        check_value("RAM word loadback", dut.core.regfile_unit.registers[2],
                    32'h0123ff5a);
        check_value("LBU zero extension", dut.core.regfile_unit.registers[25],
                    32'h000000ff);
        check_value("LB sign extension", dut.core.regfile_unit.registers[26],
                    32'hffffffff);
        check_value("LHU zero extension", dut.core.regfile_unit.registers[27],
                    32'h00000123);
        check_value("GPIO output write", gpio_out, 32'h000000a5);
        check_value("GPIO output readback", dut.core.regfile_unit.registers[5],
                    32'h000000a5);
        check_value("Timer period readback", dut.core.regfile_unit.registers[8],
                    32'h00000020);
        check_value("Post-interrupt instruction executed",
                    dut.core.regfile_unit.registers[13], 32'h00000033);
        check_value("Post-interrupt RAM readback",
                    dut.core.regfile_unit.registers[14], 32'h00000033);
        check_value("Faulting misaligned load has no writeback",
                    dut.core.regfile_unit.registers[15], 32'd0);
        check_value("Faulting upper-address load has no writeback",
                    dut.core.regfile_unit.registers[18], 32'd0);
        check_value("IRQ controller cause read",
                    dut.core.regfile_unit.registers[23], 32'h00000004);
        check_value("RAM store after IRQ", dut.bus_backend.ram_unit.memory[1],
                    32'h00000033);
        check_value("IRQ pending cleared",
                    {28'd0, dut.bus_backend.interrupt_controller.pending},
                    32'd0);
        check_flag("IRQ line deasserted after clear", irq, 1'b0);
        check_flag("Global interrupt enable restored by MRET",
                   dut.core.csr_unit.status_mie, 1'b1);

        check_flag("Misaligned load fault reported", saw_misaligned_load, 1'b1);
        check_flag("Misaligned store fault reported", saw_misaligned_store, 1'b1);
        check_flag("Upper-address load fault reported", saw_upper_load, 1'b1);
        check_flag("Upper-address store fault reported", saw_upper_store, 1'b1);
        check_value("Trap count", trap_count, 32'd5);
        if (trap_count >= 5) begin
            check_flag("First trap is interrupt", trap_interrupt_log[0], 1'b1);
            check_value("Interrupt cause", {1'b0, trap_cause_log[0]},
                        32'd11);
            check_flag("Interrupt taken in NOP wait region",
                       (trap_pc_log[0] >= 32'h0000006c &&
                        trap_pc_log[0] <= 32'h00000098), 1'b1);
            check_value("Misaligned load exception", {1'b0, trap_cause_log[1]},
                        32'd4);
            check_value("Misaligned store exception", {1'b0, trap_cause_log[2]},
                        32'd6);
            check_value("Upper load exception", {1'b0, trap_cause_log[3]},
                        32'd5);
            check_value("Upper store exception", {1'b0, trap_cause_log[4]},
                        32'd7);
        end

        if (errors == 0)
            $display("CPU SOC TESTS PASSED");
        else
            $display("CPU SOC TESTS FAILED");
        $display("CHECKS: %0d", checks);
        $display("ERRORS: %0d", errors);
        $finish;
    end

    initial begin
        #20000;
        $display("FAIL: CPU SoC test timeout");
        $display("CHECKS: %0d", checks);
        $display("ERRORS: %0d", errors + 1);
        $finish;
    end
    initial begin
        $dumpfile("simulation/waves/cpu_soc_tb.vcd");
        $dumpvars(0, cpu_soc_tb);
    end
endmodule
