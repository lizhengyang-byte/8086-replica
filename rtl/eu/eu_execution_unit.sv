// Word-register micro-operation datapath. op_kind: 0=MOV,1=ALU,2=INC,3=DEC.
// This block is a datapath primitive, not a complete instruction sequencer.
module eu_execution_unit (
 input logic clk,reset_n,start,input logic [1:0] op_kind,
 input logic [2:0] dst_reg,src_reg,input logic [3:0] alu_op,
 input logic [15:0] immediate,input logic use_immediate,
 input logic [11:0] flags_write_mask,
 output logic busy,done,output logic [15:0] flags_out,reg_debug
);
 localparam logic [1:0] IDLE=0,EXECUTE=1;
 logic [1:0] state;
 logic [15:0] reg_a,reg_b,alu_result,write_value,unused_seg;
 logic [7:0] unused_byte;
 logic [11:0] alu_flags,flags_mask;
 logic reg_we,reg_hi,reg_lo,flags_we;
 logic [2:0] unused_byte_addr;
 logic [3:0] selected_alu_op;
 assign busy=(state!=IDLE); assign reg_debug=reg_a;
 assign selected_alu_op=(op_kind==2)?4'd8:(op_kind==3)?4'd9:alu_op;
 register_file_8086 u_regs(
  .clk(clk),.reset_n(reset_n),.read_addr_a(dst_reg),.read_addr_b(src_reg),
  .read_data_a(reg_a),.read_data_b(reg_b),.write_enable(reg_we),
  .write_addr(dst_reg),.write_data(write_value),.write_high_byte(reg_hi),
  .write_low_byte(reg_lo),.byte_read_addr(unused_byte_addr),.byte_read_data(unused_byte),
  .segment_read_addr(2'b0),.segment_read_data(unused_seg),
  .segment_write_enable(1'b0),.segment_write_addr(2'b0),.segment_write_data(16'b0)
 );
 flags_register u_flags(.clk(clk),.reset_n(reset_n),.write_enable(flags_we),
  .write_data(alu_flags),.write_mask(flags_mask),.flags(flags_out));
 alu16 u_alu(.a(reg_a),.b(use_immediate?immediate:reg_b),.op(selected_alu_op),
  .carry_in(flags_out[0]),.result(alu_result),.flags(alu_flags));
 always_comb begin
  reg_we=0; reg_hi=0; reg_lo=0; flags_we=0; write_value=alu_result;
  flags_mask=flags_write_mask; unused_byte_addr=0;
  if(state==EXECUTE) begin
   if(op_kind==0) begin reg_we=1; write_value=use_immediate?immediate:reg_b; end
   else if(!(op_kind==1 && alu_op==4'd10)) reg_we=1;
   reg_hi=reg_we; reg_lo=reg_we;
   if(op_kind!=0) flags_we=1;
  end
 end
 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin state<=IDLE; done<=0; end
  else begin
   done<=0;
   case(state)
    IDLE: if(start) state<=EXECUTE;
    EXECUTE: begin state<=IDLE; done<=1; end
    default: state<=IDLE;
   endcase
  end
 end
endmodule
