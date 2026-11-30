`timescale 1ns/1ps
module ram (
    input clk,
    input sel,
    input [11:0] offset,
    input we,
    input [31:0] wdata,
    input [3:0] be,
    output [31:0] rdata
);
    reg [31:0] memory [0:1023];

    always @(posedge clk) begin
        if (sel && we) begin
            if (be[0]) memory[offset[11:2]][7:0] <= wdata[7:0];
            if (be[1]) memory[offset[11:2]][15:8] <= wdata[15:8];
            if (be[2]) memory[offset[11:2]][23:16] <= wdata[23:16];
            if (be[3]) memory[offset[11:2]][31:24] <= wdata[31:24];
        end
    end

    assign rdata = sel ? memory[offset[11:2]] : 32'd0;
endmodule
