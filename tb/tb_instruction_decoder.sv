module tb_instruction_decoder;
 logic [7:0] opcode; logic valid,illegal_opcode,uses_modrm,direction,width;
 logic [3:0] alu_operation; logic reg_write,flags_write,memory_read,memory_write; logic [2:0] instruction_class;
 instruction_decoder_8086 dut(.*);
 initial begin
  opcode=8'h89; #1;
  if(!valid || !uses_modrm || direction || !width || !memory_write || memory_read) $fatal(1,"MOV r/m16,r16");
  opcode=8'h3b; #1;
  if(!valid || alu_operation!==10 || !flags_write || memory_write || !memory_read) $fatal(1,"CMP");
  opcode=8'hf4; #1;
  if(!valid || instruction_class!==4 || uses_modrm) $fatal(1,"HLT");
  opcode=8'h0f; #1;
  if(valid || !illegal_opcode) $fatal(1,"illegal opcode");
  $display("PASS tb_instruction_decoder"); $finish;
 end
endmodule
