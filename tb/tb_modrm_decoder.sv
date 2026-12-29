module tb_modrm_decoder;
 logic [7:0] modrm; logic [1:0] mod,displacement_bytes; logic [2:0] reg_field,rm_field;
 logic is_register,is_memory,has_displacement,direct_address;
 modrm_decoder dut(.*);
 initial begin
  modrm=8'b11_101_010; #1;
  if(mod!==3 || reg_field!==5 || rm_field!==2 || !is_register || is_memory || has_displacement) $fatal(1,"register mode");
  modrm=8'b01_010_101; #1;
  if(mod!==1 || reg_field!==2 || rm_field!==5 || !is_memory || !has_displacement || displacement_bytes!==1) $fatal(1,"disp8");
  modrm=8'b00_000_110; #1;
  if(!direct_address || displacement_bytes!==2) $fatal(1,"direct disp16");
  $display("PASS tb_modrm_decoder"); $finish;
 end
endmodule
