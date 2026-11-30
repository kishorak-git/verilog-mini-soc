module rv32i_imem #(
    parameter INIT_FILE = ""
) (
    input [31:0] addr,
    output [31:0] instr,
    output access_fault,
    output misaligned
);
    localparam [31:0] NOP = 32'h00000013;
    reg [31:0] memory [0:1023];
    integer index;

    initial begin
        for (index = 0; index < 1024; index = index + 1)
            memory[index] = NOP;
        if (INIT_FILE != "")
            $readmemh(INIT_FILE, memory);
    end

    assign access_fault = (addr[31:12] != 20'd0);
    assign misaligned = (addr[1:0] != 2'b00);
    assign instr = (access_fault || misaligned) ? NOP : memory[addr[11:2]];
endmodule
