// 8086 FLAGS storage. Reserved bit 1 reads as one; other reserved bits are zero.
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
    // FLAGS[1] is hardwired high; reserved bits 3,5 and 15:12 are zero.
    assign flags = {4'b0000, stored[11:2], 1'b1, stored[0]};

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            stored <= 12'h000;
        end else if (write_enable) begin
            stored <= (stored & ~(write_mask & WRITABLE_MASK)) |
                      (write_data & write_mask & WRITABLE_MASK);
        end
    end
endmodule
