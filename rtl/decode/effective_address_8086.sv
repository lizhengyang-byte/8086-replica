// 8086 ModR/M effective-address generator. displacement must already be
// sign-extended for disp8. Register ordering: AX,CX,DX,BX,SP,BP,SI,DI.
module effective_address_8086 (
 input logic [1:0] mod, input logic [2:0] rm,
 input logic [15:0] displacement,
 input logic [15:0] bx,bp,si,di,ds,ss,
 input logic segment_override_valid, input logic [15:0] segment_override,
 output logic [15:0] effective_offset, selected_segment,
 output logic [19:0] physical_address, output logic uses_stack_segment
);
 logic [15:0] base_offset;
 always_comb begin
  uses_stack_segment=1'b0;
  case(rm)
   3'b000: base_offset=bx+si;
   3'b001: base_offset=bx+di;
   3'b010: begin base_offset=bp+si; uses_stack_segment=1'b1; end
   3'b011: begin base_offset=bp+di; uses_stack_segment=1'b1; end
   3'b100: base_offset=si;
   3'b101: base_offset=di;
   3'b110: begin if(mod==0) base_offset=0; else begin base_offset=bp; uses_stack_segment=1'b1; end end
   default: base_offset=bx;
  endcase
  if(mod==0 && rm==3'b110) effective_offset=displacement;
  else if(mod==0) effective_offset=base_offset;
  else effective_offset=base_offset+displacement;
  selected_segment=segment_override_valid ? segment_override : (uses_stack_segment ? ss : ds);
  physical_address={selected_segment,4'b0}+{4'b0,effective_offset};
 end
endmodule
