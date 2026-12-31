module tb_biu_instruction_frontend_8086;
  logic clk=0, reset_n=0, enable=0, data_request_active=0, hold=0, flush=0;
  logic [15:0] redirect_ip=0, cs=16'h3000;
  logic fetch_valid, fetch_ready=0, fetch_word;
  logic [19:0] fetch_address;
  logic response_valid=0;
  logic [7:0] response_low=0,response_high=0;
  logic eu_pop=0;
  logic [7:0] eu_data;
  logic eu_empty,eu_full;
  logic [2:0] queue_count;
  logic [15:0] fetch_ip;
  logic [3:0] fetch_epoch;
  logic fetch_inflight,protocol_error;
  always #5 clk=~clk;

  biu_instruction_frontend_8086 dut(.*);
  task automatic tick; @(posedge clk); #1; endtask
  task automatic issue_word(input logic [19:0] addr);
    begin
      #1;
      if(!fetch_valid || !fetch_word || fetch_address!==addr)
        $fatal(1,"expected aligned word fetch at %h, got v=%b w=%b a=%h",
               addr,fetch_valid,fetch_word,fetch_address);
      fetch_ready=1; tick(); fetch_ready=0;
      if(!fetch_inflight) $fatal(1,"fetch request did not become outstanding");
    end
  endtask
  initial begin
    repeat(2) tick(); reset_n=1; enable=1;
    issue_word(20'h30000);
    response_low=8'hb8; response_high=8'h34; response_valid=1; tick(); response_valid=0;
    if(queue_count!==2 || eu_empty || eu_data!==8'hb8)
      $fatal(1,"word response was not delivered to EU FIFO");
    eu_pop=1; tick(); eu_pop=0;
    if(queue_count!==1 || eu_data!==8'h34)
      $fatal(1,"EU did not consume low/high bytes in order");

    // With one free slot remaining, the frontend must request only a byte.
    // Fill to five bytes by appending two more words over subsequent cycles.
    issue_word(20'h30002);
    response_low=8'h10; response_high=8'h11; response_valid=1; tick(); response_valid=0;
    issue_word(20'h30004);
    response_low=8'h12; response_high=8'h13; response_valid=1; tick(); response_valid=0;
    if(queue_count!==5) $fatal(1,"expected five queued instruction bytes");
    #1;
    if(!fetch_valid || fetch_word)
      $fatal(1,"one free FIFO slot must force a byte fetch");
    if(protocol_error) $fatal(1,"unexpected FIFO protocol error");

    // Redirect atomically invalidates buffered bytes and starts a new stream.
    flush=1; redirect_ip=16'h0081; tick(); flush=0;
    if(queue_count!==0 || !eu_empty || fetch_ip!==16'h0081)
      $fatal(1,"redirect did not flush/repoint instruction frontend");
    #1;
    if(!fetch_valid || fetch_word || fetch_address!==20'h30081)
      $fatal(1,"odd redirect did not request the high byte lane as a byte");
    $display("PASS: integrated BIU instruction frontend, EU FIFO and redirect");
    $finish;
  end
endmodule
