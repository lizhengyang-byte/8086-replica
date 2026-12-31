module tb_biu_prefetch_path_8086;
  logic clk=0, reset_n=0;
  logic enable=0, data_request_active=0, hold=0, flush=0;
  logic [15:0] redirect_ip=0, cs=16'h2000;
  logic [2:0] queue_count;
  logic fetch_valid, fetch_ready=0, fetch_word;
  logic [19:0] fetch_address;
  logic response_valid=0;
  logic [7:0] response_low=0, response_high=0;
  logic queue_push, push_accepted;
  logic [1:0] queue_push_count;
  logic [7:0] queue_push_low, queue_push_high, pop_data;
  logic [15:0] fetch_ip;
  logic [3:0] fetch_epoch;
  logic fetch_inflight, empty, full;
  logic pop=0;
  always #5 clk=~clk;

  biu_prefetch_scheduler_8086 scheduler(
    .clk(clk),.reset_n(reset_n),.enable(enable),
    .data_request_active(data_request_active),.hold(hold),.flush(flush),
    .redirect_ip(redirect_ip),.cs(cs),.queue_count(queue_count),
    .fetch_valid(fetch_valid),.fetch_ready(fetch_ready),
    .fetch_address(fetch_address),.fetch_word(fetch_word),
    .response_valid(response_valid),.response_low(response_low),
    .response_high(response_high),.queue_push(queue_push),
    .queue_push_count(queue_push_count),.queue_push_low(queue_push_low),
    .queue_push_high(queue_push_high),.fetch_ip(fetch_ip),
    .fetch_epoch(fetch_epoch),.fetch_inflight(fetch_inflight)
  );

  prefetch_queue_6 queue(
    .clk(clk),.reset_n(reset_n),.flush(flush),
    .push_valid(queue_push),.push_count(queue_push_count),
    .push_data_low(queue_push_low),.push_data_high(queue_push_high),
    .push_accepted(push_accepted),.pop(pop),.pop_data(pop_data),
    .empty(empty),.full(full),.count(queue_count)
  );

  task automatic tick; @(posedge clk); #1; endtask
  initial begin
    repeat(2) tick(); reset_n=1; enable=1;
    #1;
    if (!fetch_valid || !fetch_word || fetch_address!==20'h20000)
      $fatal(1,"integrated BIU did not request aligned word");
    fetch_ready=1; tick(); fetch_ready=0;
    response_low=8'hb8; response_high=8'h7f; response_valid=1; #1;
    if (!queue_push || !push_accepted || queue_push_count!==2)
      $fatal(1,"scheduler response was not accepted atomically by FIFO");
    tick(); response_valid=0;
    if (queue_count!==2 || pop_data!==8'hb8)
      $fatal(1,"word response did not atomically fill FIFO");
    pop=1; tick(); pop=0;
    if (queue_count!==1 || pop_data!==8'h7f)
      $fatal(1,"FIFO did not preserve low/high instruction byte order");

    // Redirect flushes both scheduler epoch and queued instruction bytes.
    flush=1; redirect_ip=16'h1234; tick(); flush=0;
    if (queue_count!==0 || !empty || fetch_ip!==16'h1234)
      $fatal(1,"redirect did not flush queue and restart BIU fetch address");
    $display("PASS: integrated M7 BIU scheduler-to-six-byte-queue path");
    $finish;
  end
endmodule
