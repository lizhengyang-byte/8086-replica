module tb_biu_m7_physical_8086;
  logic clk=0,reset_n=0,enable=0,hold=0,lock=0,flush=0;
  logic [15:0] redirect_ip=0,cs=16'h4000;
  logic interrupt_enable=1;
  logic data_valid=0,data_ready;
  logic [19:0] data_address=0;
  logic data_write=0,data_is_io=0;
  logic [1:0] data_segment_status=2'b11;
  logic data_word=0;
  logic [7:0] data_wdata_low=0,data_wdata_high=0;
  logic data_response_valid;
  logic [7:0] data_rdata_low,data_rdata_high;
  logic eu_pop=0;
  logic [7:0] eu_data;
  logic eu_empty,eu_full;
  logic [2:0] queue_count;
  logic [15:0] fetch_ip;
  logic [3:0] fetch_epoch;
  logic fetch_inflight,protocol_error;
  logic ale,bhe_n;
  tri [15:0] ad;
  logic a16_s3,a17_s4,a18_s5,a19_s6;
  logic m_io_n,dt_r_n,den_n,rd_n,wr_n;
  logic ready=1,bus_busy;
  logic [19:0] latched_address=0;
  logic [7:0] memory[0:65535];
  logic [15:0] memory_bus_data;
  integer i,timeout;
  always #5 clk=~clk;

  always_comb begin
    if(latched_address[0])
      memory_bus_data={memory[latched_address[15:0]],memory[latched_address[15:0]-16'd1]};
    else
      memory_bus_data={memory[latched_address[15:0]+16'd1],memory[latched_address[15:0]]};
  end
  assign ad=(!rd_n && !den_n) ? memory_bus_data : 16'hzzzz;

  always @(posedge clk) begin
    if(ale)
      latched_address<={a19_s6,a18_s5,a17_s4,a16_s3,ad};
    if(!wr_n && !den_n && !ale) begin
      if(latched_address[0])
        memory[latched_address[15:0]]<=ad[15:8];
      else begin
        memory[latched_address[15:0]]<=ad[7:0];
        if(!bhe_n)
          memory[latched_address[15:0]+16'd1]<=ad[15:8];
      end
    end
  end

  biu_m7_physical_8086 dut(.*);
  task automatic tick; @(posedge clk); #1; endtask
  task automatic wait_queue(input logic [2:0] wanted);
    begin
      timeout=0;
      while(queue_count<wanted && timeout<100) begin @(negedge clk); timeout=timeout+1; end
      if(queue_count<wanted) $fatal(1,"queue failed to reach count %0d",wanted);
    end
  endtask

  initial begin
    #5000 $fatal(1,"M7 physical BIU watchdog expired: q=%0d fetch_ip=%h inflight=%b busy=%b data_valid=%b data_ready=%b",queue_count,fetch_ip,fetch_inflight,bus_busy,data_valid,data_ready);
  end

  initial begin
    memory[16'h0000]=0; memory[16'h0001]=0; memory[16'h0002]=0;
    memory[16'h0003]=0; memory[16'h0004]=0; memory[16'h0005]=0;
    memory[16'h0081]=0; memory[16'h0100]=0; memory[16'h0101]=0;
    memory[16'h1234]=0;
    memory[16'h0000]=8'hb8; memory[16'h0001]=8'h34;
    memory[16'h0002]=8'h40; memory[16'h0003]=8'hf4;
    memory[16'h0004]=8'h90; memory[16'h0005]=8'h90;
    memory[16'h0081]=8'h90;
    memory[16'h0100]=8'h78; memory[16'h0101]=8'h56;
    repeat(2) tick(); reset_n=1; enable=1;

    // BIU performs an actual 16-bit memory fetch through ALE/AD/BHE#/RD#.
    wait_queue(2);
    $display("M7 physical: first word prefetched");
    if(eu_data!==8'hb8) $fatal(1,"first prefetched opcode incorrect %h",eu_data);
    if(!bus_busy) $fatal(1,"physical bus adapter was not active during prefetch");

    // EU data request arrives while BIU is ready to continue prefetching.
    // It must win the next bus grant and return the requested memory word.
    data_address=20'h40100; data_write=0; data_word=1;
    data_is_io=0; data_segment_status=2'b11; data_valid=1;
    timeout=0;
    while(!data_ready && timeout<20) begin @(negedge clk); timeout=timeout+1; end
    if(!data_ready) $fatal(1,"EU data request never received bus grant");
    @(posedge clk); #1; data_valid=0;
    timeout=0;
    while(!data_response_valid && timeout<30) begin @(negedge clk); timeout=timeout+1; end
    if(!data_response_valid) $fatal(1,"EU data response timed out");
    $display("M7 physical: EU data word completed");
    if(data_rdata_low!==8'h78 || data_rdata_high!==8'h56)
      $fatal(1,"EU data word read failed %h:%h",data_rdata_high,data_rdata_low);
    tick();

    // Once the data transaction retires, BIU resumes sequential prefetch.
    wait_queue(4);
    $display("M7 physical: sequential prefetch resumed");
    if(protocol_error) $fatal(1,"BIU protocol error during physical bus run");
    if(eu_data!==8'hb8) $fatal(1,"EU FIFO head changed before consumption");
    eu_pop=1; tick(); eu_pop=0;
    if(eu_data!==8'h34) $fatal(1,"EU FIFO did not return second byte");
    eu_pop=1; tick(); eu_pop=0;
    if(eu_data!==8'h40) $fatal(1,"EU FIFO did not return third byte");

    // A taken branch flushes the sequential stream and restarts at odd IP.
    flush=1; redirect_ip=16'h0081; tick(); flush=0;
    if(queue_count!==0 || !eu_empty || fetch_ip!==16'h0081)
      $fatal(1,"branch flush did not invalidate EU queue");
    wait_queue(1);
    $display("M7 physical: odd redirect byte fetched");
    if(eu_data!==8'h90 || fetch_ip!==16'h0082)
      $fatal(1,"odd-address physical prefetch failed data=%h ip=%h",eu_data,fetch_ip);
    if(protocol_error) $fatal(1,"physical M7 BIU latched protocol error");
    $display("PASS: M7 BIU physical bus, word prefetch, EU data priority and redirect");
    $finish;
  end
endmodule
