// 8086 physical address = (segment << 4) + offset modulo 2^20.
module segmented_address(
 input logic [15:0] segment, offset,
 output logic [19:0] physical_address
);
 logic [20:0] sum;
 always_comb begin
  sum={1'b0,segment,4'b0000}+{5'b00000,offset};
  physical_address=sum[19:0];
 end
endmodule
