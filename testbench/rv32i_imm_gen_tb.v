`timescale 1ns/1ps
module rv32i_imm_gen_tb;
    localparam [2:0] IMM_I = 3'd0;
    localparam [2:0] IMM_S = 3'd1;
    localparam [2:0] IMM_B = 3'd2;
    localparam [2:0] IMM_U = 3'd3;
    localparam [2:0] IMM_J = 3'd4;

    reg [2:0] format = 0;
    reg [31:0] instruction = 0;
    wire [31:0] immediate;
    integer checks = 0;
    integer errors = 0;

    rv32i_imm_gen dut (
        .format(format),
        .instruction(instruction),
        .immediate(immediate)
    );

    task expect_immediate;
        input [2:0] selected_format;
        input [31:0] encoded_instruction;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            format = selected_format;
            instruction = encoded_instruction;
            #1;
            checks = checks + 1;
            if (immediate === expected)
                $display("PASS: %0s", label_text);
            else begin
                errors = errors + 1;
                $display("FAIL: %0s expected %08h got %08h",
                         label_text, expected, immediate);
            end
        end
    endtask

    initial begin
        expect_immediate(IMM_I, 32'h00700000, 32'h00000007, "I positive");
        expect_immediate(IMM_I, 32'hFFF00000, 32'hFFFFFFFF, "I negative one");
        expect_immediate(IMM_I, 32'h80000000, 32'hFFFFF800, "I minimum");
        expect_immediate(IMM_S, 32'h06000280, 32'h00000065, "S field assembly");
        expect_immediate(IMM_S, 32'hFE000F80, 32'hFFFFFFFF, "S negative one");
        expect_immediate(IMM_S, 32'h80000000, 32'hFFFFF800, "S minimum");
        expect_immediate(IMM_B, 32'h00000080, 32'h00000800, "B imm[11] placement");
        expect_immediate(IMM_B, 32'h00000100, 32'h00000002, "B low bit placement");
        expect_immediate(IMM_B, 32'h80000000, 32'hFFFFF000, "B negative");
        expect_immediate(IMM_U, 32'hABCDE123, 32'hABCDE000, "U lower bits cleared");
        expect_immediate(IMM_U, 32'h80000FFF, 32'h80000000, "U sign bit retained");
        expect_immediate(IMM_J, 32'h00100000, 32'h00000800, "J imm[11] placement");
        expect_immediate(IMM_J, 32'h00200000, 32'h00000002, "J low bit placement");
        expect_immediate(IMM_J, 32'h80000000, 32'hFFF00000, "J negative");
        expect_immediate(3'd7, 32'hFFFFFFFF, 32'd0, "invalid format defaults to zero");

        $display("IMM GEN CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("IMM GEN TEST: ALL PASSED");
        else
            $display("IMM GEN TEST: FAILED");
        $finish;
    end
endmodule
