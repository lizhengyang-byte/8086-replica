module tb_pin_bus_8086;
 logic clk=1'b0,reset_n=1'b0;
 logic request=1'b0,write_not_read=1'b0,io_not_memory=1'b0;
 logic word_transfer=1'b0;
 logic [19:0] address=20'h00000;
 logic [1:0] segment_status=2'b11;
 logic interrupt_enable=1'b1;
 logic [7:0] write_data=8'h00,write_data_hi=8'h00,read_data,read_data_hi;
 logic ready,busy,ale,bhe_n,a16_s3,a17_s4,a18_s5,a19_s6;
 logic m_io_n,dt_r_n,den_n,rd_n,wr_n,bus_ready=1'b0;
 wire [15:0] ad;
 logic bus_drive=1'b0;
 logic [15:0] bus_value=16'h0000;

 assign ad=bus_drive ? bus_value : 16'hzzzz;
 always #5 clk=~clk;

 pin_bus_8086 dut(.*);

 initial begin
  repeat(2) @(negedge clk);
  if(ad!==16'hzzzz || !rd_n || !wr_n || !den_n) $fatal(1,"reset bus state");
  reset_n=1'b1;

  // Odd-byte memory read: address on AD in T1, data on AD[15:8] in T3.
  @(negedge clk);
  request=1'b1; write_not_read=1'b0; io_not_memory=1'b0;
  segment_status=2'b11;
  address=20'h12345; write_data=8'h00;
  @(posedge clk); #1;
  if(!busy || !ale || ad!==16'h2345 || bhe_n || !m_io_n ||
     !a16_s3 || a17_s4 || a18_s5 || a19_s6 || dt_r_n || !den_n)
   $fatal(1,"read T1 address/control");
  @(posedge clk); #1;
  if(ale || rd_n || !wr_n || dt_r_n || !m_io_n) begin
   $display("read T2 ale=%b rd_n=%b wr_n=%b dt_r_n=%b m_io_n=%b state=%0d",
            ale,rd_n,wr_n,dt_r_n,m_io_n,dut.state);
   $fatal(1,"read T2 control");
  end
  if(!bhe_n) $fatal(1,"BHE#/S7 must be high after T1");
  if(!a16_s3 || !a17_s4 || !a18_s5 || a19_s6)
   $fatal(1,"read T2 DS segment status/IF");
  bus_drive=1'b1; bus_value=16'ha55a; bus_ready=1'b1;
  @(posedge clk); #1;
  if(!ready || read_data!==8'ha5 || rd_n || den_n || busy===1'b0) begin
   $display("read T3 ready=%b read_data=%h rd_n=%b den_n=%b busy=%b ad=%h",
            ready,read_data,rd_n,den_n,busy,ad);
   $fatal(1,"read T3 transfer");
  end
  @(posedge clk); #1;
  if(!busy || ale || !rd_n || !den_n) $fatal(1,"read T4 recovery");
  request=1'b0;
  bus_drive=1'b0; bus_ready=1'b0;
  @(posedge clk); #1;
  if(busy || ad!==16'hzzzz) $fatal(1,"read should return idle");

  // Even-byte I/O write with one wait state; upper address pins are zero.
  @(negedge clk);
  request=1'b1; write_not_read=1'b1; io_not_memory=1'b1;
  segment_status=2'b10;
  address=20'hf2344; write_data=8'h6d;
  @(posedge clk); #1;
  if(!ale || ad!==16'h2344 || !bhe_n || a16_s3 || a17_s4 || a18_s5 ||
     a19_s6 || m_io_n || !dt_r_n) $fatal(1,"write T1 address/control");
  @(posedge clk); #1;
  if(ad!==16'h006d || wr_n || !rd_n || den_n || !dt_r_n)
   $fatal(1,"write T2 data");
  if(!bhe_n) $fatal(1,"write T2 BHE#/S7 must carry S7 high");
  if(a16_s3 || a17_s4 || !a18_s5 || a19_s6)
   $fatal(1,"I/O cycle segment status/IF");
  @(posedge clk); #1;
  if(ready) $fatal(1,"write should wait in T3");
  @(posedge clk); #1;
  if(!busy || ad!==16'h006d || wr_n || den_n) $fatal(1,"write Tw");
  bus_ready=1'b1;
  #1;
  if(!ready || !busy || ad!==16'h006d) $fatal(1,"write ready");
  @(posedge clk); #1;
  if(ad!==16'h006d || !wr_n || !den_n) $fatal(1,"write T4 hold");
  request=1'b0;
  bus_ready=1'b0;
  @(posedge clk); #1;
  if(busy || ad!==16'hzzzz) $fatal(1,"write should return idle");

  // A prefetch may be superseded by a data request. The active bus cycle must
  // still reach T4; its data is discarded because ready remains deasserted.
  // The replacement request starts in T1 after that T4.
  @(negedge clk);
  request=1'b1; write_not_read=1'b0; io_not_memory=1'b0;
  segment_status=2'b00;
  address=20'h00200; write_data=8'h00;
  @(posedge clk); #1;
  @(posedge clk); #1;
  address=20'h00202;
  bus_value=16'h00c3; bus_drive=1'b1; bus_ready=1'b1;
  @(posedge clk); #1;
  if(ready || ale || rd_n || dut.saved_address!==20'h00200)
   $fatal(1,"superseded cycle did not complete T3");
  @(posedge clk); #1;
  if(ale || !rd_n || dut.saved_address!==20'h00200)
   $fatal(1,"superseded cycle did not reach T4");
  @(negedge clk);
  bus_drive=1'b0;
  @(posedge clk); #1;
  if(!busy || !ale || ad!==16'h0202 ||
     dut.saved_address!==20'h00202)
   $fatal(1,"replacement request did not start after T4");
  @(negedge clk);
  bus_drive=1'b1;
  @(posedge clk); #1;
  @(posedge clk); #1;
  if(!ready || read_data!==8'hc3) $fatal(1,"replacement request data");
  request=1'b0;
  bus_drive=1'b0;
  repeat(2) @(posedge clk);
  bus_ready=1'b0;

  // An aligned word read uses both byte lanes in one bus cycle.
  @(negedge clk);
  request=1'b1; write_not_read=1'b0; io_not_memory=1'b0;
  segment_status=2'b01;
  word_transfer=1'b1; address=20'h12468;
  @(posedge clk); #1;
  if(!ale || bhe_n || ad!==16'h2468) $fatal(1,"word read T1");
  @(posedge clk); #1;
  if(!a16_s3 || a17_s4 || !a18_s5 || a19_s6 || !bhe_n)
   $fatal(1,"word read T2 SS segment status/S7");
  bus_drive=1'b1; bus_value=16'hbeef; bus_ready=1'b1;
  @(posedge clk); #1;
  if(!ready || !bhe_n || read_data!==8'hef || read_data_hi!==8'hbe)
   $fatal(1,"word read transfer");
  request=1'b0;
  @(posedge clk); #1;
  bus_drive=1'b0; bus_ready=1'b0;
  @(posedge clk); #1;

  // An aligned word write drives both lanes and deasserts BHE#.
  @(negedge clk);
  request=1'b1; write_not_read=1'b1; io_not_memory=1'b0;
  segment_status=2'b11;
  word_transfer=1'b1; address=20'h02468;
  write_data=8'h34; write_data_hi=8'h12;
  @(posedge clk); #1;
  if(!ale || bhe_n || ad!==16'h2468) $fatal(1,"word write T1");
  @(posedge clk); #1;
  if(ad!==16'h1234 || wr_n || den_n || !bhe_n)
   $fatal(1,"word write data/S7");
  bus_ready=1'b1;
  @(posedge clk); #1;
  if(!ready || ad!==16'h1234) $fatal(1,"word write ready");
  @(posedge clk); #1;
  if(ad!==16'h1234 || !wr_n || !den_n) $fatal(1,"word write T4");
  request=1'b0; word_transfer=1'b0; bus_ready=1'b0;
  @(posedge clk); #1;
  if(busy || ad!==16'hzzzz) $fatal(1,"word write idle");

  // A distinct queued request begins in T1 immediately after the prior T4.
  @(negedge clk);
  request=1'b1; write_not_read=1'b0; io_not_memory=1'b0;
  segment_status=2'b11; word_transfer=1'b0;
  address=20'h01246; bus_value=16'h00a5; bus_ready=1'b1;
  @(posedge clk); #1;
  if(!ale || ad!==16'h1246) $fatal(1,"back-to-back first T1");
  @(posedge clk); #1;
  bus_drive=1'b1;
  @(posedge clk); #1;
  if(!ready || read_data!==8'ha5) $fatal(1,"back-to-back first data");
  @(posedge clk); #1;
  if(ale || !rd_n) $fatal(1,"back-to-back first T4");
  bus_drive=1'b0;
  address=20'h01248; bus_value=16'h005a;
  @(posedge clk); #1;
  if(!busy || !ale || ad!==16'h1248 ||
     dut.saved_address!==20'h01248)
   $fatal(1,"back-to-back second T1");
  @(posedge clk); #1;
  bus_drive=1'b1;
  @(posedge clk); #1;
  if(!ready || read_data!==8'h5a) $fatal(1,"back-to-back second data");
  request=1'b0;
  @(posedge clk); #1;
  bus_drive=1'b0; bus_ready=1'b0;
  @(posedge clk); #1;
  if(busy || ad!==16'hzzzz) $fatal(1,"back-to-back final idle");

  $display("PASS tb_pin_bus_8086");
  $finish;
 end
endmodule
