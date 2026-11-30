`timescale 1ns/1ps
module uart_tb;
reg clk=0;
reg rst=1;
reg sel=0;
reg [11:0] offset=0;
reg we=0;
reg re=0;
reg [31:0] wdata=0;
reg [3:0] be=4'b1111;
reg ext_rx=1;
reg loopback_mode=1;
wire tx;
wire rxtx;
wire [31:0] rdata;
wire irq_event;
integer checks=0;
integer errors=0;
integer i=0;
integer seed=32'h13579BDF;
integer random_byte=0;
integer framing_irq_seen=0;
integer parity_irq_seen=0;

always #5 clk=~clk;
assign rxtx = loopback_mode ? tx : ext_rx;

uart_bus dut(.clk(clk),.rst(rst),.sel(sel),.offset(offset),.we(we),.re(re),.wdata(wdata),.be(be),.rx(rxtx),.tx(tx),.rdata(rdata),.irq_event(irq_event));

always @(negedge clk) begin
if(!rst && dut.rx_framing_error && irq_event) framing_irq_seen=1;
if(!rst && dut.rx_parity_error && irq_event) parity_irq_seen=1;
end

task write_reg;
input [11:0] addr;
input [31:0] value;
begin
@(negedge clk);
sel=1; re=0; we=1; offset=addr; wdata=value;
@(negedge clk);
we=0;
end
endtask

task read_reg;
input [11:0] addr;
begin
@(negedge clk);
sel=1; we=0; re=1; offset=addr;
#1;
@(negedge clk);
re=0;
end
endtask

task wait_ready;
begin
i=0;
while(i<1000) begin
@(negedge clk);
sel=1; re=0; we=0; offset=12'h004;
#1;
if(rdata[2]) i=1000;
else if(dut.rx_ready_latched) i=1000;
else i=i+1;
end
end
endtask

task send_external_byte;
input [7:0] value;
integer bit_index;
begin
@(negedge clk);
ext_rx=0;
repeat(4) @(negedge clk);
for(bit_index=0; bit_index<8; bit_index=bit_index+1) begin
ext_rx=value[bit_index];
repeat(4) @(negedge clk);
end
ext_rx=1;
repeat(4) @(negedge clk);
end
endtask

task send_external_parity_byte;
input [7:0] value;
input [1:0] mode;
input corrupt_parity;
integer bit_index;
reg parity_bit;
begin
parity_bit = mode == 2'b01 ? ^value : ~(^value);
if(corrupt_parity) parity_bit = ~parity_bit;
@(negedge clk);
ext_rx=0;
repeat(4) @(negedge clk);
for(bit_index=0; bit_index<8; bit_index=bit_index+1) begin
ext_rx=value[bit_index];
repeat(4) @(negedge clk);
end
ext_rx=parity_bit;
repeat(4) @(negedge clk);
ext_rx=1;
repeat(4) @(negedge clk);
end
endtask

task send_bad_stop;
input [7:0] value;
integer bit_index;
begin
@(negedge clk);
ext_rx=0;
repeat(4) @(negedge clk);
for(bit_index=0; bit_index<8; bit_index=bit_index+1) begin
ext_rx=value[bit_index];
repeat(4) @(negedge clk);
end
ext_rx=0;
repeat(4) @(negedge clk);
ext_rx=1;
repeat(4) @(negedge clk);
end
endtask

initial begin
$dumpfile("simulation/waves/uart_tb.vcd");
$dumpvars(0, uart_tb);
$display("========== UART TEST ==========");
repeat(3) @(negedge clk);
rst=0;

read_reg(12'h00C);
checks=checks+1;
if(rdata[1:0]==2'b00) $display("PASS: UART parity mode resets to none");
else begin errors=errors+1; $display("FAIL: UART parity mode reset value=%02h",rdata[1:0]); end

write_reg(12'h008,32'd4);
read_reg(12'h008);
checks=checks+1;
if(rdata==4) $display("PASS: UART baud divider register");
else begin errors=errors+1; $display("FAIL: UART baud divider register, got %0d",rdata); end

loopback_mode=1;
write_reg(12'h000,32'h00000041);
wait_ready();
@(negedge clk);
sel=1; re=1; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[2]) $display("PASS: UART loopback reception ready");
else begin errors=errors+1; $display("FAIL: UART loopback receive-ready not set, status=%08h",rdata); end
@(negedge clk);
re=0;
read_reg(12'h004);
checks=checks+1;
if(!rdata[2]) $display("PASS: UART receive-ready clears after status read");
else begin errors=errors+1; $display("FAIL: UART receive-ready remained set, status=%08h",rdata); end
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h41) $display("PASS: UART loopback received ASCII A");
else begin errors=errors+1; $display("FAIL: UART loopback expected 41 got %02h",rdata[7:0]); end

write_reg(12'h000,32'h00000042);
wait_ready();
@(negedge clk);
sel=1; re=1; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[2]) $display("PASS: UART first consecutive status read sees ready");
else begin errors=errors+1; $display("FAIL: UART first status read missed ready"); end
@(negedge clk);
re=0;

write_reg(12'h000,32'h00000043);
wait_ready();
@(negedge clk);
sel=1; re=1; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[2]) $display("PASS: UART same-register consecutive read sees new ready");
else begin errors=errors+1; $display("FAIL: UART consecutive same-register ready failed"); end
@(negedge clk);
re=0;

loopback_mode=0;
ext_rx=1;
send_external_byte(8'h00);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h00) $display("PASS: UART external received 00");
else begin errors=errors+1; $display("FAIL: UART external expected 00 got %02h",rdata[7:0]); end
read_reg(12'h004);

send_external_byte(8'hFF);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'hFF) $display("PASS: UART external received FF");
else begin errors=errors+1; $display("FAIL: UART external expected FF got %02h",rdata[7:0]); end
read_reg(12'h004);

send_external_byte(8'h55);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h55) $display("PASS: UART external received 55");
else begin errors=errors+1; $display("FAIL: UART external expected 55 got %02h",rdata[7:0]); end
read_reg(12'h004);

send_external_byte(8'hAA);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'hAA) $display("PASS: UART external received AA");
else begin errors=errors+1; $display("FAIL: UART external expected AA got %02h",rdata[7:0]); end
read_reg(12'h004);

send_external_byte(8'h41);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h41) $display("PASS: UART external received 41");
else begin errors=errors+1; $display("FAIL: UART external expected 41 got %02h",rdata[7:0]); end
read_reg(12'h004);

for(i=0;i<8;i=i+1) begin
seed=(seed*1103515245+12345);
random_byte=seed[7:0];
send_external_byte(random_byte[7:0]);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==random_byte[7:0]) $display("PASS: UART deterministic random byte %02h",random_byte[7:0]);
else begin errors=errors+1; $display("FAIL: UART deterministic random expected %02h got %02h",random_byte[7:0],rdata[7:0]); end
read_reg(12'h004);
end

framing_irq_seen=0;
send_bad_stop(8'h69);
repeat(300) @(negedge clk);
checks=checks+1;
if(framing_irq_seen) $display("PASS: UART framing-error pulse asserts interrupt event");
else begin errors=errors+1; $display("FAIL: UART framing-error pulse did not assert interrupt event"); end
@(negedge clk);
sel=1; re=1; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[3] && !rdata[2] && !rdata[4]) $display("PASS: UART bad stop sets framing error without ready or parity error");
else begin errors=errors+1; $display("FAIL: UART bad-stop status=%08h",rdata); end
@(negedge clk);
re=0;
read_reg(12'h004);
checks=checks+1;
if(!rdata[3]) $display("PASS: UART framing error clears after status read");
else begin errors=errors+1; $display("FAIL: UART framing error remained set"); end

ext_rx=1;
@(negedge clk); ext_rx=0; #15; ext_rx=1;
repeat(100) @(negedge clk);
read_reg(12'h004);
checks=checks+1;
if(!rdata[2] && !rdata[3]) $display("PASS: UART short glitch generates no ready or framing error");
else begin errors=errors+1; $display("FAIL: UART glitch status=%08h",rdata); end

send_external_byte(8'h5A);
repeat(2) @(negedge clk);
@(negedge clk); ext_rx=0;
repeat(2) @(negedge clk); ext_rx=1;
repeat(300) @(negedge clk);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h5A) $display("PASS: UART start while busy preserves current byte");
else begin errors=errors+1; $display("FAIL: UART start while busy corrupts byte, got %02h",rdata[7:0]); end
read_reg(12'h004);

loopback_mode=1;
write_reg(12'h00C,32'h00000001);
write_reg(12'h000,32'h00000053);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h53) $display("PASS: UART even parity loopback received 53");
else begin errors=errors+1; $display("FAIL: UART even parity loopback expected 53 got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART even parity frame has no parity or framing error");
else begin errors=errors+1; $display("FAIL: UART even parity status=%08h",rdata); end

write_reg(12'h00C,32'h00000002);
write_reg(12'h000,32'h000000A6);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'hA6) $display("PASS: UART odd parity loopback received A6");
else begin errors=errors+1; $display("FAIL: UART odd parity loopback expected A6 got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART odd parity frame has no parity or framing error");
else begin errors=errors+1; $display("FAIL: UART odd parity status=%08h",rdata); end

loopback_mode=0;
write_reg(12'h00C,32'h00000001);
send_external_parity_byte(8'h96,2'b01,1'b0);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h96) $display("PASS: UART external even parity received 96");
else begin errors=errors+1; $display("FAIL: UART external even parity expected 96 got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART external even parity accepted");
else begin errors=errors+1; $display("FAIL: UART external even parity status=%08h",rdata); end

write_reg(12'h00C,32'h00000002);
send_external_parity_byte(8'h69,2'b10,1'b0);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h69) $display("PASS: UART external odd parity received 69");
else begin errors=errors+1; $display("FAIL: UART external odd parity expected 69 got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART external odd parity accepted");
else begin errors=errors+1; $display("FAIL: UART external odd parity status=%08h",rdata); end

write_reg(12'h00C,32'h00000001);
parity_irq_seen=0;
send_external_parity_byte(8'hC3,2'b01,1'b1);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'hC3) $display("PASS: UART delivers byte with incorrect parity");
else begin errors=errors+1; $display("FAIL: UART incorrect parity expected C3 got %02h",rdata[7:0]); end
checks=checks+1;
if(parity_irq_seen) $display("PASS: UART parity-error pulse asserts interrupt event");
else begin errors=errors+1; $display("FAIL: UART parity-error pulse did not assert interrupt event"); end
@(negedge clk);
sel=1; re=0; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[4] && !rdata[3]) $display("PASS: UART parity error is independent of framing error");
else begin errors=errors+1; $display("FAIL: UART incorrect parity status=%08h",rdata); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4]) $display("PASS: UART parity error clears after status read");
else begin errors=errors+1; $display("FAIL: UART parity error remained set after status read"); end

send_external_parity_byte(8'h3C,2'b01,1'b0);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h3C) $display("PASS: UART recovers after parity error");
else begin errors=errors+1; $display("FAIL: UART recovery expected 3C got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART recovery frame has no sticky errors");
else begin errors=errors+1; $display("FAIL: UART recovery status=%08h",rdata); end

loopback_mode=1;
write_reg(12'h00C,32'h00000001);
write_reg(12'h000,32'h00000096);
@(negedge tx);
repeat(6) @(negedge clk);
write_reg(12'h00C,32'h00000002);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h96) $display("PASS: UART frame retains parity configuration captured at start");
else begin errors=errors+1; $display("FAIL: UART captured-configuration frame expected 96 got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART mid-frame configuration change does not corrupt frame");
else begin errors=errors+1; $display("FAIL: UART mid-frame configuration status=%08h",rdata); end

write_reg(12'h000,32'h00000069);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h69) $display("PASS: UART next frame uses updated odd parity configuration");
else begin errors=errors+1; $display("FAIL: UART updated-configuration frame expected 69 got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART updated odd parity frame accepted");
else begin errors=errors+1; $display("FAIL: UART updated odd parity status=%08h",rdata); end

loopback_mode=0;
write_reg(12'h00C,32'h00000003);
send_external_byte(8'h5A);
wait_ready();
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h5A) $display("PASS: UART reserved parity mode behaves as no parity");
else begin errors=errors+1; $display("FAIL: UART reserved mode expected 5A got %02h",rdata[7:0]); end
read_reg(12'h004);
checks=checks+1;
if(!rdata[4] && !rdata[3]) $display("PASS: UART reserved mode generates no parity error");
else begin errors=errors+1; $display("FAIL: UART reserved-mode status=%08h",rdata); end

$display("UART CHECKS: %0d  ERRORS: %0d",checks,errors);
if(errors==0) $display("UART TEST: ALL PASSED");
else $display("UART TEST: FAILED");
$finish;
end
endmodule
