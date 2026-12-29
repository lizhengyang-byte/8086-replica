// Six-byte FIFO primitive. This models queue semantics, not BIU bus timing.
module prefetch_queue(
 input logic clk, reset_n, flush, push,
 input logic [7:0] push_data,
 input logic pop,
 output logic [7:0] pop_data,
 output logic empty, full,
 output logic [2:0] count
);
 logic [7:0] mem[0:5];
 logic [2:0] rd_ptr,wr_ptr;
 logic do_push,do_pop;
 assign empty=(count==3'd0);
 assign full=(count==3'd6);
 assign pop_data=empty?8'h00:mem[rd_ptr];
 always_comb begin
  do_pop=pop&&!empty;
  do_push=push&&(!full||do_pop);
 end
 function automatic logic [2:0] inc_ptr(input logic [2:0] ptr);
  inc_ptr=(ptr==3'd5)?3'd0:ptr+3'd1;
 endfunction
 integer i;
 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin
   rd_ptr<=0; wr_ptr<=0; count<=0;
   for(i=0;i<6;i=i+1) mem[i]<=0;
  end else if(flush) begin
   rd_ptr<=0; wr_ptr<=0; count<=0;
  end else begin
   if(do_push) begin mem[wr_ptr]<=push_data; wr_ptr<=inc_ptr(wr_ptr); end
   if(do_pop) rd_ptr<=inc_ptr(rd_ptr);
   case({do_push,do_pop})
    2'b10: count<=count+3'd1;
    2'b01: count<=count-3'd1;
    default: count<=count;
   endcase
  end
 end
endmodule
