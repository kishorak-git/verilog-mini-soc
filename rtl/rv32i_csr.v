module rv32i_csr (
    input clk,
    input rst,
    input [11:0] csr_addr,
    input csr_read_en,
    input csr_write_en,
    input [2:0] csr_op,
    input [31:0] csr_wdata,
    input csr_commit,
    input irq,
    input trap_valid,
    input trap_interrupt,
    input [30:0] trap_cause,
    input [31:0] trap_pc,
    input mret_commit,
    output reg [31:0] csr_rdata,
    output reg csr_illegal,
    output irq_eligible,
    output [31:0] trap_vector,
    output [31:0] return_pc
);
    localparam [2:0] CSR_CSRRW  = 3'd0;
    localparam [2:0] CSR_CSRRS  = 3'd1;
    localparam [2:0] CSR_CSRRC  = 3'd2;
    localparam [2:0] CSR_CSRRWI = 3'd3;
    localparam [2:0] CSR_CSRRSI = 3'd4;
    localparam [2:0] CSR_CSRRCI = 3'd5;

    reg status_mie;
    reg status_mpie;
    reg mie_meie;
    reg [31:0] mtvec_reg;
    reg [31:0] mscratch_reg;
    reg [31:0] mepc_reg;
    reg [31:0] mcause_reg;
    reg [31:0] csr_next_value;

    always @* begin
        csr_rdata = 32'd0;
        case (csr_addr)
            12'h300: begin
                csr_rdata[12:11] = 2'b11;
                csr_rdata[7] = status_mpie;
                csr_rdata[3] = status_mie;
            end
            12'h301: csr_rdata = 32'h40000100;
            12'h304: csr_rdata[11] = mie_meie;
            12'h305: csr_rdata = mtvec_reg;
            12'h340: csr_rdata = mscratch_reg;
            12'h341: csr_rdata = mepc_reg;
            12'h342: csr_rdata = mcause_reg;
            12'h343: csr_rdata = 32'd0;
            12'h344: csr_rdata[11] = irq;
            default: csr_rdata = 32'd0;
        endcase

        csr_illegal = 1'b0;
        if (csr_read_en || csr_write_en) begin
            case (csr_addr)
                12'h300, 12'h304, 12'h305, 12'h340, 12'h341, 12'h342: begin
                    if (csr_op > CSR_CSRRCI)
                        csr_illegal = 1'b1;
                end
                12'h301, 12'h343, 12'h344: begin
                    if (csr_write_en || csr_op > CSR_CSRRCI)
                        csr_illegal = 1'b1;
                end
                default: csr_illegal = 1'b1;
            endcase
        end

        case (csr_op)
            CSR_CSRRW, CSR_CSRRWI:
                csr_next_value = csr_wdata;
            CSR_CSRRS, CSR_CSRRSI:
                csr_next_value = csr_rdata | csr_wdata;
            CSR_CSRRC, CSR_CSRRCI:
                csr_next_value = csr_rdata & ~csr_wdata;
            default:
                csr_next_value = csr_rdata;
        endcase
    end

    assign irq_eligible = irq && status_mie && mie_meie;
    assign return_pc = mepc_reg;
    assign trap_vector = (mtvec_reg & 32'hFFFFFFFC) +
                         ((mtvec_reg[1:0] == 2'b01 && trap_interrupt) ?
                          {trap_cause[29:0], 2'b00} : 32'd0);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            status_mie <= 1'b0;
            status_mpie <= 1'b0;
            mie_meie <= 1'b0;
            mtvec_reg <= 32'h00000100;
            mscratch_reg <= 32'd0;
            mepc_reg <= 32'd0;
            mcause_reg <= 32'd0;
        end else if (trap_valid) begin
            mepc_reg <= {trap_pc[31:2], 2'b00};
            mcause_reg <= {trap_interrupt, trap_cause};
            status_mpie <= status_mie;
            status_mie <= 1'b0;
        end else if (mret_commit) begin
            status_mie <= status_mpie;
            status_mpie <= 1'b1;
        end else if (csr_commit && csr_write_en && !csr_illegal) begin
            case (csr_addr)
                12'h300: begin
                    status_mie <= csr_next_value[3];
                    status_mpie <= csr_next_value[7];
                end
                12'h304: mie_meie <= csr_next_value[11];
                12'h305: begin
                    mtvec_reg[31:2] <= csr_next_value[31:2];
                    mtvec_reg[1:0] <= (csr_next_value[1:0] == 2'b01) ?
                                      2'b01 : 2'b00;
                end
                12'h340: mscratch_reg <= csr_next_value;
                12'h341: mepc_reg <= {csr_next_value[31:2], 2'b00};
                12'h342: mcause_reg <= csr_next_value;
                default: begin end
            endcase
        end
    end
endmodule
