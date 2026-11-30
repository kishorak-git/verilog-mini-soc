`timescale 1ns/1ps
module spi_slave_model(
input rst,
input cs,
input sclk,
input mosi,
input cpol,
input cpha,
output reg miso,
output reg [7:0] rx_data,
output reg rx_done
);
reg [7:0] rx_shift;
reg [3:0] rx_count;
reg [3:0] tx_count;
reg [7:0] tx_data;
reg frame_active;
reg previous_sclk;
reg previous_cs;

always @(posedge sclk or negedge sclk or posedge cs or negedge cs or posedge rst) begin
if(rst) begin
rx_shift<=0;
rx_data<=0;
rx_count<=0;
rx_done<=0;
tx_count<=0;
miso<=1;
frame_active<=0;
previous_sclk<=0;
previous_cs<=1;
end
else begin
if(sclk !== previous_sclk) begin
previous_sclk<=sclk;
if(frame_active) begin
if(((sclk != cpol) ^ cpha) == 1'b1) begin
if(rx_count<8) begin
rx_shift<={rx_shift[6:0],mosi};
if(rx_count==7) begin
rx_data<={rx_shift[6:0],mosi};
rx_count<=8;
rx_done<=1;
end
else rx_count<=rx_count+1'b1;
end
end
else if(tx_count<8) begin
miso<=tx_data[7-tx_count];
tx_count<=tx_count+1'b1;
end
end
end
if(cs !== previous_cs) begin
previous_cs<=cs;
if(!cs) begin
frame_active<=1;
rx_shift<=0;
rx_count<=0;
rx_done<=0;
if(cpha) begin
tx_count<=0;
miso<=1;
end
else begin
tx_count<=1;
miso<=tx_data[7];
end
end
else begin
frame_active<=0;
tx_count<=0;
miso<=1;
end
end
end
end

initial begin
tx_data=8'h3C;
rx_data=0;
rx_done=0;
rx_shift=0;
rx_count=0;
tx_count=0;
miso=1;
frame_active=0;
previous_sclk=0;
previous_cs=1;
end
endmodule

module spi_tb;
reg clk=0;
reg rst=1;
reg sel=0;
reg [11:0] offset=0;
reg we=0;
reg re=0;
reg [31:0] wdata=0;
reg [3:0] be=4'b1111;
wire sclk;
wire cs;
wire mosi;
wire miso;
wire [31:0] rdata;
wire irq_event;
wire [7:0] slave_rx;
wire slave_done;
reg slave_cpol=0;
reg slave_cpha=0;
integer checks=0;
integer errors=0;
integer edge_count=0;
integer sample_count=0;
integer cs_fall_count=0;
integer cs_rise_count=0;
integer system_cycle_count=0;
integer last_sclk_cycle=0;
integer actual_interval=0;
integer expected_interval=0;
integer timing_mode=0;
integer timing_interval_count=0;
integer timing_interval_errors=0;
reg edge_monitor=0;
reg timing_monitor=0;
reg timing_edge_seen=0;

always #5 clk=~clk;
always @(posedge clk) system_cycle_count=system_cycle_count+1;

spi_bus dut(.clk(clk),.rst(rst),.sel(sel),.offset(offset),.we(we),.re(re),.wdata(wdata),.be(be),.miso(miso),.sclk(sclk),.cs(cs),.mosi(mosi),.rdata(rdata),.irq_event(irq_event));
spi_slave_model slave(.rst(rst),.cs(cs),.sclk(sclk),.mosi(mosi),.cpol(slave_cpol),.cpha(slave_cpha),.miso(miso),.rx_data(slave_rx),.rx_done(slave_done));

always @(posedge sclk or negedge sclk) begin
if(edge_monitor) begin
edge_count=edge_count+1;
if(((sclk != slave_cpol) ^ slave_cpha) == 1'b1)
sample_count=sample_count+1;
end
end

always @(posedge sclk or negedge sclk) begin
if(timing_monitor) begin
if(timing_edge_seen) begin
actual_interval=system_cycle_count-last_sclk_cycle;
timing_interval_count=timing_interval_count+1;
checks=checks+1;
if(actual_interval!=expected_interval) begin
timing_interval_errors=timing_interval_errors+1;
errors=errors+1;
$display("FAIL: SPI mode %0d divider %0d expected interval %0d system clocks actual interval %0d system clocks",timing_mode,expected_interval,expected_interval,actual_interval);
end
end
last_sclk_cycle=system_cycle_count;
timing_edge_seen=1;
end
end

always @(negedge cs) begin
if(edge_monitor) cs_fall_count=cs_fall_count+1;
end

always @(posedge cs) begin
if(edge_monitor) begin
cs_rise_count=cs_rise_count+1;
#1;
edge_monitor=0;
timing_monitor=0;
end
end

task write_reg;
input [11:0] addr;
input [31:0] value;
begin
@(negedge clk);
sel=1; we=1; offset=addr; wdata=value;
re=0;
@(negedge clk);
we=0;
end
endtask

task record_check;
input condition;
input [511:0] label_text;
begin
checks=checks+1;
if(condition) $display("PASS: %0s",label_text);
else begin errors=errors+1; $display("FAIL: %0s",label_text); end
end
endtask

task run_spi_mode;
input [1:0] mode;
input [15:0] divider_value;
input [7:0] tx_value;
reg [31:0] control_value;
integer timeout;
begin
slave_cpol=mode[1];
slave_cpha=mode[0];
control_value={29'd0,slave_cpha,slave_cpol,1'b0};
write_reg(12'h00C,divider_value);
write_reg(12'h008,control_value);
repeat(2) @(negedge clk);
#1;
record_check(sclk===slave_cpol,"selected CPOL is present while idle");
read_reg(12'h008);
record_check(rdata==control_value,"CONTROL CPOL/CPHA readback");

write_reg(12'h000,{24'd0,tx_value});
edge_count=0;
sample_count=0;
cs_fall_count=0;
cs_rise_count=0;
timing_mode=mode;
expected_interval=divider_value;
timing_interval_count=0;
timing_interval_errors=0;
timing_edge_seen=0;
edge_monitor=1;
timing_monitor=1;
write_reg(12'h008,control_value|32'd1);
repeat(2) @(negedge clk);
#1;
record_check(dut.busy===1'b1,"busy asserts during transfer");
timeout=0;
while(timeout<100 && !dut.done_latched) begin
@(negedge clk);
timeout=timeout+1;
end
#1;
edge_monitor=0;
record_check(timeout<100 && dut.done_latched,"transfer completes and done is set");
record_check(!dut.busy && cs && sclk===slave_cpol,"completion restores CS and CPOL idle");
record_check(edge_count==16 && sample_count==8,"exactly eight bits use sixteen SCLK edges");
record_check(cs_fall_count==1 && cs_rise_count==1,"CS frames exactly one transfer");
record_check(timing_interval_count==15 && timing_interval_errors==0,"every SCLK interval matches the configured divider");
record_check(slave_done && slave_rx==tx_value,"slave receives transmitted MSB-first byte");
read_reg(12'h000);
record_check(rdata[7:0]==8'h3C,"master receives known MISO byte");
@(negedge clk);
sel=1; re=0; we=0; offset=12'h004;
#1;
record_check(rdata[1] && !rdata[0],"STATUS reports done and not busy");
read_reg(12'h004);
record_check(!rdata[1] && !rdata[0],"STATUS read clears done");
end
endtask

task test_active_mode_change;
integer timeout;
begin
slave_cpol=0;
slave_cpha=0;
write_reg(12'h00C,32'd2);
write_reg(12'h008,32'd0);
repeat(2) @(negedge clk);
write_reg(12'h000,32'h000000A5);
edge_count=0;
sample_count=0;
cs_fall_count=0;
cs_rise_count=0;
timing_mode=0;
expected_interval=2;
timing_interval_count=0;
timing_interval_errors=0;
timing_edge_seen=0;
edge_monitor=1;
timing_monitor=1;
write_reg(12'h008,32'd1);
timeout=0;
while(timeout<100 && edge_count<4) begin
@(negedge clk);
timeout=timeout+1;
end
write_reg(12'h008,32'd6);
timeout=0;
while(timeout<100 && !dut.done_latched) begin
@(negedge clk);
timeout=timeout+1;
end
#1;
edge_monitor=0;
record_check(timeout<100 && dut.done_latched,"active-frame configuration change completes");
record_check(edge_count==16 && sample_count==8,"active frame retains its original edge mode");
record_check(cs_fall_count==1 && cs_rise_count==1 && cs,"active frame retains CS framing");
record_check(timing_interval_count==15 && timing_interval_errors==0,"captured-mode SCLK intervals match divider");
record_check(sclk===1'b1,"new CPOL is selected after the captured frame completes");
record_check(slave_done && slave_rx==8'hA5,"captured-mode frame transmits the complete byte");
read_reg(12'h000);
record_check(rdata[7:0]==8'h3C,"captured-mode frame receives the complete byte");
@(negedge clk);
sel=1; re=0; we=0; offset=12'h004;
#1;
record_check(rdata[1] && !rdata[0],"captured-mode transfer reports completion");
read_reg(12'h004);
record_check(!rdata[1],"captured-mode STATUS clears on read");
end
endtask

task read_reg;
input [11:0] addr;
begin
@(negedge clk);
sel=1; we=0; offset=addr;
re=1;
#1;
@(negedge clk);
re=0;
end
endtask

initial begin
$dumpfile("simulation/waves/spi_tb.vcd");
$dumpvars(0, spi_tb);
$display("========== SPI TEST ==========");
repeat(3) @(negedge clk);
rst=0;
read_reg(12'h008);
checks=checks+1;
if(rdata==0) $display("PASS: SPI CONTROL resets to Mode 0");
else begin errors=errors+1; $display("FAIL: SPI CONTROL reset value=%08h",rdata); end
write_reg(12'h00C,32'd2);
read_reg(12'h00C);
checks=checks+1;
if(rdata==2) $display("PASS: SPI divider register");
else begin errors=errors+1; $display("FAIL: SPI divider register, got %0d",rdata); end
write_reg(12'h000,32'h000000A5);
write_reg(12'h008,32'd1);
repeat(180) @(negedge clk);
read_reg(12'h00C);
@(negedge clk);
sel=1; re=1; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[1] && !rdata[0]) $display("PASS: SPI transfer completed");
else begin errors=errors+1; $display("FAIL: SPI status register %08h",rdata); end
@(negedge clk);
re=0;
read_reg(12'h004);
checks=checks+1;
if(!rdata[1] && !rdata[0]) $display("PASS: SPI done clears after status read");
else begin errors=errors+1; $display("FAIL: SPI status remained set after status read, status=%08h",rdata); end
write_reg(12'h000,32'h000000A5);
write_reg(12'h008,32'd1);
repeat(180) @(negedge clk);
@(negedge clk);
sel=1; re=1; we=0; offset=12'h004;
#1;
checks=checks+1;
if(rdata[1] && !rdata[0]) $display("PASS: SPI new transfer done asserted");
else begin errors=errors+1; $display("FAIL: SPI new transfer status=%08h",rdata); end
@(negedge clk);
re=0;
read_reg(12'h004);
checks=checks+1;
if(!rdata[1]) $display("PASS: SPI consecutive same-register status read clears done");
else begin errors=errors+1; $display("FAIL: SPI consecutive status read did not clear done"); end
read_reg(12'h000);
checks=checks+1;
if(rdata[7:0]==8'h3C) $display("PASS: SPI master received 3C");
else begin errors=errors+1; $display("FAIL: SPI master expected 3C got %02h",rdata[7:0]); end
checks=checks+1;
if(slave_done && slave_rx==8'hA5) $display("PASS: SPI slave received A5");
else begin errors=errors+1; $display("FAIL: SPI slave received %02h done=%b",slave_rx,slave_done); end

run_spi_mode(2'b00,16'd1,8'hA5);
run_spi_mode(2'b01,16'd1,8'h69);
run_spi_mode(2'b10,16'd2,8'h96);
test_active_mode_change();
run_spi_mode(2'b11,16'd2,8'h5A);

$display("SPI CHECKS: %0d  ERRORS: %0d",checks,errors);
if(errors==0) $display("SPI TEST: ALL PASSED");
else $display("SPI TEST: FAILED");
$finish;
end
endmodule
