`timescale 1ns/1ps
module rv32i_regfile_tb;
    reg clk = 0;
    reg rst = 1;
    reg we = 0;
    reg [4:0] rs1_addr = 0;
    reg [4:0] rs2_addr = 0;
    reg [4:0] rd_addr = 0;
    reg [31:0] rd_data = 0;
    wire [31:0] rs1_data;
    wire [31:0] rs2_data;
    integer checks = 0;
    integer errors = 0;

    always #5 clk = ~clk;

    rv32i_regfile dut (
        .clk(clk),
        .rst(rst),
        .we(we),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr(rd_addr),
        .rd_data(rd_data),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data)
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

    initial begin
        rs1_addr = 5'd5;
        rs2_addr = 5'd31;
        #1;
        check(rs1_data === 32'd0, "reset clears register x5");
        check(rs2_data === 32'd0, "reset clears register x31");

        @(negedge clk);
        rst = 0;
        rd_addr = 5'd5;
        rd_data = 32'h12345678;
        we = 1;
        #1;
        check(rs1_data === 32'd0, "write is synchronous");
        @(posedge clk);
        #1;
        check(rs1_data === 32'h12345678, "x5 updates on rising edge");

        @(negedge clk);
        we = 0;
        rs1_addr = 5'd0;
        rs2_addr = 5'd5;
        #1;
        check(rs1_data === 32'd0, "x0 reads zero on port 1");
        check(rs2_data === 32'h12345678, "port 2 reads x5 asynchronously");

        @(negedge clk);
        rd_addr = 5'd31;
        rd_data = 32'hFEDCBA98;
        we = 1;
        @(posedge clk);
        #1;
        check(rs2_data === 32'h12345678, "x5 retains value after another write");
        rs1_addr = 5'd31;
        #1;
        check(rs1_data === 32'hFEDCBA98, "x31 write is visible asynchronously");

        @(negedge clk);
        rd_addr = 5'd0;
        rd_data = 32'hFFFFFFFF;
        @(posedge clk);
        #1;
        rs1_addr = 5'd0;
        rs2_addr = 5'd0;
        #1;
        check(rs1_data === 32'd0, "write to x0 is ignored on port 1");
        check(rs2_data === 32'd0, "write to x0 is ignored on port 2");

        #1 rst = 1;
        #1;
        rs1_addr = 5'd5;
        rs2_addr = 5'd31;
        #1;
        check(rs1_data === 32'd0, "asynchronous reset clears x5");
        check(rs2_data === 32'd0, "asynchronous reset clears x31");

        $display("REGFILE CHECKS: %0d  ERRORS: %0d", checks, errors);
        if (errors == 0)
            $display("REGFILE TEST: ALL PASSED");
        else
            $display("REGFILE TEST: FAILED");
        $finish;
    end
endmodule
