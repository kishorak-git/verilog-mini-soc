module rv32i_core (
    input clk,
    input rst,
    output [31:0] imem_addr,
    input [31:0] imem_data,
    input imem_fault,
    output dmem_req,
    output dmem_we,
    output [31:0] dmem_addr,
    output [31:0] dmem_wdata,
    output [1:0] dmem_size,
    output dmem_unsigned,
    input [31:0] dmem_rdata,
    input dmem_fault,
    input irq
);
    localparam [2:0] IMM_B = 3'd2;
    localparam [2:0] IMM_U = 3'd3;
    localparam [2:0] IMM_J = 3'd4;

    localparam [3:0] ALU_ADD  = 4'd0;
    localparam [3:0] ALU_SUB  = 4'd1;
    localparam [3:0] ALU_SLT  = 4'd8;
    localparam [3:0] ALU_SLTU = 4'd9;

    localparam [1:0] A_RS1 = 2'd0;
    localparam [1:0] A_PC = 2'd1;
    localparam [1:0] A_ZERO = 2'd2;
    localparam [1:0] B_RS2 = 2'd0;
    localparam [1:0] B_IMM = 2'd1;
    localparam [1:0] B_FOUR = 2'd2;

    localparam [2:0] BR_NONE = 3'd0;
    localparam [2:0] BR_EQ = 3'd1;
    localparam [2:0] BR_NE = 3'd2;
    localparam [2:0] BR_LT = 3'd3;
    localparam [2:0] BR_GE = 3'd4;
    localparam [2:0] BR_LTU = 3'd5;
    localparam [2:0] BR_GEU = 3'd6;

    localparam [1:0] JUMP_NONE = 2'd0;
    localparam [1:0] JUMP_JAL = 2'd1;
    localparam [1:0] JUMP_JALR = 2'd2;
    localparam [1:0] MEM_NONE = 2'd0;
    localparam [1:0] MEM_LOAD = 2'd1;
    localparam [1:0] MEM_STORE = 2'd2;

    localparam [2:0] WB_ALU = 3'd0;
    localparam [2:0] WB_MEM = 3'd1;
    localparam [2:0] WB_PC4 = 3'd2;
    localparam [2:0] WB_UPPER = 3'd3;
    localparam [2:0] WB_CSR = 3'd4;

    localparam [2:0] CSR_CSRRW = 3'd0;
    localparam [2:0] CSR_CSRRS = 3'd1;
    localparam [2:0] CSR_CSRRC = 3'd2;
    localparam [2:0] CSR_CSRRWI = 3'd3;
    localparam [2:0] CSR_CSRRSI = 3'd4;
    localparam [2:0] CSR_CSRRCI = 3'd5;

    localparam [2:0] SYS_NONE = 3'd0;
    localparam [2:0] SYS_ECALL = 3'd2;
    localparam [2:0] SYS_EBREAK = 3'd3;
    localparam [2:0] SYS_MRET = 3'd4;

    reg [31:0] pc;
    wire dec_legal;
    wire dec_uses_rs1;
    wire dec_uses_rs2;
    wire [4:0] rs1;
    wire [4:0] rs2;
    wire [4:0] rd;
    wire dec_rd_we;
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

    wire [31:0] rs1_data;
    wire [31:0] rs2_data;
    wire [31:0] immediate;
    reg [31:0] alu_a;
    reg [31:0] alu_b;
    wire [31:0] alu_result;
    wire [31:0] pc_plus4 = pc + 32'd4;
    wire [31:0] pc_imm_target = pc + immediate;
    wire [31:0] jalr_target = {alu_result[31:1], 1'b0};
    wire branch_taken;
    wire target_misaligned;
    wire data_misaligned;
    wire sync_exception;
    wire [30:0] sync_cause;
    wire trap_valid;
    wire trap_interrupt;
    wire [30:0] trap_cause;
    wire csr_read_en;
    wire csr_write_en;
    wire [31:0] csr_wdata;
    wire csr_commit;
    wire mret_commit;
    wire [31:0] csr_rdata;
    wire csr_illegal;
    wire irq_eligible;
    wire [31:0] trap_vector;
    wire [31:0] return_pc;
    wire [31:0] writeback_data;
    wire regfile_we;
    wire normal_commit;

    assign imem_addr = pc;

    rv32i_decoder decoder (
        .instr(imem_data),
        .legal(dec_legal),
        .uses_rs1(dec_uses_rs1),
        .uses_rs2(dec_uses_rs2),
        .rs1(rs1),
        .rs2(rs2),
        .rd(rd),
        .rd_we(dec_rd_we),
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

    rv32i_regfile regfile_unit (
        .clk(clk),
        .rst(rst),
        .we(regfile_we),
        .rs1_addr(rs1),
        .rs2_addr(rs2),
        .rd_addr(rd),
        .rd_data(writeback_data),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data)
    );

    rv32i_imm_gen imm_gen (
        .format(imm_kind),
        .instruction(imem_data),
        .immediate(immediate)
    );

    always @* begin
        case (alu_a_sel)
            A_RS1: alu_a = rs1_data;
            A_PC: alu_a = pc;
            A_ZERO: alu_a = 32'd0;
            default: alu_a = 32'd0;
        endcase

        case (alu_b_sel)
            B_RS2: alu_b = rs2_data;
            B_IMM: alu_b = immediate;
            B_FOUR: alu_b = 32'd4;
            default: alu_b = 32'd0;
        endcase
    end

    rv32i_alu alu (
        .alu_op(alu_op),
        .operand_a(alu_a),
        .operand_b(alu_b),
        .result(alu_result)
    );

    rv32i_csr csr_unit (
        .clk(clk),
        .rst(rst),
        .csr_addr(csr_addr),
        .csr_read_en(csr_read_en),
        .csr_write_en(csr_write_en),
        .csr_op(csr_op),
        .csr_wdata(csr_wdata),
        .csr_commit(csr_commit),
        .irq(irq),
        .trap_valid(trap_valid),
        .trap_interrupt(trap_interrupt),
        .trap_cause(trap_cause),
        .trap_pc(pc),
        .mret_commit(mret_commit),
        .csr_rdata(csr_rdata),
        .csr_illegal(csr_illegal),
        .irq_eligible(irq_eligible),
        .trap_vector(trap_vector),
        .return_pc(return_pc)
    );

    assign csr_read_en = csr_en && dec_legal &&
                         ((csr_op == CSR_CSRRW || csr_op == CSR_CSRRWI) ?
                          (rd != 5'd0) : 1'b1);

    assign csr_write_en = csr_en && dec_legal &&
                          ((csr_op == CSR_CSRRW || csr_op == CSR_CSRRWI) ||
                           ((csr_op == CSR_CSRRS || csr_op == CSR_CSRRC) &&
                            rs1 != 5'd0) ||
                           ((csr_op == CSR_CSRRSI || csr_op == CSR_CSRRCI) &&
                            csr_zimm != 5'd0));

    assign csr_wdata = (csr_op == CSR_CSRRWI ||
                        csr_op == CSR_CSRRSI ||
                        csr_op == CSR_CSRRCI) ?
                       {27'd0, csr_zimm} : rs1_data;

    assign branch_taken =
        (branch_kind == BR_EQ && alu_result == 32'd0) ||
        (branch_kind == BR_NE && alu_result != 32'd0) ||
        (branch_kind == BR_LT && alu_result[0]) ||
        (branch_kind == BR_GE && !alu_result[0]) ||
        (branch_kind == BR_LTU && alu_result[0]) ||
        (branch_kind == BR_GEU && !alu_result[0]);

    assign target_misaligned =
        ((jump_kind == JUMP_JAL) && (pc_imm_target[1:0] != 2'b00)) ||
        ((jump_kind == JUMP_JALR) && (jalr_target[1:0] != 2'b00)) ||
        ((branch_kind != BR_NONE) && branch_taken &&
         (pc_imm_target[1:0] != 2'b00));

    assign data_misaligned =
        (mem_kind != MEM_NONE) &&
        ((mem_size == 2'd1 && alu_result[0]) ||
         (mem_size == 2'd2 && alu_result[1:0] != 2'b00));

    reg sync_exception_reg;
    reg [30:0] sync_cause_reg;
    always @* begin
        sync_exception_reg = 1'b0;
        sync_cause_reg = 31'd0;

        if (pc[1:0] != 2'b00) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd0;
        end else if (imem_fault) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd1;
        end else if (!dec_legal || (csr_en && csr_illegal)) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd2;
        end else if (system_op == SYS_EBREAK) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd3;
        end else if (data_misaligned && mem_kind == MEM_LOAD) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd4;
        end else if (mem_kind == MEM_LOAD && dmem_fault) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd5;
        end else if (data_misaligned && mem_kind == MEM_STORE) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd6;
        end else if (mem_kind == MEM_STORE && dmem_fault) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd7;
        end else if (system_op == SYS_ECALL) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd11;
        end else if (target_misaligned) begin
            sync_exception_reg = 1'b1;
            sync_cause_reg = 31'd0;
        end
    end

    assign sync_exception = sync_exception_reg;
    assign sync_cause = sync_cause_reg;
    assign trap_valid = sync_exception || (!sync_exception && irq_eligible);
    assign trap_interrupt = !sync_exception && irq_eligible;
    assign trap_cause = trap_interrupt ? 31'd11 : sync_cause;

    assign normal_commit = !trap_valid && dec_legal;
    assign csr_commit = normal_commit && csr_en;
    assign mret_commit = normal_commit && (system_op == SYS_MRET);
    assign regfile_we = normal_commit && dec_rd_we;

    assign dmem_req = normal_commit && (mem_kind == MEM_LOAD || mem_kind == MEM_STORE);
    assign dmem_we = dmem_req && (mem_kind == MEM_STORE);
    assign dmem_addr = alu_result;
    assign dmem_wdata = rs2_data;
    assign dmem_size = mem_size;
    assign dmem_unsigned = load_unsigned;

    reg [31:0] writeback_data_reg;
    always @* begin
        case (wb_sel)
            WB_ALU: writeback_data_reg = alu_result;
            WB_MEM: writeback_data_reg = dmem_rdata;
            WB_PC4: writeback_data_reg = pc_plus4;
            WB_UPPER: writeback_data_reg = immediate;
            WB_CSR: writeback_data_reg = csr_rdata;
            default: writeback_data_reg = 32'd0;
        endcase
    end
    assign writeback_data = writeback_data_reg;

    reg [31:0] next_pc;
    always @* begin
        if (branch_kind != BR_NONE && branch_taken)
            next_pc = pc_imm_target;
        else if (jump_kind == JUMP_JAL)
            next_pc = pc_imm_target;
        else if (jump_kind == JUMP_JALR)
            next_pc = jalr_target;
        else
            next_pc = pc_plus4;
    end

    always @(posedge clk or posedge rst) begin
        if (rst)
            pc <= 32'd0;
        else if (trap_valid)
            pc <= trap_vector;
        else if (mret_commit)
            pc <= return_pc;
        else
            pc <= next_pc;
    end
endmodule
