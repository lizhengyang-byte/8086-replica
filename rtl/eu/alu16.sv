// 8086-style 16-bit ALU primitive. Instruction-specific flag preservation
// (for example INC/DEC preserving CF) belongs in the execution layer.
module alu16 (
    input logic [15:0] a, b,
    input logic [3:0] op,
    input logic carry_in,
    output logic [15:0] result,
    output logic [11:0] flags
);
    localparam logic [3:0] ALU_ADD=4'h0, ALU_ADC=4'h1,
        ALU_SUB=4'h2, ALU_SBB=4'h3, ALU_AND=4'h4, ALU_OR=4'h5,
        ALU_XOR=4'h6, ALU_NOT=4'h7, ALU_INC=4'h8, ALU_DEC=4'h9,
        ALU_CMP=4'hA, ALU_TEST=4'hB;
    logic [16:0] wide, rhs_ext;
    logic [4:0] nibble_a, nibble_b;
    logic [15:0] value;
    logic is_arith, is_sub, cf, pf, af, zf, sf, ofl;

    always_comb begin
        wide=17'd0; rhs_ext={1'b0,b}; value=16'd0;
        is_arith=1'b0; is_sub=1'b0;
        cf=1'b0; pf=1'b0; af=1'b0; zf=1'b0; sf=1'b0; ofl=1'b0;
        nibble_a={1'b0,a[3:0]}; nibble_b={1'b0,b[3:0]};
        case(op)
            ALU_ADD: begin wide={1'b0,a}+{1'b0,b}; value=wide[15:0]; is_arith=1; end
            ALU_ADC: begin wide={1'b0,a}+{1'b0,b}+carry_in; value=wide[15:0]; is_arith=1; end
            ALU_SUB,ALU_CMP: begin wide={1'b0,a}-{1'b0,b}; value=wide[15:0]; is_arith=1; is_sub=1; end
            ALU_SBB: begin
                rhs_ext={1'b0,b}+carry_in; wide={1'b0,a}-rhs_ext;
                value=wide[15:0]; is_arith=1; is_sub=1;
                nibble_b={1'b0,b[3:0]}+carry_in;
            end
            ALU_AND,ALU_TEST: value=a&b;
            ALU_OR: value=a|b;
            ALU_XOR: value=a^b;
            ALU_NOT: value=~a;
            ALU_INC: begin wide={1'b0,a}+17'd1; value=wide[15:0]; is_arith=1; end
            ALU_DEC: begin wide={1'b0,a}-17'd1; value=wide[15:0]; is_arith=1; is_sub=1; nibble_b=5'd1; end
            default: value=16'h0000;
        endcase
        if (is_arith) begin
            if (is_sub) begin
                if (op==ALU_DEC) cf=(a==16'h0000);
                else cf=({1'b0,a}<({1'b0,b}+((op==ALU_SBB)?carry_in:1'b0)));
                if (op==ALU_DEC) ofl=(a==16'h8000);
                else ofl=(a[15]^b[15])&(a[15]^value[15]);
                af=(nibble_a<nibble_b);
            end else begin
                cf=wide[16];
                if (op==ALU_INC) ofl=(a==16'h7fff);
                else ofl=(~(a[15]^b[15]))&(a[15]^value[15]);
                af=({1'b0,a[3:0]}+{1'b0,b[3:0]}+((op==ALU_ADC)?carry_in:1'b0))>5'h0f;
            end
        end
        result=value; zf=(value==16'h0000); sf=value[15]; pf=~^value[7:0];
        flags=12'h000; flags[0]=cf; flags[2]=pf; flags[4]=af;
        flags[6]=zf; flags[7]=sf; flags[11]=ofl;
    end
endmodule
