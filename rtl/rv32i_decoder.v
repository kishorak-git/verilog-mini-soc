module rv32i_decoder (
    input [31:0] instr,
    output reg legal,
    output reg uses_rs1,
    output reg uses_rs2,
    output [4:0] rs1,
    output [4:0] rs2,
    output [4:0] rd,
    output reg rd_we,
    output reg [2:0] imm_kind,
    output reg [3:0] alu_op,
    output reg [1:0] alu_a_sel,
    output reg [1:0] alu_b_sel,
    output reg [2:0] branch_kind,
    output reg [1:0] jump_kind,
    output reg [1:0] mem_kind,
    output reg [1:0] mem_size,
    output reg load_unsigned,
    output reg [2:0] wb_sel,
    output reg csr_en,
    output reg [2:0] csr_op,
    output reg [11:0] csr_addr,
    output reg [4:0] csr_zimm,
    output reg [2:0] system_op
);
    assign rs1 = instr[19:15];
    assign rs2 = instr[24:20];
    assign rd = instr[11:7];

    localparam [2:0] IMM_I = 3'd0;
    localparam [2:0] IMM_S = 3'd1;
    localparam [2:0] IMM_B = 3'd2;
    localparam [2:0] IMM_U = 3'd3;
    localparam [2:0] IMM_J = 3'd4;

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

    localparam [1:0] A_RS1 = 2'd0;
    localparam [1:0] A_PC   = 2'd1;
    localparam [1:0] A_ZERO = 2'd2;
    localparam [1:0] B_RS2  = 2'd0;
    localparam [1:0] B_IMM  = 2'd1;

    localparam [2:0] BR_NONE = 3'd0;
    localparam [2:0] BR_EQ   = 3'd1;
    localparam [2:0] BR_NE   = 3'd2;
    localparam [2:0] BR_LT   = 3'd3;
    localparam [2:0] BR_GE   = 3'd4;
    localparam [2:0] BR_LTU  = 3'd5;
    localparam [2:0] BR_GEU  = 3'd6;

    localparam [1:0] JUMP_NONE = 2'd0;
    localparam [1:0] JUMP_JAL  = 2'd1;
    localparam [1:0] JUMP_JALR = 2'd2;

    localparam [1:0] MEM_NONE  = 2'd0;
    localparam [1:0] MEM_LOAD  = 2'd1;
    localparam [1:0] MEM_STORE = 2'd2;

    localparam [2:0] WB_ALU   = 3'd0;
    localparam [2:0] WB_MEM   = 3'd1;
    localparam [2:0] WB_PC4   = 3'd2;
    localparam [2:0] WB_UPPER = 3'd3;
    localparam [2:0] WB_CSR   = 3'd4;

    localparam [2:0] CSR_CSRRW  = 3'd0;
    localparam [2:0] CSR_CSRRS  = 3'd1;
    localparam [2:0] CSR_CSRRC  = 3'd2;
    localparam [2:0] CSR_CSRRWI = 3'd3;
    localparam [2:0] CSR_CSRRSI = 3'd4;
    localparam [2:0] CSR_CSRRCI = 3'd5;

    localparam [2:0] SYS_NONE  = 3'd0;
    localparam [2:0] SYS_FENCE = 3'd1;
    localparam [2:0] SYS_ECALL = 3'd2;
    localparam [2:0] SYS_EBREAK = 3'd3;
    localparam [2:0] SYS_MRET = 3'd4;

    always @* begin
        legal = 1'b0;
        uses_rs1 = 1'b0;
        uses_rs2 = 1'b0;
        rd_we = 1'b0;
        imm_kind = IMM_I;
        alu_op = ALU_ADD;
        alu_a_sel = A_RS1;
        alu_b_sel = B_RS2;
        branch_kind = BR_NONE;
        jump_kind = JUMP_NONE;
        mem_kind = MEM_NONE;
        mem_size = 2'b00;
        load_unsigned = 1'b0;
        wb_sel = WB_ALU;
        csr_en = 1'b0;
        csr_op = CSR_CSRRW;
        csr_addr = 12'd0;
        csr_zimm = 5'd0;
        system_op = SYS_NONE;

        case (instr[6:0])
            7'b0110111: begin
                legal = 1'b1;
                imm_kind = IMM_U;
                alu_a_sel = A_ZERO;
                alu_b_sel = B_IMM;
                wb_sel = WB_UPPER;
                rd_we = (instr[11:7] != 5'd0);
            end

            7'b0010111: begin
                legal = 1'b1;
                imm_kind = IMM_U;
                alu_a_sel = A_PC;
                alu_b_sel = B_IMM;
                rd_we = (instr[11:7] != 5'd0);
            end

            7'b1101111: begin
                legal = 1'b1;
                imm_kind = IMM_J;
                alu_a_sel = A_PC;
                alu_b_sel = B_IMM;
                jump_kind = JUMP_JAL;
                wb_sel = WB_PC4;
                rd_we = (instr[11:7] != 5'd0);
            end

            7'b1100111: begin
                if (instr[14:12] == 3'b000) begin
                    legal = 1'b1;
                    uses_rs1 = 1'b1;
                    imm_kind = IMM_I;
                    alu_a_sel = A_RS1;
                    alu_b_sel = B_IMM;
                    jump_kind = JUMP_JALR;
                    wb_sel = WB_PC4;
                    rd_we = (instr[11:7] != 5'd0);
                end
            end

            7'b1100011: begin
                imm_kind = IMM_B;
                uses_rs1 = 1'b1;
                uses_rs2 = 1'b1;
                case (instr[14:12])
                    3'b000: begin legal = 1'b1; branch_kind = BR_EQ;  alu_op = ALU_SUB; end
                    3'b001: begin legal = 1'b1; branch_kind = BR_NE;  alu_op = ALU_SUB; end
                    3'b100: begin legal = 1'b1; branch_kind = BR_LT;  alu_op = ALU_SLT; end
                    3'b101: begin legal = 1'b1; branch_kind = BR_GE;  alu_op = ALU_SLT; end
                    3'b110: begin legal = 1'b1; branch_kind = BR_LTU; alu_op = ALU_SLTU; end
                    3'b111: begin legal = 1'b1; branch_kind = BR_GEU; alu_op = ALU_SLTU; end
                    default: begin end
                endcase
            end

            7'b0000011: begin
                uses_rs1 = 1'b1;
                imm_kind = IMM_I;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                mem_kind = MEM_LOAD;
                wb_sel = WB_MEM;
                rd_we = (instr[11:7] != 5'd0);
                case (instr[14:12])
                    3'b000: begin legal = 1'b1; mem_size = 2'd0; end
                    3'b001: begin legal = 1'b1; mem_size = 2'd1; end
                    3'b010: begin legal = 1'b1; mem_size = 2'd2; end
                    3'b100: begin legal = 1'b1; mem_size = 2'd0; load_unsigned = 1'b1; end
                    3'b101: begin legal = 1'b1; mem_size = 2'd1; load_unsigned = 1'b1; end
                    default: begin
                        mem_kind = MEM_NONE;
                        wb_sel = WB_ALU;
                        rd_we = 1'b0;
                    end
                endcase
            end

            7'b0100011: begin
                uses_rs1 = 1'b1;
                uses_rs2 = 1'b1;
                imm_kind = IMM_S;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                mem_kind = MEM_STORE;
                case (instr[14:12])
                    3'b000: begin legal = 1'b1; mem_size = 2'd0; end
                    3'b001: begin legal = 1'b1; mem_size = 2'd1; end
                    3'b010: begin legal = 1'b1; mem_size = 2'd2; end
                    default: mem_kind = MEM_NONE;
                endcase
            end

            7'b0010011: begin
                uses_rs1 = 1'b1;
                imm_kind = IMM_I;
                alu_a_sel = A_RS1;
                alu_b_sel = B_IMM;
                rd_we = (instr[11:7] != 5'd0);
                case (instr[14:12])
                    3'b000: begin legal = 1'b1; alu_op = ALU_ADD; end
                    3'b010: begin legal = 1'b1; alu_op = ALU_SLT; end
                    3'b011: begin legal = 1'b1; alu_op = ALU_SLTU; end
                    3'b100: begin legal = 1'b1; alu_op = ALU_XOR; end
                    3'b110: begin legal = 1'b1; alu_op = ALU_OR; end
                    3'b111: begin legal = 1'b1; alu_op = ALU_AND; end
                    3'b001: begin
                        if (instr[31:25] == 7'b0000000) begin
                            legal = 1'b1;
                            alu_op = ALU_SLL;
                        end
                    end
                    3'b101: begin
                        if (instr[31:25] == 7'b0000000) begin
                            legal = 1'b1;
                            alu_op = ALU_SRL;
                        end else if (instr[31:25] == 7'b0100000) begin
                            legal = 1'b1;
                            alu_op = ALU_SRA;
                        end
                    end
                    default: begin end
                endcase
            end

            7'b0110011: begin
                uses_rs1 = 1'b1;
                uses_rs2 = 1'b1;
                rd_we = (instr[11:7] != 5'd0);
                case (instr[14:12])
                    3'b000: begin
                        if (instr[31:25] == 7'b0000000) begin
                            legal = 1'b1;
                            alu_op = ALU_ADD;
                        end else if (instr[31:25] == 7'b0100000) begin
                            legal = 1'b1;
                            alu_op = ALU_SUB;
                        end
                    end
                    3'b001: begin
                        if (instr[31:25] == 7'b0000000) begin legal = 1'b1; alu_op = ALU_SLL; end
                    end
                    3'b010: begin
                        if (instr[31:25] == 7'b0000000) begin legal = 1'b1; alu_op = ALU_SLT; end
                    end
                    3'b011: begin
                        if (instr[31:25] == 7'b0000000) begin legal = 1'b1; alu_op = ALU_SLTU; end
                    end
                    3'b100: begin
                        if (instr[31:25] == 7'b0000000) begin legal = 1'b1; alu_op = ALU_XOR; end
                    end
                    3'b101: begin
                        if (instr[31:25] == 7'b0000000) begin
                            legal = 1'b1;
                            alu_op = ALU_SRL;
                        end else if (instr[31:25] == 7'b0100000) begin
                            legal = 1'b1;
                            alu_op = ALU_SRA;
                        end
                    end
                    3'b110: begin
                        if (instr[31:25] == 7'b0000000) begin legal = 1'b1; alu_op = ALU_OR; end
                    end
                    3'b111: begin
                        if (instr[31:25] == 7'b0000000) begin legal = 1'b1; alu_op = ALU_AND; end
                    end
                    default: begin end
                endcase
            end

            7'b0001111: begin
                if (instr[14:12] == 3'b000 && instr[31:28] == 4'b0000) begin
                    legal = 1'b1;
                    system_op = SYS_FENCE;
                end
            end

            7'b1110011: begin
                if (instr == 32'h00000073) begin
                    legal = 1'b1;
                    system_op = SYS_ECALL;
                end else if (instr == 32'h00100073) begin
                    legal = 1'b1;
                    system_op = SYS_EBREAK;
                end else if (instr == 32'h30200073) begin
                    legal = 1'b1;
                    system_op = SYS_MRET;
                end else begin
                    case (instr[14:12])
                        3'b001: begin legal = 1'b1; csr_op = CSR_CSRRW; end
                        3'b010: begin legal = 1'b1; csr_op = CSR_CSRRS; end
                        3'b011: begin legal = 1'b1; csr_op = CSR_CSRRC; end
                        3'b101: begin legal = 1'b1; csr_op = CSR_CSRRWI; end
                        3'b110: begin legal = 1'b1; csr_op = CSR_CSRRSI; end
                        3'b111: begin legal = 1'b1; csr_op = CSR_CSRRCI; end
                        default: begin end
                    endcase
                    if (legal) begin
                        csr_en = 1'b1;
                        csr_addr = instr[31:20];
                        csr_zimm = instr[19:15];
                        uses_rs1 = !instr[14];
                        rd_we = (instr[11:7] != 5'd0);
                        wb_sel = WB_CSR;
                    end
                end
            end

            default: begin end
        endcase
    end
endmodule
