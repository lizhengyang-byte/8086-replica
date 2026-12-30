// 8086-style 8-bit ALU. FLAGS use the same bit positions as alu16:
// CF=0, PF=2, AF=4, ZF=6, SF=7, OF=11.
module alu8 (
 input logic [7:0] a,b,
 input logic [3:0] op,
 input logic carry_in,
 output logic [7:0] result,
 output logic [11:0] flags
);
 localparam logic [3:0] ALU_ADD=0,ALU_ADC=1,ALU_SUB=2,ALU_SBB=3,
  ALU_AND=4,ALU_OR=5,ALU_XOR=6,ALU_NOT=7,ALU_INC=8,ALU_DEC=9,
  ALU_CMP=10,ALU_TEST=11;
 logic [8:0] wide,rhs_ext;
 logic [1:0] signed_sub_signs;
 logic [4:0] nibble_a,nibble_b;
 logic [7:0] value;
 logic is_arith,is_sub,cf,pf,af,zf,sf,ofl;
 always_comb begin
  wide=9'd0; rhs_ext={1'b0,b}; signed_sub_signs=2'b00; value=8'd0;
  is_arith=1'b0; is_sub=1'b0;
  cf=1'b0; pf=1'b0; af=1'b0; zf=1'b0; sf=1'b0; ofl=1'b0;
  nibble_a={1'b0,a[3:0]}; nibble_b={1'b0,b[3:0]};
  case(op)
   ALU_ADD: begin wide={1'b0,a}+{1'b0,b}; value=wide[7:0]; is_arith=1'b1; end
   ALU_ADC: begin wide={1'b0,a}+{1'b0,b}+{8'd0,carry_in}; value=wide[7:0]; is_arith=1'b1; end
   ALU_SUB,ALU_CMP: begin
    wide={1'b0,a}-{1'b0,b}; value=wide[7:0]; is_arith=1'b1; is_sub=1'b1;
    signed_sub_signs=($signed({a[7],a})-$signed({b[7],b})) >>> 7;
   end
   ALU_SBB: begin
    rhs_ext={1'b0,b}+{8'd0,carry_in}; wide={1'b0,a}-rhs_ext; value=wide[7:0];
    is_arith=1'b1; is_sub=1'b1; nibble_b={1'b0,b[3:0]}+{4'd0,carry_in};
    signed_sub_signs=($signed({a[7],a})-$signed({b[7],b})-$signed({8'd0,carry_in})) >>> 7;
   end
   ALU_AND,ALU_TEST: value=a&b;
   ALU_OR: value=a|b;
   ALU_XOR: value=a^b;
   ALU_NOT: value=~a;
   ALU_INC: begin wide={1'b0,a}+9'd1; value=wide[7:0]; is_arith=1'b1; end
   ALU_DEC: begin wide={1'b0,a}-9'd1; value=wide[7:0]; is_arith=1'b1; is_sub=1'b1; nibble_b=5'd1; end
   default: value=8'd0;
  endcase
  if(is_arith) begin
   if(is_sub) begin
    if(op==ALU_DEC) begin cf=(a==8'h00); ofl=(a==8'h80); end
    else begin
     cf=({1'b0,a}<({1'b0,b}+((op==ALU_SBB)?{8'd0,carry_in}:9'd0)));
     ofl=signed_sub_signs[1]^signed_sub_signs[0];
    end
    af=(nibble_a<nibble_b);
   end else begin
    cf=wide[8];
    if(op==ALU_INC) ofl=(a==8'h7f);
    else ofl=(~(a[7]^b[7]))&(a[7]^value[7]);
    if(op==ALU_INC) af=(a[3:0]==4'hf);
    else af=({1'b0,a[3:0]}+{1'b0,b[3:0]}+((op==ALU_ADC)?{4'd0,carry_in}:5'd0))>5'h0f;
   end
  end
  result=value;
  zf=(value==8'h00); sf=value[7]; pf=~^value;
  flags=12'h000; flags[0]=cf; flags[2]=pf; flags[4]=af;
  flags[6]=zf; flags[7]=sf; flags[11]=ofl;
 end
endmodule
