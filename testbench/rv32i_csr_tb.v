`timescale 1ns/1ps
module rv32i_csr_tb;
    localparam [2:0] CSR_CSRRW = 3'd0;
    localparam [2:0] CSR_CSRRS = 3'd1;
    localparam [2:0] CSR_CSRRC = 3'd2;
    localparam [2:0] CSR_CSRRSI = 3'd4;
    localparam [2:0] CSR_CSRRCI = 3'd5;

    reg clk = 0;
    reg rst = 1;
    reg [11:0] csr_addr = 0;
    reg csr_read_en = 0;
    reg csr_write_en = 0;
    reg [2:0] csr_op = 0;
    reg [31:0] csr_wdata = 0;
    reg csr_commit = 0;
    reg irq = 0;
    reg trap_valid = 0;
    reg trap_interrupt = 0;
    reg [30:0] trap_cause = 0;
    reg [31:0] trap_pc = 0;
    reg mret_commit = 0;
    wire [31:0] csr_rdata;
    wire csr_illegal;
    wire irq_eligible;
    wire [31:0] trap_vector;
    wire [31:0] return_pc;
    integer checks = 0;
    integer errors = 0;

    always #5 clk = ~clk;

    rv32i_csr dut (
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
        .trap_pc(trap_pc),
        .mret_commit(mret_commit),
        .csr_rdata(csr_rdata),
        .csr_illegal(csr_illegal),
        .irq_eligible(irq_eligible),
        .trap_vector(trap_vector),
        .return_pc(return_pc)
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

    task read_csr;
        input [11:0] address;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            csr_addr = address;
            csr_read_en = 1;
            csr_write_en = 0;
            csr_commit = 0;
            #1;
            check(!csr_illegal && csr_rdata === expected, label_text);
        end
    endtask

    task write_csr;
        input [11:0] address;
        input [2:0] operation;
        input [31:0] value;
        input [31:0] expected;
        input [511:0] label_text;
        begin
            @(negedge clk);
            csr_addr = address;
            csr_read_en = 1;
            csr_write_en = 1;
            csr_op = operation;
            csr_wdata = value;
            #1;
            check(!csr_illegal, "writable CSR access is legal");
            csr_commit = 1;
            @(posedge clk);
            #1;
            csr_commit = 0;
            csr_write_en = 0;
            csr_read_en = 1;
            #1;
            check(csr_rdata === expected, label_text);
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst = 0;
        #1;
        read_csr(12'h300, 32'h00001800, "reset mstatus reports MPP=M");
        read_csr(12'h301, 32'h40000100, "misa advertises RV32I only");
        read_csr(12'h304, 32'd0, "mie resets disabled");
        read_csr(12'h305, 32'h00000100, "mtvec resets to direct 0x100");
        read_csr(12'h340, 32'd0, "mscratch reset value");
        read_csr(12'h341, 32'd0, "mepc reset value");
        read_csr(12'h342, 32'd0, "mcause reset value");
        read_csr(12'h343, 32'd0, "mtval is read-only zero");
        read_csr(12'h344, 32'd0, "mip MEIP reflects low irq");
        check(return_pc == 32'd0 && trap_vector == 32'h00000100,
              "reset return PC and direct trap vector");

        @(negedge clk);
        csr_addr = 12'h340;
        csr_read_en = 0;
        csr_write_en = 1;
        csr_op = CSR_CSRRW;
        csr_wdata = 32'hDEADBEEF;
        csr_commit = 0;
        @(posedge clk);
        #1;
        check(!csr_illegal && csr_rdata == 32'd0,
              "CSR write intent does not mutate state without commit");
        @(negedge clk);
        csr_commit = 1;
        @(posedge clk);
        #1;
        csr_commit = 0;
        csr_write_en = 0;
        csr_read_en = 1;
        #1;
        check(csr_rdata == 32'hDEADBEEF,
              "CSRRW write succeeds when read is suppressed for rd=x0");

        write_csr(12'h340, CSR_CSRRW, 32'hA5A55AA5,
                  32'hA5A55AA5, "CSRRW writes mscratch");
        write_csr(12'h340, CSR_CSRRS, 32'h00FF0000,
                  32'hA5FF5AA5, "CSRRS sets selected bits");
        write_csr(12'h340, CSR_CSRRC, 32'h000F0005,
                  32'hA5F05AA0, "CSRRC clears selected bits");
        write_csr(12'h340, CSR_CSRRSI, 32'h00000010,
                  32'hA5F05AB0, "CSRRSI sets immediate mask");
        write_csr(12'h340, CSR_CSRRCI, 32'h00000030,
                  32'hA5F05A80, "CSRRCI clears immediate mask");

        @(negedge clk);
        csr_addr = 12'h340;
        csr_read_en = 1;
        csr_write_en = 0;
        csr_op = CSR_CSRRS;
        csr_wdata = 32'hFFFFFFFF;
        csr_commit = 1;
        @(posedge clk);
        #1;
        csr_commit = 0;
        #1;
        check(csr_rdata == 32'hA5F05A80,
              "suppressed CSR write intent leaves state unchanged");

        write_csr(12'h300, CSR_CSRRW, 32'hFFFFFFFF,
                  32'h00001888, "mstatus exposes only MPP, MPIE and MIE");
        write_csr(12'h304, CSR_CSRRW, 32'hFFFFFFFF,
                  32'h00000800, "mie exposes only MEIE");
        irq = 1;
        #1;
        read_csr(12'h344, 32'h00000800, "mip MEIP follows asserted irq");
        check(irq_eligible, "irq is eligible with MEIE and MIE enabled");

        write_csr(12'h300, CSR_CSRRC, 32'h00000008,
                  32'h00001880, "clearing MIE masks interrupt eligibility");
        #1;
        check(!irq_eligible, "global MIE masks pending external irq");
        write_csr(12'h300, CSR_CSRRS, 32'h00000008,
                  32'h00001888, "CSRRS re-enables MIE");

        write_csr(12'h305, CSR_CSRRW, 32'h00000201,
                  32'h00000201, "mtvec accepts vectored mode");
        trap_interrupt = 1;
        trap_cause = 31'd11;
        #1;
        check(trap_vector == 32'h0000022C,
              "vectored MEI target is BASE plus four times cause 11");
        trap_interrupt = 0;
        trap_cause = 31'd2;
        #1;
        check(trap_vector == 32'h00000200,
              "synchronous exception uses mtvec BASE in vectored mode");

        write_csr(12'h305, CSR_CSRRW, 32'h00000302,
                  32'h00000300, "reserved mtvec mode coerces to direct");
        write_csr(12'h341, CSR_CSRRW, 32'h00001237,
                  32'h00001234, "mepc clears low alignment bits");
        check(return_pc == 32'h00001234, "MRET return PC reflects mepc");

        write_csr(12'h305, CSR_CSRRW, 32'h00000201,
                  32'h00000201, "restore vectored mtvec for trap test");
        write_csr(12'h300, CSR_CSRRW, 32'h00000008,
                  32'h00001808, "set MIE before trap entry");
        @(negedge clk);
        trap_valid = 1;
        trap_interrupt = 1;
        trap_cause = 31'd11;
        trap_pc = 32'h00000480;
        #1;
        check(trap_vector == 32'h0000022C,
              "accepted interrupt candidate selects vector for cause 11");
        @(posedge clk);
        #1;
        trap_valid = 0;
        trap_interrupt = 0;
        read_csr(12'h341, 32'h00000480, "trap entry saves interrupted PC");
        read_csr(12'h342, 32'h8000000B, "trap entry records machine external cause 11");
        read_csr(12'h300, 32'h00001880, "trap moves MIE to MPIE and clears MIE");

        @(negedge clk);
        mret_commit = 1;
        @(posedge clk);
        #1;
        mret_commit = 0;
        read_csr(12'h300, 32'h00001888, "MRET restores MIE and sets MPIE");
        check(return_pc == 32'h00000480,
              "MRET target is saved mepc");

        csr_addr = 12'h301;
        csr_read_en = 1;
        csr_write_en = 1;
        csr_op = CSR_CSRRW;
        csr_wdata = 32'd0;
        #1;
        check(csr_illegal, "write to read-only misa is illegal");
        csr_commit = 1;
        @(posedge clk);
        #1;
        csr_commit = 0;
        csr_write_en = 0;
        read_csr(12'h301, 32'h40000100, "illegal misa write has no effect");

        csr_addr = 12'h344;
        csr_read_en = 0;
        csr_write_en = 1;
        #1;
        check(csr_illegal, "write to read-only mip is illegal");
        csr_write_en = 0;
        csr_addr = 12'h343;
        csr_read_en = 1;
        csr_write_en = 1;
        #1;
        check(csr_illegal, "write to read-only mtval is illegal");

        csr_addr = 12'hB00;
        csr_read_en = 1;
        csr_write_en = 0;
        #1;
        check(csr_illegal && csr_rdata == 32'd0,
              "read from unsupported CSR is illegal");
        csr_addr = 12'hB00;
        csr_read_en = 0;
        csr_write_en = 1;
        #1;
        check(csr_illegal, "write to unsupported CSR is illegal");
        csr_read_en = 0;
        csr_write_en = 0;
        #1;
        check(!csr_illegal, "no CSR access intent does not fault");

        $display("CSR CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("CSR TEST: ALL PASSED");
        else
            $display("CSR TEST: FAILED");
        $finish;
    end
endmodule
