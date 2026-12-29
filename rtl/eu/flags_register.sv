// 8086 FLAGS storage. Reserved bit 1 reads as one; reserved bits are zero.
// Writable bits: CF,PF,AF,ZF,SF,TF,IF,DF,OF.
module flags_register (
    input  logic        clk,
    input  logic        reset_n,
    input  logic        write_enable,
    input  logic [11:0] write_data,
    input  logic [11:0] write_mask,
    output logic [15:0] flags
);
    localparam logic [11:0] WRITABLE_MASK = 12'hfd5; // bits 0,2,4,6,7,8,9,10,11
    logic [11:0] stored;

    assign flags = {4'b0000, stored[11:8], 1'b0, stored[6:0], 1'b1};

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            stored <= 12'h000;
        end else if (write_enable) begin
            stored <= (stored & ~(write_mask & WRITABLE_MASK)) |
                      (write_data & write_mask & WRITABLE_MASK);
        end
    end
endmodule
