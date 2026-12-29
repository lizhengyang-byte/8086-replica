// Intel 8086 ModR/M byte decoder.
module modrm_decoder (
 input logic [7:0] modrm, output logic [1:0] mod,
 output logic [2:0] reg_field, rm_field,
 output logic is_register, is_memory, has_displacement,
 output logic [1:0] displacement_bytes, output logic direct_address
);
 always_comb begin
  mod=modrm[7:6]; reg_field=modrm[5:3]; rm_field=modrm[2:0];
  is_register=(mod==2'b11); is_memory=!is_register;
  direct_address=(mod==2'b00 && rm_field==3'b110);
  has_displacement=1'b0; displacement_bytes=2'd0;
  if(mod==2'b01) begin has_displacement=1'b1; displacement_bytes=2'd1; end
  else if(mod==2'b10 || direct_address) begin has_displacement=1'b1; displacement_bytes=2'd2; end
 end
endmodule
