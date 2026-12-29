module tb_effective_address_8086;
 logic [1:0] mod; logic [2:0] rm; logic [15:0] displacement,bx,bp,si,di,ds,ss,segment_override;
 logic segment_override_valid; logic [15:0] effective_offset,selected_segment; logic [19:0] physical_address; logic uses_stack_segment;
 effective_address_8086 dut(.*);
 initial begin
  bx=16'h1000; bp=16'h2000; si=16'h0010; di=16'h0020; ds=16'h3000; ss=16'h4000;
  segment_override_valid=0; segment_override=0; mod=0; rm=0; displacement=0; #1;
  if(effective_offset!==16'h1010 || selected_segment!==ds || physical_address!==20'h31010) $fatal(1,"BX+SI");
  mod=1; rm=2; displacement=16'hfffc; #1;
  if(effective_offset!==16'h200c || selected_segment!==ss || !uses_stack_segment) $fatal(1,"BP+SI disp8");
  mod=0; rm=6; displacement=16'h1234; #1;
  if(effective_offset!==16'h1234 || selected_segment!==ds) $fatal(1,"direct address");
  segment_override_valid=1; segment_override=16'h5000; #1;
  if(selected_segment!==16'h5000 || physical_address!==20'h51234) $fatal(1,"segment override");
  $display("PASS tb_effective_address"); $finish;
 end
endmodule
