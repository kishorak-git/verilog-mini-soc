`timescale 1ns/1ps
module rv32i_core_tb;
    localparam [31:0] NOP = 32'h00000013;

    reg clk = 0;
    reg rst = 1;
    reg irq = 0;
    reg [31:0] imem_words [0:1023];
    wire [31:0] imem_data;
    wire [31:0] imem_addr;
    wire imem_fault;
    wire imem_misaligned;

    wire dmem_req;
    wire dmem_we;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire [1:0] dmem_size;
    wire dmem_unsigned;
    wire [31:0] dmem_rdata;
    wire dmem_fault;
    reg [31:0] dmem_words [0:1023];

    reg [31:0] request_addr [0:127];
    reg [31:0] request_wdata [0:127];
    reg [1:0] request_size [0:127];
    reg request_unsigned [0:127];
    reg request_write [0:127];
    integer request_count = 0;
    integer checks = 0;
    integer errors = 0;
    integer index;

    always #5 clk = ~clk;

    rv32i_imem instruction_memory (
        .addr(imem_addr),
        .instr(imem_data),
        .access_fault(imem_fault),
        .misaligned(imem_misaligned)
    );

    wire [31:0] raw_dmem_word = dmem_words[dmem_addr[11:2]];
    wire [7:0] selected_byte = raw_dmem_word >> {dmem_addr[1:0], 3'b000};
    wire [15:0] selected_half = dmem_addr[1] ?
                                raw_dmem_word[31:16] : raw_dmem_word[15:0];
    assign dmem_rdata =
        (dmem_size == 2'd0) ?
            (dmem_unsigned ? {24'd0, selected_byte} :
                             {{24{selected_byte[7]}}, selected_byte}) :
        (dmem_size == 2'd1) ?
            (dmem_unsigned ? {16'd0, selected_half} :
                             {{16{selected_half[15]}}, selected_half}) :
            raw_dmem_word;
    assign dmem_fault = (dmem_addr[31:16] != 16'd0);

    rv32i_core dut (
        .clk(clk),
        .rst(rst),
        .imem_addr(imem_addr),
        .imem_data(imem_data),
        .imem_fault(imem_fault),
        .dmem_req(dmem_req),
        .dmem_we(dmem_we),
        .dmem_addr(dmem_addr),
        .dmem_wdata(dmem_wdata),
        .dmem_size(dmem_size),
        .dmem_unsigned(dmem_unsigned),
        .dmem_rdata(dmem_rdata),
        .dmem_fault(dmem_fault),
        .irq(irq)
    );

    function [31:0] enc_i;
        input [11:0] immediate;
        input [4:0] source;
        input [2:0] funct3;
        input [4:0] destination;
        input [6:0] opcode;
        begin
            enc_i = {immediate, source, funct3, destination, opcode};
        end
    endfunction

    function [31:0] enc_r;
        input [6:0] funct7;
        input [4:0] source2;
        input [4:0] source1;
        input [2:0] funct3;
        input [4:0] destination;
        begin
            enc_r = {funct7, source2, source1, funct3, destination, 7'b0110011};
        end
    endfunction

    function [31:0] enc_s;
        input [11:0] immediate;
        input [4:0] source2;
        input [4:0] source1;
        input [2:0] funct3;
        begin
            enc_s = {immediate[11:5], source2, source1, funct3,
                     immediate[4:0], 7'b0100011};
        end
    endfunction

    function [31:0] enc_b;
        input [12:0] immediate;
        input [4:0] source2;
        input [4:0] source1;
        input [2:0] funct3;
        begin
            enc_b = {immediate[12], immediate[10:5], source2, source1,
                     funct3, immediate[4:1], immediate[11], 7'b1100011};
        end
    endfunction

    function [31:0] enc_j;
        input [20:0] immediate;
        input [4:0] destination;
        begin
            enc_j = {immediate[20], immediate[10:1], immediate[11],
                     immediate[19:12], destination, 7'b1101111};
        end
    endfunction

    function [31:0] enc_u;
        input [19:0] immediate;
        input [4:0] destination;
        begin
            enc_u = {immediate, destination, 7'b0110111};
        end
    endfunction

    function [31:0] enc_auipc;
        input [19:0] immediate;
        input [4:0] destination;
        begin
            enc_auipc = {immediate, destination, 7'b0010111};
        end
    endfunction

    function [31:0] enc_csr;
        input [11:0] address;
        input [4:0] source;
        input [2:0] funct3;
        input [4:0] destination;
        begin
            enc_csr = {address, source, funct3, destination, 7'b1110011};
        end
    endfunction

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

    task fill_program;
        integer word_index;
        begin
            for (word_index = 0; word_index < 1024; word_index = word_index + 1)
                imem_words[word_index] = NOP;
        end
    endtask

    task reset_core;
        integer word_index;
        begin
            #1;
            for (word_index = 0; word_index < 1024; word_index = word_index + 1)
                instruction_memory.memory[word_index] = imem_words[word_index];
            rst = 1;
            irq = 0;
            #1;
            repeat (2) @(posedge clk);
            #1;
            rst = 0;
        end
    endtask

    task run_cycles;
        input integer cycle_count;
        integer cycle_index;
        begin
            for (cycle_index = 0; cycle_index < cycle_count;
                 cycle_index = cycle_index + 1) begin
                @(posedge clk);
                #1;
            end
        end
    endtask

    always @(posedge clk) begin
        if (!rst && dmem_req) begin
            request_addr[request_count] = dmem_addr;
            request_wdata[request_count] = dmem_wdata;
            request_size[request_count] = dmem_size;
            request_unsigned[request_count] = dmem_unsigned;
            request_write[request_count] = dmem_we;
            request_count = request_count + 1;

            if (dmem_we && !dmem_fault) begin
                case (dmem_size)
                    2'd0: begin
                        case (dmem_addr[1:0])
                            2'd0: dmem_words[dmem_addr[11:2]][7:0] <= dmem_wdata[7:0];
                            2'd1: dmem_words[dmem_addr[11:2]][15:8] <= dmem_wdata[7:0];
                            2'd2: dmem_words[dmem_addr[11:2]][23:16] <= dmem_wdata[7:0];
                            2'd3: dmem_words[dmem_addr[11:2]][31:24] <= dmem_wdata[7:0];
                        endcase
                    end
                    2'd1: begin
                        if (dmem_addr[1])
                            dmem_words[dmem_addr[11:2]][31:16] <= dmem_wdata[15:0];
                        else
                            dmem_words[dmem_addr[11:2]][15:0] <= dmem_wdata[15:0];
                    end
                    2'd2: dmem_words[dmem_addr[11:2]] <= dmem_wdata;
                    default: begin end
                endcase
            end
        end
    end

    initial begin
        fill_program();
        for (index = 0; index < 1024; index = index + 1)
            dmem_words[index] = 32'd0;

        imem_words[0] = enc_i(12'd7, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_i(12'd12, 5'd0, 3'b000, 5'd2, 7'b0010011);
        imem_words[2] = enc_r(7'h00, 5'd2, 5'd1, 3'b000, 5'd3);
        imem_words[3] = enc_r(7'h20, 5'd1, 5'd2, 3'b000, 5'd4);
        imem_words[4] = enc_r(7'h00, 5'd2, 5'd1, 3'b111, 5'd5);
        imem_words[5] = enc_r(7'h00, 5'd2, 5'd1, 3'b110, 5'd6);
        imem_words[6] = enc_r(7'h00, 5'd2, 5'd1, 3'b100, 5'd7);
        imem_words[7] = enc_r(7'h00, 5'd2, 5'd1, 3'b001, 5'd8);
        imem_words[8] = enc_r(7'h00, 5'd2, 5'd8, 3'b101, 5'd9);
        imem_words[9] = enc_u(20'h80000, 5'd10);
        imem_words[10] = enc_r(7'h20, 5'd2, 5'd10, 3'b101, 5'd11);
        imem_words[11] = enc_r(7'h00, 5'd1, 5'd11, 3'b010, 5'd12);
        imem_words[12] = enc_r(7'h00, 5'd1, 5'd11, 3'b011, 5'd13);
        imem_words[13] = enc_i(12'hFFF, 5'd1, 3'b000, 5'd14, 7'b0010011);
        imem_words[14] = enc_i(12'd1, 5'd11, 3'b010, 5'd15, 7'b0010011);
        imem_words[15] = enc_i(12'd1, 5'd11, 3'b011, 5'd16, 7'b0010011);
        imem_words[16] = enc_i(12'd3, 5'd6, 3'b100, 5'd17, 7'b0010011);
        imem_words[17] = enc_i(12'd8, 5'd5, 3'b110, 5'd18, 7'b0010011);
        imem_words[18] = enc_i(12'd7, 5'd2, 3'b111, 5'd19, 7'b0010011);
        imem_words[19] = enc_i(12'd3, 5'd1, 3'b001, 5'd20, 7'b0010011);
        imem_words[20] = enc_i(12'd2, 5'd20, 3'b101, 5'd21, 7'b0010011);
        imem_words[21] = enc_i(12'h41F, 5'd10, 3'b101, 5'd22, 7'b0010011);
        imem_words[22] = enc_auipc(20'd0, 5'd27);
        imem_words[23] = enc_j(21'd8, 5'd23);
        imem_words[24] = enc_i(12'd99, 5'd0, 3'b000, 5'd24, 7'b0010011);
        imem_words[25] = enc_i(12'd113, 5'd0, 3'b000, 5'd25, 7'b0010011);
        imem_words[26] = enc_i(12'd0, 5'd25, 3'b000, 5'd26, 7'b1100111);
        imem_words[27] = enc_i(12'd99, 5'd0, 3'b000, 5'd28, 7'b0010011);
        imem_words[28] = enc_i(12'd29, 5'd0, 3'b000, 5'd29, 7'b0010011);
        imem_words[29] = 32'h0FF0000F;
        imem_words[30] = enc_i(12'd1, 5'd1, 3'b000, 5'd0, 7'b0010011);
        imem_words[31] = enc_j(21'd0, 5'd0);

        reset_core();
        check(imem_addr == 32'd0, "core PC resets to zero");
        run_cycles(34);
        check(dut.regfile_unit.registers[3] == 32'd19 &&
              dut.regfile_unit.registers[4] == 32'd5,
              "consecutive register dependencies and ADD/SUB");
        check(dut.regfile_unit.registers[5] == 32'd4 &&
              dut.regfile_unit.registers[6] == 32'd15 &&
              dut.regfile_unit.registers[7] == 32'd11,
              "register AND/OR/XOR results");
        check(dut.regfile_unit.registers[8] == 32'h00007000 &&
              dut.regfile_unit.registers[9] == 32'd7,
              "register SLL and SRL results");
        check(dut.regfile_unit.registers[10] == 32'h80000000 &&
              dut.regfile_unit.registers[11] == 32'hFFF80000,
              "LUI and signed register SRA results");
        check(dut.regfile_unit.registers[12] == 32'd1 &&
              dut.regfile_unit.registers[13] == 32'd0,
              "signed and unsigned register comparisons");
        check(dut.regfile_unit.registers[14] == 32'd6 &&
              dut.regfile_unit.registers[15] == 32'd1 &&
              dut.regfile_unit.registers[16] == 32'd0,
              "ADDI, SLTI and SLTIU results");
        check(dut.regfile_unit.registers[17] == 32'd12 &&
              dut.regfile_unit.registers[18] == 32'd12 &&
              dut.regfile_unit.registers[19] == 32'd4,
              "immediate XOR/OR/AND results");
        check(dut.regfile_unit.registers[20] == 32'd56 &&
              dut.regfile_unit.registers[21] == 32'd14 &&
              dut.regfile_unit.registers[22] == 32'hFFFFFFFF,
              "immediate shifts including arithmetic sign fill");
        check(dut.regfile_unit.registers[27] == 32'd88,
              "AUIPC adds its instruction PC");
        check(dut.regfile_unit.registers[23] == 32'd96 &&
              dut.regfile_unit.registers[24] == 32'd0,
              "JAL target and link with skipped instruction");
        check(dut.regfile_unit.registers[26] == 32'd108 &&
              dut.regfile_unit.registers[28] == 32'd0 &&
              dut.regfile_unit.registers[29] == 32'd29,
              "JALR clears bit zero and writes link");
        check(dut.regfile_unit.registers[0] == 32'd0,
              "core writeback preserves x0 as zero");
        check(imem_addr == 32'd124,
              "FENCE retires sequentially before the terminal loop");

        fill_program();
        imem_words[0] = enc_i(12'd5, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_i(12'd5, 5'd0, 3'b000, 5'd2, 7'b0010011);
        imem_words[2] = enc_i(12'd0, 5'd0, 3'b000, 5'd3, 7'b0010011);
        imem_words[3] = enc_i(12'hFFF, 5'd0, 3'b000, 5'd4, 7'b0010011);
        imem_words[4] = enc_b(13'd8, 5'd2, 5'd1, 3'b000);
        imem_words[5] = enc_i(12'd1, 5'd0, 3'b000, 5'd10, 7'b0010011);
        imem_words[6] = enc_b(13'd8, 5'd2, 5'd1, 3'b001);
        imem_words[7] = enc_i(12'd11, 5'd0, 3'b000, 5'd11, 7'b0010011);
        imem_words[8] = enc_b(13'd8, 5'd3, 5'd1, 3'b001);
        imem_words[9] = enc_i(12'd1, 5'd0, 3'b000, 5'd12, 7'b0010011);
        imem_words[10] = enc_b(13'd8, 5'd3, 5'd1, 3'b000);
        imem_words[11] = enc_i(12'd13, 5'd0, 3'b000, 5'd13, 7'b0010011);
        imem_words[12] = enc_b(13'd8, 5'd1, 5'd4, 3'b100);
        imem_words[13] = enc_i(12'd1, 5'd0, 3'b000, 5'd14, 7'b0010011);
        imem_words[14] = enc_b(13'd8, 5'd1, 5'd4, 3'b101);
        imem_words[15] = enc_i(12'd15, 5'd0, 3'b000, 5'd15, 7'b0010011);
        imem_words[16] = enc_b(13'd8, 5'd4, 5'd1, 3'b110);
        imem_words[17] = enc_i(12'd1, 5'd0, 3'b000, 5'd16, 7'b0010011);
        imem_words[18] = enc_b(13'd8, 5'd4, 5'd1, 3'b111);
        imem_words[19] = enc_i(12'd17, 5'd0, 3'b000, 5'd17, 7'b0010011);
        imem_words[20] = enc_b(13'd8, 5'd1, 5'd4, 3'b111);
        imem_words[21] = enc_i(12'd1, 5'd0, 3'b000, 5'd18, 7'b0010011);
        imem_words[22] = enc_b(13'd8, 5'd1, 5'd4, 3'b110);
        imem_words[23] = enc_i(12'd19, 5'd0, 3'b000, 5'd19, 7'b0010011);
        imem_words[24] = enc_j(21'd8, 5'd20);
        imem_words[25] = enc_i(12'd1, 5'd0, 3'b000, 5'd21, 7'b0010011);
        imem_words[26] = enc_i(12'd22, 5'd0, 3'b000, 5'd22, 7'b0010011);
        imem_words[27] = enc_i(12'd125, 5'd0, 3'b000, 5'd24, 7'b0010011);
        imem_words[28] = enc_i(12'd0, 5'd24, 3'b000, 5'd23, 7'b1100111);
        imem_words[29] = enc_i(12'd1, 5'd0, 3'b000, 5'd25, 7'b0010011);
        imem_words[30] = enc_i(12'd1, 5'd0, 3'b000, 5'd26, 7'b0010011);
        imem_words[31] = enc_i(12'd27, 5'd0, 3'b000, 5'd27, 7'b0010011);
        imem_words[32] = enc_j(21'd0, 5'd0);

        reset_core();
        run_cycles(35);
        check(dut.regfile_unit.registers[10] == 32'd0 &&
              dut.regfile_unit.registers[11] == 32'd11 &&
              dut.regfile_unit.registers[12] == 32'd0,
              "BEQ/BNE taken and not-taken paths");
        check(dut.regfile_unit.registers[13] == 32'd13 &&
              dut.regfile_unit.registers[14] == 32'd0 &&
              dut.regfile_unit.registers[15] == 32'd15,
              "BEQ and signed BLT/BGE paths");
        check(dut.regfile_unit.registers[16] == 32'd0 &&
              dut.regfile_unit.registers[17] == 32'd17 &&
              dut.regfile_unit.registers[18] == 32'd0 &&
              dut.regfile_unit.registers[19] == 32'd19,
              "unsigned BLTU/BGEU taken and not-taken paths");
        check(dut.regfile_unit.registers[20] == 32'd100 &&
              dut.regfile_unit.registers[21] == 32'd0 &&
              dut.regfile_unit.registers[22] == 32'd22,
              "JAL skips sequential instruction and records link");
        check(dut.regfile_unit.registers[23] == 32'd116 &&
              dut.regfile_unit.registers[25] == 32'd0 &&
              dut.regfile_unit.registers[26] == 32'd0 &&
              dut.regfile_unit.registers[27] == 32'd27,
              "JALR to odd address clears bit zero and skips instructions");

        fill_program();
        imem_words[0] = enc_i(12'h100, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_i(12'hFFF, 5'd0, 3'b000, 5'd2, 7'b0010011);
        imem_words[2] = enc_s(12'd0, 5'd2, 5'd1, 3'b010);
        imem_words[3] = enc_i(12'd0, 5'd1, 3'b000, 5'd3, 7'b0000011);
        imem_words[4] = enc_i(12'd0, 5'd1, 3'b100, 5'd4, 7'b0000011);
        imem_words[5] = enc_s(12'd2, 5'd2, 5'd1, 3'b001);
        imem_words[6] = enc_i(12'd2, 5'd1, 3'b001, 5'd5, 7'b0000011);
        imem_words[7] = enc_i(12'd2, 5'd1, 3'b101, 5'd6, 7'b0000011);
        imem_words[8] = enc_i(12'd0, 5'd1, 3'b010, 5'd7, 7'b0000011);
        imem_words[9] = enc_s(12'd1, 5'd0, 5'd1, 3'b000);
        imem_words[10] = enc_i(12'd1, 5'd1, 3'b100, 5'd8, 7'b0000011);
        imem_words[11] = enc_i(12'd0, 5'd1, 3'b010, 5'd9, 7'b0000011);
        imem_words[12] = enc_j(21'd0, 5'd0);

        for (index = 0; index < 1024; index = index + 1)
            dmem_words[index] = 32'd0;
        request_count = 0;
        reset_core();
        run_cycles(15);
        check(request_count == 10, "all expected load/store requests were issued");
        check(dut.regfile_unit.registers[3] == 32'hFFFFFFFF &&
              dut.regfile_unit.registers[4] == 32'h000000FF,
              "LB sign extends and LBU zero extends");
        check(dut.regfile_unit.registers[5] == 32'hFFFFFFFF &&
              dut.regfile_unit.registers[6] == 32'h0000FFFF,
              "LH sign extends and LHU zero extends");
        check(dut.regfile_unit.registers[7] == 32'hFFFFFFFF &&
              dut.regfile_unit.registers[8] == 32'd0 &&
              dut.regfile_unit.registers[9] == 32'hFFFF00FF,
              "LW and byte-lane load results");
        check(request_write[0] && request_addr[0] == 32'h100 &&
              request_size[0] == 2'd2 && request_wdata[0] == 32'hFFFFFFFF,
              "SW request carries word address, size and source data");
        check(!request_write[1] && request_addr[1] == 32'h100 &&
              request_size[1] == 2'd0 && !request_unsigned[1],
              "LB request controls");
        check(!request_write[2] && request_size[2] == 2'd0 &&
              request_unsigned[2], "LBU request controls");
        check(request_write[3] && request_addr[3] == 32'h102 &&
              request_size[3] == 2'd1 && request_wdata[3] == 32'hFFFFFFFF,
              "SH request controls");
        check(!request_write[4] && request_size[4] == 2'd1 &&
              !request_unsigned[4], "LH request controls");
        check(!request_write[5] && request_size[5] == 2'd1 &&
              request_unsigned[5], "LHU request controls");
        check(!request_write[6] && request_size[6] == 2'd2,
              "LW request controls");
        check(request_write[7] && request_addr[7] == 32'h101 &&
              request_size[7] == 2'd0 && request_wdata[7] == 32'd0,
              "SB request preserves byte address and source data");
        check(!request_write[8] && request_addr[8] == 32'h101 &&
              request_unsigned[8], "offset LBU request controls");
        check(!request_write[9] && request_size[9] == 2'd2,
              "final LW request controls");

        fill_program();
        imem_words[0] = enc_j(21'd2, 5'd1);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(1);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd0 &&
              dut.csr_unit.mepc_reg == 32'd0 &&
              dut.regfile_unit.registers[1] == 32'd0,
              "misaligned JAL traps before link write");

        fill_program();
        imem_words[0] = enc_i(12'd6, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_i(12'd0, 5'd1, 3'b000, 5'd2, 7'b1100111);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd0 &&
              dut.csr_unit.mepc_reg == 32'd4 &&
              dut.regfile_unit.registers[2] == 32'd0,
              "misaligned JALR target traps before link write");

        fill_program();
        imem_words[0] = enc_b(13'd2, 5'd0, 5'd0, 3'b000);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(1);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd0 &&
              dut.csr_unit.mepc_reg == 32'd0,
              "taken branch to misaligned target traps");

        fill_program();
        imem_words[0] = enc_i(12'd1, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_b(13'd2, 5'd1, 5'd0, 3'b000);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'd8 && dut.csr_unit.mcause_reg == 32'd0,
              "not-taken branch does not fault on unused target alignment");

        fill_program();
        imem_words[0] = enc_i(12'd257, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_i(12'd0, 5'd1, 3'b001, 5'd2, 7'b0000011);
        imem_words[64] = enc_j(21'd0, 5'd0);
        request_count = 0;
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd4 &&
              dut.csr_unit.mepc_reg == 32'd4 && request_count == 0,
              "misaligned halfword load traps without request");

        fill_program();
        imem_words[0] = enc_i(12'd257, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_s(12'd0, 5'd0, 5'd1, 3'b010);
        imem_words[64] = enc_j(21'd0, 5'd0);
        request_count = 0;
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd6 &&
              dut.csr_unit.mepc_reg == 32'd4 && request_count == 0,
              "misaligned word store traps without request");

        fill_program();
        imem_words[0] = enc_u(20'h00010, 5'd1);
        imem_words[1] = enc_i(12'd0, 5'd1, 3'b010, 5'd2, 7'b0000011);
        imem_words[64] = enc_j(21'd0, 5'd0);
        request_count = 0;
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd5 &&
              dut.csr_unit.mepc_reg == 32'd4 && request_count == 0,
              "load access fault traps and suppresses request");

        fill_program();
        imem_words[0] = enc_u(20'h00010, 5'd1);
        imem_words[1] = enc_s(12'd0, 5'd0, 5'd1, 3'b010);
        imem_words[64] = enc_j(21'd0, 5'd0);
        request_count = 0;
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd7 &&
              dut.csr_unit.mepc_reg == 32'd4 && request_count == 0,
              "store access fault traps and suppresses request");

        fill_program();
        imem_words[0] = enc_j(21'h001000, 5'd0);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(2);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd1 &&
              dut.csr_unit.mepc_reg == 32'h00001000,
              "instruction fetch outside memory raises access fault");

        fill_program();
        imem_words[0] = 32'hFFFFFFFF;
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(1);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd2 &&
              dut.csr_unit.mepc_reg == 32'd0,
              "illegal instruction raises cause 2");

        fill_program();
        imem_words[0] = enc_csr(12'h301, 5'd0, 3'b001, 5'd0);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(1);
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd2 &&
              dut.csr_unit.mepc_reg == 32'd0,
              "CSRRW to read-only misa traps even with rd=x0 and rs1=x0");

        fill_program();
        imem_words[0] = enc_u(20'h00001, 5'd1);
        imem_words[1] = enc_i(12'd1, 5'd1, 3'b101, 5'd1, 7'b0010011);
        imem_words[2] = enc_csr(12'h304, 5'd1, 3'b001, 5'd0);
        imem_words[3] = enc_i(12'd8, 5'd0, 3'b000, 5'd2, 7'b0010011);
        imem_words[4] = enc_csr(12'h300, 5'd2, 3'b001, 5'd0);
        imem_words[5] = enc_i(12'd7, 5'd0, 3'b000, 5'd3, 7'b0010011);
        imem_words[6] = 32'h00000073;
        imem_words[7] = 32'h00100073;
        imem_words[8] = enc_i(12'd9, 5'd0, 3'b000, 5'd4, 7'b0010011);
        imem_words[9] = enc_i(12'd10, 5'd0, 3'b000, 5'd6, 7'b0010011);
        imem_words[10] = enc_j(21'd0, 5'd0);
        imem_words[64] = enc_csr(12'h341, 5'd0, 3'b010, 5'd5);
        imem_words[65] = enc_csr(12'h342, 5'd0, 3'b010, 5'd6);
        imem_words[66] = enc_b(13'd12, 5'd0, 5'd6, 3'b100);
        imem_words[67] = enc_i(12'd4, 5'd5, 3'b000, 5'd5, 7'b0010011);
        imem_words[68] = enc_csr(12'h341, 5'd5, 3'b001, 5'd0);
        imem_words[69] = 32'h30200073;

        reset_core();
        run_cycles(6);
        check(imem_addr == 32'd24 && dut.csr_unit.mie_meie &&
              dut.csr_unit.status_mie,
              "CSR writes enable MEIE and global MIE");
        irq = 1;
        #1;
        check(dut.trap_valid && !dut.trap_interrupt && !dmem_req,
              "synchronous ECALL wins over eligible interrupt");
        @(posedge clk);
        #1;
        irq = 0;
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd11 &&
              dut.csr_unit.mepc_reg == 32'd24,
              "ECALL records M-mode cause 11 and faulting PC");
        run_cycles(6);
        check(imem_addr == 32'd28 &&
              dut.csr_unit.mepc_reg == 32'd28 &&
              dut.regfile_unit.registers[5] == 32'd28,
              "CSR handler reads and advances mepc before MRET");

        @(posedge clk);
        #1;
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'd3 &&
              dut.csr_unit.mepc_reg == 32'd28,
              "EBREAK records breakpoint cause and PC");
        run_cycles(6);
        check(imem_addr == 32'd32 && dut.csr_unit.status_mie,
              "MRET restores MIE and resumes after EBREAK");

        irq = 1;
        #1;
        check(dut.trap_valid && dut.trap_interrupt && !dmem_req,
              "eligible interrupt is taken before current instruction");
        @(posedge clk);
        #1;
        irq = 0;
        check(imem_addr == 32'h00000100 &&
              dut.csr_unit.mcause_reg == 32'h8000000B &&
              dut.csr_unit.mepc_reg == 32'd32 &&
              dut.regfile_unit.registers[4] == 32'd0,
              "external interrupt records cause 11 and suppresses instruction");
        run_cycles(4);
        check(imem_addr == 32'd32 &&
              dut.csr_unit.mepc_reg == 32'd32 &&
              dut.regfile_unit.registers[6] == 32'h8000000B,
              "interrupt MRET retries the unexecuted instruction");
        run_cycles(1);
        check(dut.regfile_unit.registers[4] == 32'd9,
              "instruction executes after interrupt return");

        fill_program();
        imem_words[0] = enc_u(20'h80000, 5'd6);
        imem_words[1] = enc_u(20'h80000, 5'd7);
        imem_words[2] = enc_i(12'hFFF, 5'd7, 3'b000, 5'd7, 7'b0010011);
        imem_words[3] = enc_b(13'd8, 5'd6, 5'd7, 3'b100);
        imem_words[4] = enc_i(12'd1, 5'd0, 3'b000, 5'd10, 7'b0010011);
        imem_words[5] = enc_b(13'd8, 5'd6, 5'd7, 3'b101);
        imem_words[6] = enc_i(12'd99, 5'd0, 3'b000, 5'd11, 7'b0010011);
        imem_words[7] = enc_i(12'd1, 5'd0, 3'b000, 5'd11, 7'b0010011);
        imem_words[8] = enc_j(21'd0, 5'd0);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(12);
        check(dut.regfile_unit.registers[10] == 32'd1 &&
              dut.regfile_unit.registers[11] == 32'd1,
              "BLT false and BGE true at signed comparison boundary");

        fill_program();
        imem_words[0] = enc_i(12'd85, 5'd0, 3'b000, 5'd1, 7'b0010011);
        imem_words[1] = enc_i(12'd15, 5'd0, 3'b000, 5'd2, 7'b0010011);
        imem_words[2] = enc_i(12'd3, 5'd0, 3'b000, 5'd3, 7'b0010011);
        imem_words[3] = enc_csr(12'h340, 5'd1, 3'b001, 5'd4);
        imem_words[4] = enc_csr(12'h340, 5'd2, 3'b010, 5'd5);
        imem_words[5] = enc_csr(12'h340, 5'd3, 3'b011, 5'd6);
        imem_words[6] = enc_csr(12'h340, 5'd18, 3'b101, 5'd7);
        imem_words[7] = enc_csr(12'h340, 5'd5, 3'b110, 5'd8);
        imem_words[8] = enc_csr(12'h340, 5'd3, 3'b111, 5'd9);
        imem_words[9] = enc_csr(12'h340, 5'd0, 3'b010, 5'd0);
        imem_words[10] = enc_csr(12'h340, 5'd0, 3'b110, 5'd0);
        imem_words[11] = enc_csr(12'h340, 5'd2, 3'b001, 5'd0);
        imem_words[12] = enc_csr(12'h340, 5'd26, 3'b101, 5'd0);
        imem_words[13] = enc_j(21'd0, 5'd0);
        imem_words[64] = enc_j(21'd0, 5'd0);
        reset_core();
        run_cycles(18);
        check(dut.regfile_unit.registers[4] == 32'd0 &&
              dut.regfile_unit.registers[5] == 32'h55 &&
              dut.regfile_unit.registers[6] == 32'h5F,
              "CSRRW, CSRRS and CSRRC return prior values");
        check(dut.regfile_unit.registers[7] == 32'h5C &&
              dut.regfile_unit.registers[8] == 32'h12 &&
              dut.regfile_unit.registers[9] == 32'h17,
              "CSRRWI, CSRRSI and CSRRCI return prior values");
        check(dut.csr_unit.mscratch_reg == 32'h1A &&
              dut.regfile_unit.registers[0] == 32'd0,
              "CSR source-zero and destination-zero semantics");

        $display("CORE CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("CORE TEST: ALL PASSED");
        else
            $display("CORE TEST: FAILED");
        $finish;
    end
    initial begin
        $dumpfile("simulation/waves/rv32i_core_tb.vcd");
        $dumpvars(0, rv32i_core_tb);
    end
endmodule
