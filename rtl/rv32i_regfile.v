module rv32i_regfile (
    input clk,
    input rst,
    input we,
    input [4:0] rs1_addr,
    input [4:0] rs2_addr,
    input [4:0] rd_addr,
    input [31:0] rd_data,
    output [31:0] rs1_data,
    output [31:0] rs2_data
);
    reg [31:0] registers [0:31];
    integer index;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (index = 0; index < 32; index = index + 1)
                registers[index] <= 32'd0;
        end else if (we && rd_addr != 5'd0) begin
            registers[rd_addr] <= rd_data;
        end
    end

    assign rs1_data = (rs1_addr == 5'd0) ? 32'd0 : registers[rs1_addr];
    assign rs2_data = (rs2_addr == 5'd0) ? 32'd0 : registers[rs2_addr];
endmodule
