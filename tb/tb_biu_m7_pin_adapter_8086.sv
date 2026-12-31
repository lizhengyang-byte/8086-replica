module tb_biu_m7_pin_adapter_8086;
  logic clk=0,reset_n=0;
  logic request_valid=0,request_ready;
  logic [19:0] request_address=0;
  logic request_write=0,request_io=0,request_word=0;
  logic [1:0] request_segment_status=2'b10;
  logic interrupt_enable=1;
  logic [7:0] request_wdata_low=0,request_wdata_high=0;
  logic response_valid;
  logic [7:0] response_rdata_low,response_rdata_high;
  logic ready=1;
  logic ale,bhe_n;
  tri [15:0] ad;
  logic a16_s3,a17_s4,a18_s5,a19_s6;
  logic m_io_n,dt_r_n,den_n,rd_n,wr_n,busy;
  logic [19:0] latched_address=0;
  logic latched_bhe_n=1'b1;
  logic [7:0] memory[0:65535];
  logic [15:0] memory_bus_data;
  integer i,ale_count=0;
  always #5 clk=~clk;

  always_comb begin
    if(latched_address[0])
      memory_bus_data={memory[latched_address[15:0]],memory[latched_address[15:0]-16'd1]};
    else
      memory_bus_data={memory[latched_address[15:0]+16'd1],memory[latched_address[15:0]]};
  end
  assign ad=(!rd_n && !den_n) ? memory_bus_data : 16'hzzzz;

  always @(posedge clk) begin
    if(ale) begin
      latched_address<={a19_s6,a18_s5,a17_s4,a16_s3,ad};
      latched_bhe_n<=bhe_n;
      ale_count<=ale_count+1;
    end
    if(!wr_n && !den_n && !ale) begin
      if(latched_address[0])
        memory[latched_address[15:0]]<=ad[15:8];
      else begin
        memory[latched_address[15:0]]<=ad[7:0];
        if(!latched_bhe_n)
          memory[latched_address[15:0]+16'd1]<=ad[15:8];
      end
    end
  end

  biu_m7_pin_adapter_8086 dut(.*);

  task automatic tick; @(posedge clk); #1; endtask
  task automatic launch;
    begin
      #1;
      if(!request_ready) $fatal(1,"pin adapter not ready for new request");
      request_valid=1; tick(); request_valid=0;
    end
  endtask
  task automatic await_response;
    integer timeout;
    begin
      timeout=0;
      while(!response_valid && timeout<20) begin @(negedge clk); timeout=timeout+1; end
      if(!response_valid) $fatal(1,"physical bus transaction timed out");
      #1;
    end
  endtask

  initial begin
    memory[16'h0000]=0; memory[16'h0001]=0; memory[16'h0002]=0;
    memory[16'h0003]=0; memory[16'h0004]=0; memory[16'h0005]=0;
    memory[16'h0081]=0; memory[16'h0100]=0; memory[16'h0101]=0;
    memory[16'h1234]=0;
    memory[16'h0000]=8'hb8; memory[16'h0001]=8'h34;
    memory[16'h0002]=8'h12; memory[16'h0003]=8'h90;
    repeat(2) tick(); reset_n=1;

    // An aligned instruction word must arrive on both data-bus lanes.
    request_address=20'h40000; request_word=1; request_write=0; request_io=0;
    request_segment_status=2'b10; launch(); await_response();
    if(response_rdata_low!==8'hb8 || response_rdata_high!==8'h34)
      $fatal(1,"aligned word read lane mapping failed %h:%h",
             response_rdata_high,response_rdata_low);
    if(!busy || ale_count!==1) $fatal(1,"ALE/address phase not observed");
    tick(); tick();
    if(busy) $fatal(1,"pin adapter did not retire after T4");

    // Odd-address byte reads must select the high data lane.
    request_address=20'h40003; request_word=0; request_write=0;
    launch(); await_response();
    if(response_rdata_low!==8'h90)
      $fatal(1,"odd-address byte did not use D15-D8 lane: %h",response_rdata_low);
    tick(); tick();

    // Word writes drive both lanes and preserve little-endian byte order.
    request_address=20'h40004; request_word=1; request_write=1;
    request_wdata_low=8'hcd; request_wdata_high=8'hab;
    launch(); await_response();
    tick();
    if(memory[16'h0004]!==8'hcd || memory[16'h0005]!==8'hab)
      $fatal(1,"word write lane order failed %h %h",memory[4],memory[5]);
    tick();

    // I/O reads must use the same physical data lanes but assert M/IO# low.
    memory[16'h1234]=8'h5a;
    request_address=20'h01234; request_word=0; request_write=0; request_io=1;
    launch(); await_response();
    if(m_io_n!==1'b0 || response_rdata_low!==8'h5a)
      $fatal(1,"I/O read did not assert I/O cycle or return data: M/IO#=%b data=%h",
             m_io_n,response_rdata_low);
    tick(); tick();

    // I/O writes must retain I/O cycle classification through the write phase.
    request_address=20'h01234; request_word=0; request_write=1; request_io=1;
    request_wdata_low=8'ha5;
    launch(); await_response();
    if(m_io_n!==1'b0)
      $fatal(1,"I/O write failed to assert M/IO# low");
    tick();
    if(memory[16'h1234]!==8'ha5)
      $fatal(1,"I/O write data phase failed: %h",memory[16'h1234]);
    tick();

    $display("PASS: M7 BIU physical adapter memory word/odd-byte and I/O read/write");
    $finish;
  end
endmodule
