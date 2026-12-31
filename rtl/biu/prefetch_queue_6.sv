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
  logic [7:0] q0,q1,q2,q3,q4,q5;
  logic [2:0] rd_ptr,wr_ptr;
  logic do_pop;
  logic [2:0] free_slots,accepted_count;
  logic [2:0] wr_ptr_plus1,wr_ptr_plus2;

  assign empty = (count == 3'd0);
  assign full = (count == 3'd6);
  assign wr_ptr_plus1 = (wr_ptr == 3'd5) ? 3'd0 : wr_ptr + 3'd1;
  assign wr_ptr_plus2 = (wr_ptr >= 3'd4) ? wr_ptr - 3'd4 : wr_ptr + 3'd2;

  always_comb begin
    case (rd_ptr)
      3'd0: pop_data=q0;
      3'd1: pop_data=q1;
      3'd2: pop_data=q2;
      3'd3: pop_data=q3;
      3'd4: pop_data=q4;
      3'd5: pop_data=q5;
      default: pop_data=8'h00;
    endcase
    if (empty) pop_data=8'h00;

    do_pop=pop && !empty;
    free_slots=3'd6-count+(do_pop ? 3'd1 : 3'd0);
    push_accepted=push_valid && (push_count!=2'd0) &&
                  ({1'b0,push_count}<=free_slots);
    accepted_count=push_accepted ? {1'b0,push_count} : 3'd0;
  end

  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      q0<=0; q1<=0; q2<=0; q3<=0; q4<=0; q5<=0;
      rd_ptr<=0; wr_ptr<=0; count<=0;
    end else if (flush) begin
      rd_ptr<=0; wr_ptr<=0; count<=0;
    end else begin
      if (push_accepted) begin
        case (wr_ptr)
          3'd0: begin q0<=push_data_low; if(push_count==2'd2) q1<=push_data_high; end
          3'd1: begin q1<=push_data_low; if(push_count==2'd2) q2<=push_data_high; end
          3'd2: begin q2<=push_data_low; if(push_count==2'd2) q3<=push_data_high; end
          3'd3: begin q3<=push_data_low; if(push_count==2'd2) q4<=push_data_high; end
          3'd4: begin q4<=push_data_low; if(push_count==2'd2) q5<=push_data_high; end
          3'd5: begin q5<=push_data_low; if(push_count==2'd2) q0<=push_data_high; end
          default: ;
        endcase
        wr_ptr<= (push_count==2'd2) ? wr_ptr_plus2 : wr_ptr_plus1;
      end
      if (do_pop)
        rd_ptr <= (rd_ptr==3'd5) ? 3'd0 : rd_ptr+3'd1;
      count <= count + accepted_count - (do_pop ? 3'd1 : 3'd0);
    end
  end
endmodule
