module tb_biu_bus_arbiter_8086;
  logic clk=0,reset_n=0,hold=0,lock=0;
  logic data_valid=0,data_ready;
  logic [19:0] data_address=0;
  logic data_write=0,data_is_io=0,data_word=0;
  logic [1:0] data_segment_status=2'b11;
  logic [7:0] data_wdata_low=0,data_wdata_high=0;
  logic fetch_valid=0,fetch_ready;
  logic [19:0] fetch_address=0;
  logic fetch_word=0;
  logic bus_valid,bus_ready=0;
  logic [19:0] bus_address;
  logic bus_write,bus_is_io,bus_word;
  logic [1:0] bus_segment_status;
  logic [7:0] bus_wdata_low,bus_wdata_high;
  logic bus_response_valid=0;
  logic [7:0] bus_rdata_low=0,bus_rdata_high=0;
  logic data_response_valid,fetch_response_valid;
  logic [7:0] data_rdata_low,data_rdata_high,fetch_rdata_low,fetch_rdata_high;
  logic transaction_inflight,inflight_is_fetch;
  always #5 clk=~clk;
  biu_bus_arbiter_8086 dut(.*);
  task automatic tick; @(posedge clk); #1; endtask
  initial begin
    repeat(2) tick(); reset_n=1;

    // If both requesters are waiting, EU data wins.
    data_valid=1; data_address=20'h12340; data_write=1; data_word=1;
    data_wdata_low=8'h34; data_wdata_high=8'h12;
    fetch_valid=1; fetch_address=20'h20000; fetch_word=1;
    bus_ready=1; #1;
    if(!bus_valid || bus_address!==20'h12340 || !bus_write || !bus_word ||
       !data_ready || fetch_ready)
      $fatal(1,"data request did not win arbitration");
    tick(); bus_ready=0; data_valid=0;
    if(!transaction_inflight || inflight_is_fetch)
      $fatal(1,"data grant owner was not retained");

    // A fetch cannot steal the bus until the data response is returned.
    #1;
    if(bus_valid || fetch_ready) $fatal(1,"second transaction issued while busy");
    bus_rdata_low=8'h55; bus_rdata_high=8'haa; bus_response_valid=1; #1;
    if(!data_response_valid || fetch_response_valid ||
       data_rdata_low!==8'h55 || data_rdata_high!==8'haa)
      $fatal(1,"data response was routed to the wrong owner");
    tick(); bus_response_valid=0;
    if(transaction_inflight) $fatal(1,"data response did not release bus");

    // With no data request, instruction fetch is granted.
    bus_ready=1; #1;
    if(!bus_valid || bus_address!==20'h20000 || !bus_word || !fetch_ready)
      $fatal(1,"prefetch request was not granted when bus became idle");
    tick(); bus_ready=0;
    if(!transaction_inflight || !inflight_is_fetch)
      $fatal(1,"fetch grant owner was not retained");
    bus_rdata_low=8'hb8; bus_rdata_high=8'h34; bus_response_valid=1; #1;
    if(!fetch_response_valid || data_response_valid ||
       fetch_rdata_low!==8'hb8 || fetch_rdata_high!==8'h34)
      $fatal(1,"fetch response was routed to the wrong owner");
    tick(); bus_response_valid=0;

    // HOLD blocks speculative fetches, but a pending EU data cycle must
    // finish before the core can acknowledge HOLD and assert HLDA.
    hold=1; data_valid=1; fetch_valid=1; bus_ready=1; #1;
    if(!bus_valid || !data_ready || fetch_ready || bus_address!==data_address)
      $fatal(1,"HOLD blocked the pending EU data transaction or granted fetch");
    tick(); bus_ready=0; data_valid=0;
    if(!transaction_inflight || inflight_is_fetch)
      $fatal(1,"HOLD data-cycle ownership was not retained");
    bus_rdata_low=8'hc3; bus_response_valid=1; #1;
    if(!data_response_valid) $fatal(1,"HOLD data completion was lost");
    tick(); bus_response_valid=0;
    #1;
    if(bus_valid || fetch_ready)
      $fatal(1,"HOLD allowed speculative prefetch after data completion");
    hold=0;

    // LOCK suppresses speculative prefetch but never blocks the EU data owner.
    bus_ready=1; lock=1; #1;
    if(bus_valid || fetch_ready)
      $fatal(1,"LOCK did not suppress speculative prefetch");
    data_valid=1; #1;
    if(!bus_valid || !data_ready || bus_address!==data_address)
      $fatal(1,"LOCK incorrectly blocked an EU data transaction");
    $display("PASS: BIU bus arbiter data priority, HOLD and LOCK");
    $finish;
  end
endmodule
