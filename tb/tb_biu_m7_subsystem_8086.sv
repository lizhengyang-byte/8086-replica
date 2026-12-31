module tb_biu_m7_subsystem_8086;
  logic clk=0,reset_n=0,enable=0,hold=0,lock=0,flush=0;
  logic [15:0] redirect_ip=0,cs=16'h4000;
  logic data_valid=0,data_ready;
  logic [19:0] data_address=0;
  logic data_write=0,data_is_io=0,data_word=0;
  logic [1:0] data_segment_status=2'b11;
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
  logic bus_valid,bus_ready=0;
  logic [19:0] bus_address;
  logic bus_write,bus_is_io,bus_word;
  logic [1:0] bus_segment_status;
  logic [7:0] bus_wdata_low,bus_wdata_high;
  logic bus_response_valid=0;
  logic [7:0] bus_rdata_low=0,bus_rdata_high=0;
  logic bus_transaction_inflight;
  always #5 clk=~clk;
  biu_m7_subsystem_8086 dut(.*);
  task automatic tick; @(posedge clk); #1; endtask

  initial begin
    repeat(2) tick(); reset_n=1; enable=1;
    bus_ready=1; #1;
    if(!bus_valid || bus_write || !bus_word || bus_address!==20'h40000)
      $fatal(1,"BIU did not issue initial aligned instruction word");
    tick(); bus_ready=0;
    if(!bus_transaction_inflight || !fetch_inflight)
      $fatal(1,"initial prefetch ownership was not retained");

    // A data request arriving during an accepted prefetch must wait for its
    // response, then win the next arbitration opportunity.
    data_valid=1; data_address=20'h12340; data_write=1; data_word=1;
    data_wdata_low=8'h78; data_wdata_high=8'h56; #1;
    if(bus_valid || data_ready)
      $fatal(1,"data request preempted an active prefetch bus cycle");
    bus_rdata_low=8'hb8; bus_rdata_high=8'h34; bus_response_valid=1; #1;
    tick(); bus_response_valid=0;
    if(queue_count!==2 || eu_empty)
      $fatal(1,"prefetch response did not populate EU instruction queue");

    bus_ready=1; #1;
    if(!bus_valid || !bus_write || !bus_word ||
       bus_address!==20'h12340 || !data_ready)
      $fatal(1,"pending EU data request did not win after prefetch completion");
    tick();
    if(!bus_transaction_inflight) $fatal(1,"data transaction not marked active");
    bus_ready=0;
    bus_rdata_low=8'h9a; bus_rdata_high=8'hbc; bus_response_valid=1; #1;
    if(!data_response_valid || data_rdata_low!==8'h9a ||
       data_rdata_high!==8'hbc)
      $fatal(1,"data completion was not routed to EU");
    tick(); bus_response_valid=0; data_valid=0;

    // With data traffic complete, BIU resumes prefetching and EU consumes FIFO.
    bus_ready=1; #1;
    if(!bus_valid || bus_write || !bus_word || bus_address!==20'h40002)
      $fatal(1,"BIU did not resume sequential word prefetch");
    tick(); bus_ready=0;
    bus_rdata_low=8'h40; bus_rdata_high=8'hf4; bus_response_valid=1;
    tick(); bus_response_valid=0;
    if(queue_count!==4) $fatal(1,"second prefetch did not append two bytes");
    eu_pop=1; tick(); eu_pop=0;
    if(eu_data!==8'h34 || queue_count!==3)
      $fatal(1,"EU instruction byte stream ordering failed");

    // A control-flow redirect flushes the queue and restarts the BIU address.
    flush=1; redirect_ip=16'h0081; tick(); flush=0;
    if(queue_count!==0 || !eu_empty || fetch_ip!==16'h0081)
      $fatal(1,"branch redirect did not flush instruction stream");
    #1;
    if(!bus_valid || bus_address!==20'h40081 || bus_word)
      $fatal(1,"odd redirect did not generate a byte fetch");
    if(protocol_error) $fatal(1,"BIU protocol error latched");
    $display("PASS: integrated M7 BIU scheduler, EU FIFO and bus arbitration");
    $finish;
  end
endmodule
