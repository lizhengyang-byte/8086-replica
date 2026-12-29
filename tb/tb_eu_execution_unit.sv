module tb_eu_execution_unit;
 logic clk=0,reset_n=0,start=0; logic [1:0] op_kind=0;
 logic [2:0] dst_reg=0,src_reg=0; logic [3:0] alu_op=0;
 logic [15:0] immediate=0; logic use_immediate=0; logic [11:0] flags_write_mask=12'hfd5;
 logic busy,done; logic [15:0] flags_out,reg_debug;
 always #5 clk=~clk;
 eu_execution_unit dut(.*);
 task automatic issue(input logic [1:0] kind,input logic [2:0] dst,input logic [2:0] src,
                      input logic [3:0] op,input logic imm_en,input logic [15:0] imm);
  begin
   @(negedge clk); op_kind=kind; dst_reg=dst; src_reg=src; alu_op=op;
   use_immediate=imm_en; immediate=imm; start=1;
   @(negedge clk); start=0;
   wait(done); @(negedge clk);
  end
 endtask
 initial begin
  repeat(2) @(negedge clk); reset_n=1;
  issue(0,3'd0,3'd0,4'd0,1,16'd1); // AX=1
  if(reg_debug!==16'd1) $fatal(1,"MOV immediate to AX");
  issue(0,3'd3,3'd0,4'd0,1,16'd2); // BX=2
  issue(1,3'd0,3'd3,4'd0,0,16'd0); // AX=AX+BX
  if(reg_debug!==16'd3 || flags_out[6]!==1'b0) $fatal(1,"ADD AX,BX");
  issue(2,3'd0,3'd0,4'd0,0,16'd0); // INC AX
  if(reg_debug!==16'd4) $fatal(1,"INC AX");
  $display("PASS tb_eu_execution_unit"); $finish;
 end
endmodule
