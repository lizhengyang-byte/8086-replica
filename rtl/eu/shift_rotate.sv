// Combinational 8086 shift/rotate primitive. The caller supplies the full
// eight-bit CL count (original 8086 does not mask the count). Overflow is only
// meaningful for count==1 and is forced to zero otherwise.
module shift_rotate #(
    parameter WIDTH = 16
) (
    input  logic [WIDTH-1:0] value,
    input  logic [2:0]       op,
    input  logic [7:0]       count,
    input  logic             carry_in,
    output logic [WIDTH-1:0] result,
    output logic             carry_out,
    output logic             overflow
);
    localparam logic [2:0] ROL=0, ROR=1, RCL=2, RCR=3, SHL=4, SHR=5, SAR=7;

    function automatic logic [WIDTH+1:0] calculate_shift(
        input logic [WIDTH-1:0] input_value,
        input logic [2:0] input_op,
        input logic [7:0] input_count,
        input logic input_carry
    );
        logic [WIDTH-1:0] current_value;
        logic current_carry;
        logic previous_carry;
        logic current_overflow;
        integer step;
        begin
            current_value = input_value;
            current_carry = input_carry;
            previous_carry = input_carry;
            current_overflow = 1'b0;
            for (step = 0; step < 256; step = step + 1) begin
                if (step < input_count) begin
                    case (input_op)
                        ROL: begin
                            current_carry = current_value[WIDTH-1];
                            current_value = {current_value[WIDTH-2:0],current_value[WIDTH-1]};
                        end
                        ROR: begin
                            current_carry = current_value[0];
                            current_value = {current_value[0],current_value[WIDTH-1:1]};
                        end
                        RCL: begin
                            previous_carry = current_carry;
                            current_carry = current_value[WIDTH-1];
                            current_value = {current_value[WIDTH-2:0],previous_carry};
                        end
                        RCR: begin
                            previous_carry = current_carry;
                            current_carry = current_value[0];
                            current_value = {previous_carry,current_value[WIDTH-1:1]};
                        end
                        SHL: begin
                            current_carry = current_value[WIDTH-1];
                            current_value = {current_value[WIDTH-2:0],1'b0};
                        end
                        SHR: begin
                            current_carry = current_value[0];
                            current_value = {1'b0,current_value[WIDTH-1:1]};
                        end
                        SAR: begin
                            current_carry = current_value[0];
                            current_value = {current_value[WIDTH-1],current_value[WIDTH-1:1]};
                        end
                        default: begin
                            current_carry = current_value[0];
                            current_value = {1'b0,current_value[WIDTH-1:1]};
                        end
                    endcase
                end
            end
            if (input_count == 8'd1) begin
                case (input_op)
                    ROL, RCL: current_overflow = current_value[WIDTH-1] ^ current_carry;
                    ROR, RCR: current_overflow = current_value[WIDTH-1] ^ current_value[WIDTH-2];
                    SHL, SHR, SAR: current_overflow = input_value[WIDTH-1] ^ current_value[WIDTH-1];
                    default: current_overflow = 1'b0;
                endcase
            end
            calculate_shift = {current_overflow,current_carry,current_value};
        end
    endfunction

    assign {overflow,carry_out,result} = calculate_shift(value,op,count,carry_in);
endmodule
