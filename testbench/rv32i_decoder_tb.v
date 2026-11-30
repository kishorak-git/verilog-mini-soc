`timescale 1ns/1ps
module rv32i_decoder_tb;
    localparam [3:0] ALU_ADD = 4'd0;
    localparam [3:0] ALU_SUB = 4'd1;
    localparam [3:0] ALU_AND = 4'd2;
    localparam [3:0] ALU_OR = 4'd3;
    localparam [3:0] ALU_XOR = 4'd4;
    localparam [3:0] ALU_SLL = 4'd5;
    localparam [3:0] ALU_SRL = 4'd6;
    localparam [3:0] ALU_SRA = 4'd7;
    localparam [3:0] ALU_SLT = 4'd8;
    localparam [3:0] ALU_SLTU = 4'd9;

    localparam [2:0] BR_EQ = 3'd1;
    localparam [2:0] BR_NE = 3'd2;
    localparam [2:0] BR_LT = 3'd3;
    localparam [2:0] BR_GE = 3'd4;
    localparam [2:0] BR_LTU = 3'd5;
    localparam [2:0] BR_GEU = 3'd6;

    localparam [1:0] JUMP_JAL = 2'd1;
    localparam [1:0] JUMP_JALR = 2'd2;
    localparam [1:0] MEM_LOAD = 2'd1;
    localparam [1:0] MEM_STORE = 2'd2;

    localparam [2:0] SYS_FENCE = 3'd1;
    localparam [2:0] SYS_ECALL = 3'd2;
    localparam [2:0] SYS_EBREAK = 3'd3;
    localparam [2:0] SYS_MRET = 3'd4;

    reg [31:0] instr = 0;
    wire legal;
    wire uses_rs1;
    wire uses_rs2;
    wire [4:0] rs1;
    wire [4:0] rs2;
    wire [4:0] rd;
    wire rd_we;
    wire [2:0] imm_kind;
    wire [3:0] alu_op;
    wire [1:0] alu_a_sel;
    wire [1:0] alu_b_sel;
    wire [2:0] branch_kind;
    wire [1:0] jump_kind;
    wire [1:0] mem_kind;
    wire [1:0] mem_size;
    wire load_unsigned;
    wire [2:0] wb_sel;
    wire csr_en;
    wire [2:0] csr_op;
    wire [11:0] csr_addr;
    wire [4:0] csr_zimm;
    wire [2:0] system_op;
    integer checks = 0;
    integer errors = 0;

    rv32i_decoder dut (
        .instr(instr),
        .legal(legal),
        .uses_rs1(uses_rs1),
        .uses_rs2(uses_rs2),
        .rs1(rs1),
        .rs2(rs2),
        .rd(rd),
        .rd_we(rd_we),
        .imm_kind(imm_kind),
        .alu_op(alu_op),
        .alu_a_sel(alu_a_sel),
        .alu_b_sel(alu_b_sel),
        .branch_kind(branch_kind),
        .jump_kind(jump_kind),
        .mem_kind(mem_kind),
        .mem_size(mem_size),
        .load_unsigned(load_unsigned),
        .wb_sel(wb_sel),
        .csr_en(csr_en),
        .csr_op(csr_op),
        .csr_addr(csr_addr),
        .csr_zimm(csr_zimm),
        .system_op(system_op)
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

    task check_branch;
        input [2:0] funct3;
        input [2:0] expected_kind;
        input [3:0] expected_alu;
        input [511:0] label_text;
        begin
            instr = {7'b0, 5'd2, 5'd1, funct3, 4'b0, 1'b0, 7'b1100011};
            #1;
            check(legal && branch_kind == expected_kind &&
                  alu_op == expected_alu && uses_rs1 && uses_rs2,
                  label_text);
        end
    endtask

    task check_load;
        input [2:0] funct3;
        input [1:0] expected_size;
        input expected_unsigned;
        input [511:0] label_text;
        begin
            instr = {12'h008, 5'd1, funct3, 5'd3, 7'b0000011};
            #1;
            check(legal && mem_kind == MEM_LOAD &&
                  mem_size == expected_size &&
                  load_unsigned == expected_unsigned && uses_rs1 && rd_we,
                  label_text);
        end
    endtask

    task check_store;
        input [2:0] funct3;
        input [1:0] expected_size;
        input [511:0] label_text;
        begin
            instr = {7'h00, 5'd2, 5'd1, funct3, 5'b0, 7'b0100011};
            #1;
            check(legal && mem_kind == MEM_STORE &&
                  mem_size == expected_size && uses_rs1 && uses_rs2 && !rd_we,
                  label_text);
        end
    endtask

    task check_r_type;
        input [2:0] funct3;
        input [6:0] funct7;
        input [3:0] expected_alu;
        input expected_legal;
        input [511:0] label_text;
        begin
            instr = {funct7, 5'd2, 5'd1, funct3, 5'd3, 7'b0110011};
            #1;
            check(legal == expected_legal &&
                  (!expected_legal || (alu_op == expected_alu &&
                                       uses_rs1 && uses_rs2 && rd_we)),
                  label_text);
        end
    endtask

    task check_i_alu;
        input [2:0] funct3;
        input [6:0] upper;
        input [3:0] expected_alu;
        input expected_legal;
        input [511:0] label_text;
        begin
            instr = {upper, 5'd3, 5'd1, funct3, 5'd2, 7'b0010011};
            #1;
            check(legal == expected_legal &&
                  (!expected_legal || (alu_op == expected_alu &&
                                       uses_rs1 && !uses_rs2 && rd_we)),
                  label_text);
        end
    endtask

    initial begin
        instr = 32'h123451B7;
        #1;
        check(legal && imm_kind == 3'd3 && wb_sel == 3'd3 && rd_we,
              "LUI decodes upper immediate writeback");
        instr = 32'h12345197;
        #1;
        check(legal && alu_a_sel == 2'd1 && alu_b_sel == 2'd1 &&
              alu_op == ALU_ADD, "AUIPC adds U immediate to PC");

        instr = 32'h008000EF;
        #1;
        check(legal && jump_kind == JUMP_JAL && wb_sel == 3'd2 &&
              imm_kind == 3'd4 && rd_we, "JAL target and link controls");
        instr = 32'h000081E7;
        #1;
        check(legal && jump_kind == JUMP_JALR && uses_rs1 &&
              wb_sel == 3'd2 && alu_a_sel == 2'd0, "JALR controls");
        instr = 32'h000091E7;
        #1;
        check(!legal && jump_kind == 2'd0, "JALR rejects nonzero funct3");

        check_branch(3'b000, BR_EQ, ALU_SUB, "BEQ");
        check_branch(3'b001, BR_NE, ALU_SUB, "BNE");
        check_branch(3'b100, BR_LT, ALU_SLT, "BLT");
        check_branch(3'b101, BR_GE, ALU_SLT, "BGE");
        check_branch(3'b110, BR_LTU, ALU_SLTU, "BLTU");
        check_branch(3'b111, BR_GEU, ALU_SLTU, "BGEU");
        instr = {7'b0, 5'd2, 5'd1, 3'b010, 4'b0, 1'b0, 7'b1100011};
        #1;
        check(!legal, "branch rejects reserved funct3");

        check_load(3'b000, 2'd0, 1'b0, "LB");
        check_load(3'b001, 2'd1, 1'b0, "LH");
        check_load(3'b010, 2'd2, 1'b0, "LW");
        check_load(3'b100, 2'd0, 1'b1, "LBU");
        check_load(3'b101, 2'd1, 1'b1, "LHU");
        instr = {12'h0, 5'd1, 3'b011, 5'd3, 7'b0000011};
        #1;
        check(!legal && mem_kind == 2'd0, "load rejects reserved funct3");

        check_store(3'b000, 2'd0, "SB");
        check_store(3'b001, 2'd1, "SH");
        check_store(3'b010, 2'd2, "SW");
        instr = {7'h0, 5'd2, 5'd1, 3'b011, 5'b0, 7'b0100011};
        #1;
        check(!legal && mem_kind == 2'd0, "store rejects reserved funct3");

        check_i_alu(3'b000, 7'h00, ALU_ADD, 1'b1, "ADDI");
        check_i_alu(3'b010, 7'h7F, ALU_SLT, 1'b1, "SLTI");
        check_i_alu(3'b011, 7'h7F, ALU_SLTU, 1'b1, "SLTIU");
        check_i_alu(3'b100, 7'h7F, ALU_XOR, 1'b1, "XORI");
        check_i_alu(3'b110, 7'h7F, ALU_OR, 1'b1, "ORI");
        check_i_alu(3'b111, 7'h7F, ALU_AND, 1'b1, "ANDI");
        check_i_alu(3'b001, 7'h00, ALU_SLL, 1'b1, "SLLI");
        check_i_alu(3'b001, 7'h01, ALU_SLL, 1'b0, "SLLI rejects bad funct7");
        check_i_alu(3'b101, 7'h00, ALU_SRL, 1'b1, "SRLI");
        check_i_alu(3'b101, 7'h20, ALU_SRA, 1'b1, "SRAI");
        check_i_alu(3'b101, 7'h10, ALU_SRL, 1'b0, "shift immediate rejects bad funct7");

        check_r_type(3'b000, 7'h00, ALU_ADD, 1'b1, "ADD");
        check_r_type(3'b000, 7'h20, ALU_SUB, 1'b1, "SUB");
        check_r_type(3'b001, 7'h00, ALU_SLL, 1'b1, "SLL");
        check_r_type(3'b010, 7'h00, ALU_SLT, 1'b1, "SLT");
        check_r_type(3'b011, 7'h00, ALU_SLTU, 1'b1, "SLTU");
        check_r_type(3'b100, 7'h00, ALU_XOR, 1'b1, "XOR");
        check_r_type(3'b101, 7'h00, ALU_SRL, 1'b1, "SRL");
        check_r_type(3'b101, 7'h20, ALU_SRA, 1'b1, "SRA");
        check_r_type(3'b110, 7'h00, ALU_OR, 1'b1, "OR");
        check_r_type(3'b111, 7'h00, ALU_AND, 1'b1, "AND");
        check_r_type(3'b100, 7'h20, ALU_XOR, 1'b0, "R-type rejects unsupported funct7");

        instr = 32'h0FF0000F;
        #1;
        check(legal && system_op == SYS_FENCE && !uses_rs1 && !uses_rs2,
              "FENCE is recognized as a no-op ordering instruction");
        instr = 32'h0000100F;
        #1;
        check(!legal, "FENCE.I is unsupported");
        instr = 32'h00000073;
        #1;
        check(legal && system_op == SYS_ECALL, "ECALL is recognized");
        instr = 32'h00100073;
        #1;
        check(legal && system_op == SYS_EBREAK, "EBREAK is recognized");
        instr = 32'h30200073;
        #1;
        check(legal && system_op == SYS_MRET, "MRET is recognized");
        instr = 32'h10200073;
        #1;
        check(!legal && system_op == 3'd0, "unsupported privileged instruction is illegal");

        instr = {12'h300, 5'd1, 3'b001, 5'd4, 7'b1110011};
        #1;
        check(legal && csr_en && csr_op == 3'd0 && csr_addr == 12'h300 &&
              uses_rs1 && csr_zimm == 5'd1 && wb_sel == 3'd4,
              "CSRRW decodes register source and CSR address");
        instr = {12'h305, 5'd0, 3'b010, 5'd4, 7'b1110011};
        #1;
        check(legal && csr_en && csr_op == 3'd1 && uses_rs1,
              "CSRRS retains register-source intent for rs1=x0");
        instr = {12'h340, 5'd5, 3'b011, 5'd4, 7'b1110011};
        #1;
        check(legal && csr_en && csr_op == 3'd2 && uses_rs1,
              "CSRRC decodes");
        instr = {12'h341, 5'd3, 3'b101, 5'd4, 7'b1110011};
        #1;
        check(legal && csr_en && csr_op == 3'd3 && !uses_rs1 &&
              csr_zimm == 5'd3, "CSRRWI decodes zimm");
        instr = {12'h342, 5'd0, 3'b110, 5'd4, 7'b1110011};
        #1;
        check(legal && csr_en && csr_op == 3'd4 && !uses_rs1,
              "CSRRSI decodes zero zimm");
        instr = {12'h343, 5'd2, 3'b111, 5'd4, 7'b1110011};
        #1;
        check(legal && csr_en && csr_op == 3'd5 && !uses_rs1,
              "CSRRCI decodes");
        instr = {12'h300, 5'd1, 3'b100, 5'd4, 7'b1110011};
        #1;
        check(!legal && !csr_en, "CSR rejects reserved funct3");
        instr = 32'hFFFFFFFF;
        #1;
        check(!legal && !rd_we && mem_kind == 2'd0,
              "unsupported opcode is marked illegal with inert controls");

        $display("DECODER CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("DECODER TEST: ALL PASSED");
        else
            $display("DECODER TEST: FAILED");
        $finish;
    end
endmodule
