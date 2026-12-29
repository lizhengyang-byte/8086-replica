module tb_alu16;
 logic [15:0] a,b,result; logic [3:0] op; logic carry_in; logic [11:0] flags;
 alu16 dut(.*);
 task automatic check(input logic [15:0] er,input logic ec,ez,es,eo);
  #1;
  if(result!==er||flags[0]!==ec||flags[6]!==ez||flags[7]!==es||flags[11]!==eo)
   $fatal(1,"ALU mismatch op=%h a=%h b=%h result=%h flags=%h",op,a,b,result,flags);
 endtask
 initial begin
  a=16'hffff;b=1;op=0;carry_in=0;check(0,1,1,0,0);
  a=16'h7fff;b=1;op=0;check(16'h8000,0,0,1,1);
  a=0;b=1;op=2;check(16'hffff,1,0,1,0);
  a=16'h1234;b=16'h00ff;op=4;check(16'h0034,0,0,0,0);
  a=16'h00ff;b=1;op=1;carry_in=1;check(16'h0101,0,0,0,0);
  a=0;b=16'hffff;op=3;carry_in=1;check(16'h0000,1,1,0,0);
  a=16'h7fff;b=0;op=8;check(16'h8000,0,0,1,1);
  a=16'h8000;b=0;op=9;check(16'h7fff,0,0,0,1);
  $display("PASS: tb_alu16");$finish;
 end
endmodule
