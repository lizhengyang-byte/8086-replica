// Bridges the legacy M5 level-style byte request ports to the M7
// accepted-request / completion protocol. The M5 core already decomposes
// word operands into low/high byte states; this adapter deliberately preserves
// that sequencing and emits one BIU byte transaction per core byte phase.
module biu_m7_legacy_data_bridge_8086 (
  input  logic clk, reset_n,
  input  logic hold,

  input  logic mem_req, mem_we,
  input  logic [19:0] mem_addr,
  input  logic [1:0] mem_segment,
  input  logic [7:0] mem_wdata,
  output logic [7:0] mem_rdata,
  output logic mem_ready,

  input  logic io_req, io_we,
  input  logic [15:0] io_addr,
  input  logic [7:0] io_wdata,
  output logic [7:0] io_rdata,
  output logic io_ready,

  output logic data_valid,
  input  logic data_ready,
  output logic [19:0] data_address,
  output logic data_write, data_is_io,
  output logic [1:0] data_segment_status,
  output logic data_word,
  output logic [7:0] data_wdata_low, data_wdata_high,
  input  logic data_response_valid,
  input  logic [7:0] data_rdata_low, data_rdata_high,

  output logic busy, protocol_error
);
  typedef enum logic [1:0] {IDLE, WAIT_RESPONSE} state_t;
  state_t state;
  logic owner_is_io;
  logic [19:0] held_address;
  logic held_write;
  logic [1:0] held_segment;
  logic [7:0] held_wdata;

  always_comb begin
    data_valid = 1'b0;
    data_address = 20'd0;
    data_write = 1'b0;
    data_is_io = 1'b0;
    data_segment_status = 2'b11;
    data_word = 1'b0;
    data_wdata_low = 8'd0;
    data_wdata_high = 8'd0;
    if (state == IDLE && !hold && (mem_req || io_req)) begin
      data_valid = 1'b1;
      data_address = mem_req ? mem_addr : {4'b0000, io_addr};
      data_write = mem_req ? mem_we : io_we;
      data_is_io = !mem_req;
      data_segment_status = mem_req ? mem_segment : 2'b11;
      data_wdata_low = mem_req ? mem_wdata : io_wdata;
    end else if (state == WAIT_RESPONSE) begin
      data_address = held_address;
      data_write = held_write;
      data_is_io = owner_is_io;
      data_segment_status = held_segment;
      data_wdata_low = held_wdata;
    end
    busy = (state != IDLE);
    mem_ready = (state == WAIT_RESPONSE) && !owner_is_io && data_response_valid;
    io_ready = (state == WAIT_RESPONSE) && owner_is_io && data_response_valid;
    mem_rdata = data_rdata_low;
    io_rdata = data_rdata_low;
  end

  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      state <= IDLE;
      owner_is_io <= 1'b0;
      held_address <= 20'd0;
      held_write <= 1'b0;
      held_segment <= 2'b11;
      held_wdata <= 8'd0;
      protocol_error <= 1'b0;
    end else begin
      if (state == IDLE) begin
        if (mem_req && io_req) protocol_error <= 1'b1;
        if (!hold && (mem_req || io_req) && data_ready) begin
          owner_is_io <= !mem_req;
          held_address <= mem_req ? mem_addr : {4'b0000, io_addr};
          held_write <= mem_req ? mem_we : io_we;
          held_segment <= mem_req ? mem_segment : 2'b11;
          held_wdata <= mem_req ? mem_wdata : io_wdata;
          state <= WAIT_RESPONSE;
        end
      end else if (data_response_valid) begin
        state <= IDLE;
      end
    end
  end
endmodule
