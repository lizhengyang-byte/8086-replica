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
    logic [WIDTH-1:0] cur;
    logic cur_carry, old_carry;
    integer i;

    always_comb begin
        cur = value;
        cur_carry = carry_in;
        old_carry = carry_in;
        result = value;
        carry_out = carry_in;
        overflow = 1'b0;
        for (i = 0; i < 256; i = i + 1) begin
            if (i < count) begin
                case (op)
                    ROL: begin
                        cur_carry = cur[WIDTH-1];
                        cur = {cur[WIDTH-2:0], cur[WIDTH-1]};
                    end
                    ROR: begin
                        cur_carry = cur[0];
                        cur = {cur[0], cur[WIDTH-1:1]};
                    end
                    RCL: begin
                        old_carry = cur_carry;
                        cur_carry = cur[WIDTH-1];
                        cur = {cur[WIDTH-2:0], old_carry};
                    end
                    RCR: begin
                        old_carry = cur_carry;
                        cur_carry = cur[0];
                        cur = {old_carry, cur[WIDTH-1:1]};
                    end
                    SHL: begin
                        cur_carry = cur[WIDTH-1];
                        cur = {cur[WIDTH-2:0], 1'b0};
                    end
                    SHR: begin
                        cur_carry = cur[0];
                        cur = {1'b0, cur[WIDTH-1:1]};
                    end
                    SAR: begin
                        cur_carry = cur[0];
                        cur = {cur[WIDTH-1], cur[WIDTH-1:1]};
                    end
                    default: begin
                        cur_carry = cur[0];
                        cur = {1'b0, cur[WIDTH-1:1]};
                    end
                endcase
            end
        end
        result = cur;
        carry_out = cur_carry;
        overflow = 1'b0;
        if (count == 8'd1) begin
            case (op)
                ROL, RCL: overflow = result[WIDTH-1] ^ carry_out;
                ROR, RCR: overflow = result[WIDTH-1] ^ result[WIDTH-2];
                SHL, SHR, SAR:
                    overflow = value[WIDTH-1] ^ result[WIDTH-1];
                default: overflow = 1'b0;
            endcase
        end
    end
endmodule
