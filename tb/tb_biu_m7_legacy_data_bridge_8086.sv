`timescale 1ns/1ps
module tb_biu_m7_legacy_data_bridge_8086;
  logic clk=0, reset_n=0;
  always #5 clk=~clk;

  logic mem_req=0, mem_we=0;
  logic [19:0] mem_addr=0;
  logic [1:0] mem_segment=2'b11;
  logic [7:0] mem_wdata=0, mem_rdata;
  logic mem_ready;
  logic io_req=0, io_we=0;
  logic [15:0] io_addr=0;
  logic [7:0] io_wdata=0, io_rdata;
  logic io_ready;
  logic data_valid, data_ready=0;
  logic [19:0] data_address;
  logic data_write, data_is_io;
  logic [1:0] data_segment_status;
  logic data_word;
  logic [7:0] data_wdata_low, data_wdata_high;
  logic data_response_valid=0;
  logic [7:0] data_rdata_low=0, data_rdata_high=0;
  logic busy, protocol_error;
  integer accepted=0;

  biu_m7_legacy_data_bridge_8086 dut(.*);

  task automatic tick;
    begin @(posedge clk); #1; end
  endtask

  initial begin
    repeat(2) tick();
    reset_n=1;
    tick();

    // Memory write: request must be accepted once and held off until response.
    mem_req=1; mem_we=1; mem_addr=20'h12345;
    mem_segment=2'b01; mem_wdata=8'hA6;
    #1;
    if (!data_valid || data_is_io || !data_write ||
        data_address!==20'h12345 || data_wdata_low!==8'hA6 ||
        data_segment_status!==2'b01 || data_word)
      $fatal(1,"memory request mapping failed");
    data_ready=1; tick(); data_ready=0;
    accepted=accepted+1;
    if (!busy || data_valid) $fatal(1,"request was reissued while awaiting response");
    repeat(3) begin
      tick();
      if (data_valid || mem_ready) $fatal(1,"unexpected duplicate request/completion");
    end
    data_rdata_low=8'h5C; data_response_valid=1;
    #1;
    if (!mem_ready || io_ready || mem_rdata!==8'h5C)
      $fatal(1,"memory completion mapping failed");
    tick(); data_response_valid=0; mem_req=0; mem_we=0;
    if (busy) $fatal(1,"bridge did not return idle after completion");

    // I/O read: address is zero-extended and ownership is returned to I/O.
    io_req=1; io_we=0; io_addr=16'h03F8;
    #1;
    if (!data_valid || !data_is_io || data_write ||
        data_address!==20'h003F8 || data_segment_status!==2'b11)
      $fatal(1,"I/O request mapping failed");
    data_ready=1; tick(); data_ready=0;
    if (!busy || data_valid) $fatal(1,"I/O request duplicated");
    data_rdata_low=8'h7E; data_response_valid=1;
    #1;
    if (!io_ready || mem_ready || io_rdata!==8'h7E)
      $fatal(1,"I/O completion mapping failed");
    tick(); data_response_valid=0; io_req=0;
    if (busy || protocol_error) $fatal(1,"bridge final state/protocol error");

    // A pending core byte request remains eligible for BIU acceptance.
    // HOLD suppression is applied to speculative fetch grants in the arbiter;
    // the EU must finish its current data cycle before HLDA is acknowledged.
    mem_req=1; mem_addr=20'h00020; mem_we=0;
    #1;
    if (!data_valid || data_address!==20'h00020)
      $fatal(1,"pending memory request was not presented");
    data_ready=1; tick(); data_ready=0;
    if (!busy || data_valid) $fatal(1,"memory request was not accepted exactly once");
    data_rdata_low=8'hC3; data_response_valid=1; #1;
    if (!mem_ready || mem_rdata!==8'hC3) $fatal(1,"memory read completion failed");
    tick(); data_response_valid=0; mem_req=0;
    if (busy || protocol_error) $fatal(1,"final bridge cleanup failed");

    $display("PASS: M7 legacy byte data bridge");
    $finish;
  end

  initial begin
    #2000;
    $fatal(1,"watchdog timeout");
  end
endmodule
