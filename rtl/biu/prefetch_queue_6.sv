// M7 six-byte prefetch FIFO with atomic one- or two-byte enqueue.
module prefetch_queue_6 (
  input logic clk, reset_n, flush,
  input logic push_valid,
  input logic [1:0] push_count,
  input logic [7:0] push_data_low, push_data_high,
  output logic push_accepted,
  input logic pop,
  output logic [7:0] pop_data,
  output logic empty, full,
  output logic [2:0] count
);
  logic [7:0] mem[0:5];
  logic [2:0] rd_ptr, wr_ptr;
  logic do_pop;
  logic [2:0] free_slots;
  logic [2:0] accepted_count;
  logic [2:0] wr_ptr_plus1, wr_ptr_plus2;

  function automatic logic [2:0] inc_ptr(input logic [2:0] ptr);
    inc_ptr = (ptr == 3'd5) ? 3'd0 : ptr + 3'd1;
  endfunction

  assign empty = (count == 3'd0);
  assign full = (count == 3'd6);
  assign pop_data = empty ? 8'h00 : mem[rd_ptr];
  assign wr_ptr_plus1 = (wr_ptr == 3'd5) ? 3'd0 : wr_ptr + 3'd1;
  assign wr_ptr_plus2 = (wr_ptr >= 3'd4) ? wr_ptr - 3'd4 : wr_ptr + 3'd2;

  always_comb begin
    do_pop = pop && !empty;
    free_slots = 3'd6 - count + (do_pop ? 3'd1 : 3'd0);
    push_accepted = push_valid && (push_count != 2'd0) &&
                    ({1'b0,push_count} <= free_slots);
    accepted_count = push_accepted ? {1'b0,push_count} : 3'd0;
  end

  integer i;
  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      rd_ptr <= 3'd0;
      wr_ptr <= 3'd0;
      count <= 3'd0;
      for (i=0;i<6;i=i+1) mem[i] <= 8'h00;
    end else if (flush) begin
      rd_ptr <= 3'd0;
      wr_ptr <= 3'd0;
      count <= 3'd0;
    end else begin
      if (push_accepted) begin
        mem[wr_ptr] <= push_data_low;
        if (push_count == 2'd2)
          mem[wr_ptr_plus1] <= push_data_high;
        wr_ptr <= (push_count == 2'd2) ? wr_ptr_plus2 : wr_ptr_plus1;
      end
      if (do_pop)
        rd_ptr <= inc_ptr(rd_ptr);
      count <= count + accepted_count - (do_pop ? 3'd1 : 3'd0);
    end
  end
endmodule
