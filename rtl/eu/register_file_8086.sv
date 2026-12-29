// Architectural register bank for the 8086 programmer-visible registers.
// General-register encoding follows ModR/M: AX,CX,DX,BX,SP,BP,SI,DI.
// Byte-register encoding follows: AL,CL,DL,BL,AH,CH,DH,BH.
module register_file_8086 (
    input  logic        clk,
    input  logic        reset_n,
    input  logic [2:0]  read_addr_a,
    input  logic [2:0]  read_addr_b,
    output logic [15:0] read_data_a,
    output logic [15:0] read_data_b,
    input  logic        write_enable,
    input  logic [2:0]  write_addr,
    input  logic [15:0] write_data,
    input  logic        write_high_byte,
    input  logic        write_low_byte,
    input  logic [2:0]  byte_read_addr,
    output logic [7:0]  byte_read_data,
    input  logic [1:0]  segment_read_addr,
    output logic [15:0] segment_read_data,
    input  logic        segment_write_enable,
    input  logic [1:0]  segment_write_addr,
    input  logic [15:0] segment_write_data
);
    logic [15:0] gpr [0:7];
    logic [15:0] seg [0:3];
    integer i;

    assign read_data_a = gpr[read_addr_a];
    assign read_data_b = gpr[read_addr_b];
    assign segment_read_data = seg[segment_read_addr];

    always_comb begin
        case (byte_read_addr[2:0])
            3'd0: byte_read_data = gpr[0][7:0];   // AL
            3'd1: byte_read_data = gpr[1][7:0];   // CL
            3'd2: byte_read_data = gpr[2][7:0];   // DL
            3'd3: byte_read_data = gpr[3][7:0];   // BL
            3'd4: byte_read_data = gpr[0][15:8];  // AH
            3'd5: byte_read_data = gpr[1][15:8];  // CH
            3'd6: byte_read_data = gpr[2][15:8];  // DH
            default: byte_read_data = gpr[3][15:8]; // BH
        endcase
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            for (i = 0; i < 8; i = i + 1) gpr[i] <= 16'h0000;
            for (i = 0; i < 4; i = i + 1) seg[i] <= 16'h0000;
        end else begin
            if (write_enable) begin
                if (write_low_byte)  gpr[write_addr][7:0]  <= write_data[7:0];
                if (write_high_byte) gpr[write_addr][15:8] <= write_data[15:8];
            end
            if (segment_write_enable)
                seg[segment_write_addr] <= segment_write_data;
        end
    end
endmodule
