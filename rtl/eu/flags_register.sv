// 8086 FLAGS storage. Bits 15:12 and bit 1 read as one on the original 8086.
// Writable bits: CF,PF,AF,ZF,SF,TF,IF,DF,OF.
module flags_register (
    input  logic        clk,
    input  logic        reset_n,
    input  logic        write_enable,
    input  logic [11:0] write_data,
    input  logic [11:0] write_mask,
    output logic [15:0] flags
);
    localparam logic [11:0] WRITABLE_MASK = 12'hfd5;
    logic [11:0] stored;

    // Stored bit positions match architectural FLAGS[11:0].
    // The original 8086 drives its unimplemented high nibble high; bit 1 is
    // also hardwired high. Reserved bits 3 and 5 remain zero.
    assign flags = {4'b1111, stored[11:2], 1'b1, stored[0]};

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            stored <= 12'h000;
        end else if (write_enable) begin
            stored <= (stored & ~(write_mask & WRITABLE_MASK)) |
                      (write_data & write_mask & WRITABLE_MASK);
        end
    end
endmodule
