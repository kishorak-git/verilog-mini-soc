`timescale 1ns/1ps
module rv32i_alu_tb;
    localparam [3:0] ALU_ADD  = 4'd0;
    localparam [3:0] ALU_SUB  = 4'd1;
    localparam [3:0] ALU_AND  = 4'd2;
    localparam [3:0] ALU_OR   = 4'd3;
    localparam [3:0] ALU_XOR  = 4'd4;
    localparam [3:0] ALU_SLL  = 4'd5;
    localparam [3:0] ALU_SRL  = 4'd6;
    localparam [3:0] ALU_SRA  = 4'd7;
    localparam [3:0] ALU_SLT  = 4'd8;
    localparam [3:0] ALU_SLTU = 4'd9;

    reg [3:0] alu_op = 0;
    reg [31:0] operand_a = 0;
    reg [31:0] operand_b = 0;
    wire [31:0] result;
    integer checks = 0;
    integer errors = 0;

    rv32i_alu dut (
        .alu_op(alu_op),
        .operand_a(operand_a),
        .operand_b(operand_b),
        .result(result)
    );

    task check_result;
        input [3:0] operation;
        input [31:0] a;
        input [31:0] b;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            alu_op = operation;
            operand_a = a;
            operand_b = b;
            #1;
            checks = checks + 1;
            if (result === expected)
                $display("PASS: %0s", label_text);
            else begin
                errors = errors + 1;
                $display("FAIL: %0s expected %08h got %08h",
                         label_text, expected, result);
            end
        end
    endtask

    initial begin
        check_result(ALU_ADD, 32'd7, 32'd5, 32'd12, "ADD");
        check_result(ALU_ADD, 32'hFFFFFFFF, 32'd1, 32'd0, "ADD wraps");
        check_result(ALU_SUB, 32'd9, 32'd12, 32'hFFFFFFFD, "SUB");
        check_result(ALU_AND, 32'hF0F0AA55, 32'h0FF00FF0,
                     32'h00F00A50, "AND");
        check_result(ALU_OR, 32'hF0F00005, 32'h0FF00FF0,
                     32'hFFF00FF5, "OR");
        check_result(ALU_XOR, 32'hF0F0AA55, 32'h0FF00FF0,
                     32'hFF00A5A5, "XOR");
        check_result(ALU_SLL, 32'h89ABCDEF, 32'd0,
                     32'h89ABCDEF, "SLL shift amount zero");
        check_result(ALU_SLL, 32'd1, 32'd31,
                     32'h80000000, "SLL shift amount 31");
        check_result(ALU_SRL, 32'h89ABCDEF, 32'd0,
                     32'h89ABCDEF, "SRL shift amount zero");
        check_result(ALU_SRL, 32'h80000000, 32'd31,
                     32'd1, "SRL shift amount 31");
        check_result(ALU_SRA, 32'h80000001, 32'd0,
                     32'h80000001, "SRA shift amount zero");
        check_result(ALU_SRA, 32'h80000001, 32'd31,
                     32'hFFFFFFFF, "SRA sign fills at shift 31");
        check_result(ALU_SLT, 32'hFFFFFFFF, 32'd1,
                     32'd1, "SLT negative is less than positive");
        check_result(ALU_SLT, 32'd1, 32'hFFFFFFFF,
                     32'd0, "SLT positive is not less than negative");
        check_result(ALU_SLTU, 32'hFFFFFFFF, 32'd1,
                     32'd0, "SLTU compares unsigned values");
        check_result(ALU_SLTU, 32'd1, 32'hFFFFFFFF,
                     32'd1, "SLTU positive is less than maximum");
        check_result(4'hF, 32'h12345678, 32'h87654321,
                     32'd0, "unsupported operation returns zero");

        $display("ALU CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("ALU TEST: ALL PASSED");
        else
            $display("ALU TEST: FAILED");
        $finish;
    end
endmodule
