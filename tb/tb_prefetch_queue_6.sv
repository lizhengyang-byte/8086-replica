module tb_prefetch_queue_6;
  logic clk=0, reset_n=0, flush=0;
  logic push_valid=0;
  logic [1:0] push_count=0;
  logic [7:0] push_data_low=0, push_data_high=0;
  logic push_accepted, pop=0;
  logic [7:0] pop_data;
  logic empty, full;
  logic [2:0] count;
  always #5 clk=~clk;
  prefetch_queue_6 dut(.*);
  task automatic tick; @(posedge clk); #1; endtask
  initial begin
    repeat(2) tick(); reset_n=1;
    push_valid=1; push_count=2; push_data_low=8'h34; push_data_high=8'h12;
    #1; if (!push_accepted) $fatal(1,"empty FIFO rejected a word");
    tick(); push_valid=0; push_count=0;
    if (count!==2 || pop_data!==8'h34) $fatal(1,"word enqueue order/count failed");
    pop=1; tick(); pop=0;
    if (count!==1 || pop_data!==8'h12) $fatal(1,"word high byte did not follow low byte");

    // Fill to five entries, then pop+push a word atomically across wrap.
    push_valid=1; push_count=2; push_data_low=8'ha0; push_data_high=8'ha1;
    tick(); // count 3
    push_data_low=8'ha2; push_data_high=8'ha3;
    tick(); // count 5
    push_valid=0; push_count=0;
    pop=1; push_valid=1; push_count=2; push_data_low=8'hb0; push_data_high=8'hb1;
    #1; if (!push_accepted) $fatal(1,"FIFO rejected word with two effective free slots");
    tick(); pop=0; push_valid=0; push_count=0;
    if (count!==6 || !full) $fatal(1,"FIFO full occupancy invariant failed");

    // A full FIFO rejects a two-byte enqueue without partial insertion.
    push_valid=1; push_count=2; #1;
    if (push_accepted) $fatal(1,"FIFO accepted an overflowing word");
    tick(); push_valid=0; push_count=0;
    if (count!==6) $fatal(1,"rejected enqueue changed occupancy");

    // Flush invalidates all queued bytes and resets ring pointers.
    flush=1; tick(); flush=0;
    if (count!==0 || !empty || pop_data!==8'h00)
      $fatal(1,"flush did not empty the six-byte queue");
    push_valid=1; push_count=1; push_data_low=8'h5a; tick();
    push_valid=0; push_count=0;
    if (count!==1 || pop_data!==8'h5a) $fatal(1,"FIFO did not recover after flush");
    $display("PASS: six-byte FIFO atomic dual enqueue, wrap, full and flush tests");
    $finish;
  end
endmodule
