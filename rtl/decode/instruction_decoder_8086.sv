// Bounded 8086 opcode decoder. Unsupported opcodes assert illegal_opcode.
module instruction_decoder_8086 (
 input logic [7:0] opcode,
 output logic valid,illegal_opcode,uses_modrm,direction,width,
 output logic [3:0] alu_operation,
 output logic reg_write,flags_write,memory_read,memory_write,
 output logic [2:0] instruction_class
);
 localparam logic [2:0] CLASS_NONE=0,CLASS_MOV=1,CLASS_ALU=2,CLASS_INCDEC=3,CLASS_CONTROL=4,CLASS_NOP=5,CLASS_LEA=6,CLASS_XCHG=7;
 localparam logic [3:0] ALU_ADD=0,ALU_ADC=1,ALU_SUB=2,ALU_SBB=3,ALU_AND=4,ALU_OR=5,ALU_XOR=6,ALU_CMP=10,ALU_TEST=11;
 always_comb begin
  valid=1; illegal_opcode=0; uses_modrm=0; direction=0; width=0; alu_operation=ALU_ADD;
  reg_write=0; flags_write=0; memory_read=0; memory_write=0; instruction_class=CLASS_NONE;
  case(opcode)
   8'h8c,8'h8e: begin
    instruction_class=CLASS_MOV; uses_modrm=1; direction=opcode[1]; width=1;
    reg_write=1; memory_read=opcode[1]; memory_write=!opcode[1];
   end
   8'h88,8'h89,8'h8a,8'h8b: begin
    instruction_class=CLASS_MOV; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    reg_write=1; memory_read=direction; memory_write=!direction;
   end
   8'h00,8'h01,8'h02,8'h03: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_ADD; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h10,8'h11,8'h12,8'h13: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_ADC; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h18,8'h19,8'h1a,8'h1b: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_SBB; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h28,8'h29,8'h2a,8'h2b: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_SUB; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h38,8'h39,8'h3a,8'h3b: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_CMP; flags_write=1; memory_read=1;
   end
   8'h20,8'h21,8'h22,8'h23: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_AND; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h08,8'h09,8'h0a,8'h0b: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_OR; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h30,8'h31,8'h32,8'h33: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=opcode[1]; width=opcode[0];
    alu_operation=ALU_XOR; reg_write=1; flags_write=1; memory_read=1; memory_write=!direction;
   end
   8'h84,8'h85: begin
    instruction_class=CLASS_ALU; uses_modrm=1; direction=0; width=opcode[0];
    alu_operation=ALU_TEST; flags_write=1; memory_read=1;
   end
   8'h86,8'h87: begin
    instruction_class=CLASS_XCHG; uses_modrm=1; direction=0; width=opcode[0];
    reg_write=1; memory_read=1; memory_write=1;
   end
   8'h8d: begin
    instruction_class=CLASS_LEA; uses_modrm=1; direction=1; width=1;
    reg_write=1;
   end
   8'h40,8'h41,8'h42,8'h43,8'h44,8'h45,8'h46,8'h47,
   8'h48,8'h49,8'h4a,8'h4b,8'h4c,8'h4d,8'h4e,8'h4f: begin
    instruction_class=CLASS_INCDEC; reg_write=1; flags_write=1; width=1;
    alu_operation=opcode[3] ? 4'd9 : 4'd8;
   end
   8'h90: instruction_class=CLASS_NOP;
   8'heb,8'hf4: instruction_class=CLASS_CONTROL;
   default: begin valid=0; illegal_opcode=1; end
  endcase
 end
endmodule
