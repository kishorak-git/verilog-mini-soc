`timescale 1ns/1ps
module rv32i_imem_tb;
    reg [31:0] default_addr = 0;
    reg [31:0] initialized_addr = 0;
    wire [31:0] default_instr;
    wire default_access_fault;
    wire default_misaligned;
    wire [31:0] initialized_instr;
    wire initialized_access_fault;
    wire initialized_misaligned;
    integer checks = 0;
    integer errors = 0;

    rv32i_imem default_memory (
        .addr(default_addr),
        .instr(default_instr),
        .access_fault(default_access_fault),
        .misaligned(default_misaligned)
    );

    rv32i_imem #(
        .INIT_FILE("testbench/rv32i_imem_init.hex")
    ) initialized_memory (
        .addr(initialized_addr),
        .instr(initialized_instr),
        .access_fault(initialized_access_fault),
        .misaligned(initialized_misaligned)
    );

    task check;
        input condition;
        input [511:0] label_text;
        begin
            checks = checks + 1;
            if (condition === 1'b1)
                $display("PASS: %0s", label_text);
            else begin
                errors = errors + 1;
                $display("FAIL: %0s", label_text);
            end
        end
    endtask

    initial begin
        #1;
        check(default_instr == 32'h00000013 &&
              !default_access_fault && !default_misaligned,
              "uninitialized memory defaults to NOP at reset address zero");
        default_addr = 32'h00000FFC;
        #1;
        check(default_instr == 32'h00000013 &&
              !default_access_fault && !default_misaligned,
              "last word of 4 KiB memory defaults to NOP");

        initialized_addr = 32'h00000000;
        #1;
        check(initialized_instr == 32'h00500093,
              "first readmemh word maps to address zero");
        initialized_addr = 32'h00000004;
        #1;
        check(initialized_instr == 32'h00A00113,
              "second readmemh word maps to address four");
        initialized_addr = 32'h00000008;
        #1;
        check(initialized_instr == 32'h00000013,
              "unused word remains initialized to NOP");

        default_addr = 32'h00000002;
        #1;
        check(default_misaligned && !default_access_fault &&
              default_instr == 32'h00000013,
              "halfword-misaligned fetch is reported without range fault");
        default_addr = 32'h00001000;
        #1;
        check(default_access_fault && !default_misaligned &&
              default_instr == 32'h00000013,
              "address immediately past memory reports access fault");
        default_addr = 32'h00000001;
        #1;
        check(default_misaligned && !default_access_fault,
              "byte-misaligned fetch is reported");
        default_addr = 32'h00010000;
        #1;
        check(default_access_fault,
              "address outside 32-bit mapped instruction range faults");

        $display("IMEM CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("IMEM TEST: ALL PASSED");
        else
            $display("IMEM TEST: FAILED");
        $finish;
    end
endmodule
