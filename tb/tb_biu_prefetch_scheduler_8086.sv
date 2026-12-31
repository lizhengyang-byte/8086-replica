module tb_biu_prefetch_scheduler_8086;
  logic clk=0, reset_n=0;
  logic enable=0, data_request_active=0, hold=0, flush=0;
  logic [15:0] redirect_ip=0, cs=16'h1000;
  logic [2:0] queue_count=0;
  logic fetch_valid, fetch_ready=0, fetch_word, response_valid=0;
  logic [19:0] fetch_address;
  logic [7:0] response_low=0, response_high=0;
  logic queue_push;
  logic [1:0] queue_push_count;
  logic [7:0] queue_push_low, queue_push_high;
  logic [15:0] fetch_ip;
  logic [3:0] fetch_epoch;
  logic fetch_inflight;
  always #5 clk=~clk;
  biu_prefetch_scheduler_8086 #(.RESET_IP(16'h0000)) dut(.*);

  task automatic tick;
    @(posedge clk); #1;
  endtask
  task automatic accept_request(input logic expected_word,
                                input logic [19:0] expected_address);
    begin
      #1;
      if (!fetch_valid || fetch_word !== expected_word ||
          fetch_address !== expected_address)
        $fatal(1,"request mismatch valid=%b word=%b addr=%h expected=%b/%h",
               fetch_valid,fetch_word,fetch_address,expected_word,expected_address);
      fetch_ready=1; tick(); fetch_ready=0;
      if (!fetch_inflight) $fatal(1,"request was not marked inflight");
    end
  endtask

  initial begin
    repeat(2) tick(); reset_n=1; enable=1;
    accept_request(1'b1,20'h10000);
    if (fetch_ip!==16'h0002) $fatal(1,"word fetch IP increment failed");
    response_low=8'hb8; response_high=8'h34; response_valid=1; #1;
    if (!queue_push || queue_push_count!==2 ||
        queue_push_low!==8'hb8 || queue_push_high!==8'h34)
      $fatal(1,"word response was not emitted as low/high queue bytes");
    tick(); response_valid=0;
    if (fetch_inflight) $fatal(1,"word response did not retire");

    flush=1; redirect_ip=16'h0003; tick(); flush=0;
    accept_request(1'b0,20'h10003);
    response_low=8'h90; response_high=0; response_valid=1; #1;
    if (!queue_push || queue_push_count!==1 || queue_push_low!==8'h90)
      $fatal(1,"odd-address byte response failed");
    tick(); response_valid=0;

    flush=1; redirect_ip=16'h0010; tick(); flush=0;
    queue_count=4;
    accept_request(1'b1,20'h10010);
    response_low=8'h11; response_high=8'h22; response_valid=1;
    tick(); response_valid=0;

    flush=1; redirect_ip=16'h0020; tick(); flush=0;
    queue_count=5; #1;
    if (!fetch_valid || fetch_word)
      $fatal(1,"scheduler over-allocated a word with one free slot");
    fetch_ready=1; tick(); fetch_ready=0;
    response_valid=1; response_low=8'hcc; #1;
    if (!queue_push || queue_push_count!==1) $fatal(1,"single-byte response failed");
    tick(); response_valid=0;

    queue_count=0; data_request_active=1; #1;
    if (fetch_valid) $fatal(1,"prefetch competed with an active data request");
    data_request_active=0; hold=1; #1;
    if (fetch_valid) $fatal(1,"prefetch issued while HOLD was active");
    hold=0;

    flush=1; redirect_ip=16'h0040; tick(); flush=0;
    accept_request(1'b1,20'h10040);
    flush=1; redirect_ip=16'h0080; tick(); flush=0;
    if (fetch_ip!==16'h0080) $fatal(1,"redirect did not replace fetch IP");
    response_valid=1; response_low=8'haa; response_high=8'hbb; #1;
    if (queue_push) $fatal(1,"stale response crossed the flush epoch");
    tick(); response_valid=0;
    if (fetch_inflight) $fatal(1,"stale response did not retire");

    accept_request(1'b1,20'h10080);
    response_valid=1; response_low=8'hf4; response_high=8'h90; #1;
    if (!queue_push || queue_push_count!==2)
      $fatal(1,"new-epoch response was incorrectly discarded");
    tick(); response_valid=0;
    $display("PASS: BIU prefetch scheduler aligned/odd/full/priority/epoch tests");
    $finish;
  end
endmodule
