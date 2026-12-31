`timescale 1ns/1ps
module tb_biu_bus_interface_8086;
 logic clk=0,reset_n=0,start=0,is_io=0,is_write=0,ready=1;
 logic [19:0] address=0; logic [15:0] write_data=0,mem_drive=0;
 logic [1:0] bank_enable=2'b11; logic [3:0] status_s3_s6=4'h5;
 logic mem_drive_en=0;
 tri [15:0] ad;
 wire [3:0] a_hi_s; wire bhe_n,ale,rd_n,wr_n,m_io,dt_r,den_n,busy,done;
 wire [15:0] read_data; wire [2:0] phase;
 assign ad=mem_drive_en ? mem_drive : 16'hzzzz;
 always #5 clk=~clk;
 biu_bus_interface_8086 dut(.clk(clk),.reset_n(reset_n),.start(start),
  .address(address),.write_data(write_data),.is_io(is_io),.is_write(is_write),
  .bank_enable(bank_enable),.status_s3_s6(status_s3_s6),.ready(ready),.ad(ad),
  .a_hi_s(a_hi_s),.bhe_n(bhe_n),.ale(ale),.rd_n(rd_n),.wr_n(wr_n),
  .m_io(m_io),.dt_r(dt_r),.den_n(den_n),.read_data(read_data),
  .busy(busy),.done(done),.phase(phase));
 task tick; begin @(posedge clk); #1; end endtask
 initial begin
  tick(); reset_n=1; tick();
  address=20'hA1234; is_io=0; is_write=0; bank_enable=2'b11; ready=1; start=1;
  tick(); start=0;
  if(!ale || ad!==16'h1234 || a_hi_s!==4'hA) $fatal(1,"T1 address phase");
  tick();
  if(ale || rd_n || !wr_n || den_n || !m_io || dt_r) $fatal(1,"read T2 controls");
  ready=0; mem_drive_en=1; mem_drive=16'hBEEF; tick();
  if(phase!=3 || rd_n) $fatal(1,"T3 phase not entered");
  tick();
  if(phase!=4 || rd_n) $fatal(1,"wait state not entered");
  tick();
  if(phase!=4 || rd_n) $fatal(1,"wait state not held");
  ready=1; tick();
  if(read_data!==16'hBEEF) $fatal(1,"read sample");
  mem_drive_en=0; tick();
  if(!done || busy || !rd_n || !wr_n || !den_n) $fatal(1,"cycle completion");
  address=20'h00021; bank_enable=2'b10; is_io=1; is_write=1;
  write_data=16'hCAFE; start=1; tick(); start=0;
  if(!ale || bhe_n || ad[0]!==1'b1 || a_hi_s!==4'h0) $fatal(1,"odd upper byte address");
  tick();
  if(wr_n || !rd_n || den_n || !dt_r || m_io) $fatal(1,"write IO controls");
  if(ad!==16'hCAFE) $fatal(1,"write data drive");
  tick(); tick(); tick();
  if(!done || busy) $fatal(1,"write completion");
  $display("PASS: 8086 minimum-mode T1/T2/T3/Tw/T4 bus protocol");
  $finish;
 end
endmodule
