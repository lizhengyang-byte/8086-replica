module tb_alu8;
 logic [7:0] a,b,result;
 logic [3:0] op;
 logic carry_in;
 logic [11:0] flags;
 alu8 dut(.a(a),.b(b),.op(op),.carry_in(carry_in),.result(result),.flags(flags));
 task automatic check(input logic [7:0] expected,input string label);
  begin
   #1;
   if(result!==expected) $fatal(1,"%s result=%h expected=%h",label,result,expected);
  end
 endtask
 initial begin
  a=8'h7f;b=8'h01;op=4'd0;carry_in=0;check(8'h80,"ADD");
  if(flags[11]!==1'b1 || flags[7]!==1'b1 || flags[0]!==1'b0) $fatal(1,"ADD flags");
  a=8'hff;b=8'h01;op=4'd0;check(8'h00,"ADD carry");
  if(flags[0]!==1'b1 || flags[6]!==1'b1) $fatal(1,"ADD carry flags");
  a=8'h00;b=8'h01;op=4'd2;check(8'hff,"SUB borrow");
  if(flags[0]!==1'b1 || flags[7]!==1'b1) $fatal(1,"SUB flags");
  a=8'h10;b=8'h01;op=4'd2;check(8'h0f,"SUB auxiliary borrow");
  if(flags[4]!==1'b1) $fatal(1,"SUB AF");
  a=8'h7f;b=8'h00;op=4'd8;check(8'h80,"INC");
  if(flags[11]!==1'b1) $fatal(1,"INC OF");
  a=8'h80;b=8'h00;op=4'd9;check(8'h7f,"DEC");
  if(flags[11]!==1'b1) $fatal(1,"DEC OF");
  a=8'hf0;b=8'h0f;op=4'd4;check(8'h00,"AND");
  if(flags[6]!==1'b1 || flags[2]!==1'b1) $fatal(1,"logic flags");
  a=8'h55;b=8'h0f;op=4'd6;check(8'h5a,"XOR");
  a=8'h12;b=8'h34;op=4'd5;check(8'h36,"OR");
  a=8'h00;b=8'h00;op=4'd1;carry_in=1;check(8'h01,"ADC");
  a=8'h10;b=8'h0f;op=4'd3;carry_in=1;check(8'h00,"SBB");
  $display("PASS tb_alu8");
  $finish;
 end
endmodule
