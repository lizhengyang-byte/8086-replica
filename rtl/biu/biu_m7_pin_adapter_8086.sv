// Transaction-level M7 BIU to physical minimum-mode 8086 bus adapter.
// Request acceptance occurs when the pin bus is idle. The request is latched
// and held stable through T1..T4; response_valid pulses in T3/Tw when READY.
module biu_m7_pin_adapter_8086 (
  input logic clk, reset_n,
  input logic request_valid,
  output logic request_ready,
  input logic [19:0] request_address,
  input logic request_write, request_io, request_word,
  input logic [1:0] request_segment_status,
  input logic interrupt_enable,
  input logic [7:0] request_wdata_low, request_wdata_high,
  output logic response_valid,
  output logic [7:0] response_rdata_low, response_rdata_high,
  input logic ready,

  output logic ale, bhe_n,
  inout wire [15:0] ad,
  output logic a16_s3,a17_s4,a18_s5,a19_s6,
  output logic m_io_n,dt_r_n,den_n,rd_n,wr_n,
  output logic busy
);
  logic pin_request_active, pin_ready;
  logic pin_busy;
  logic saved_write, saved_io, saved_word;
  logic [19:0] saved_address;
  logic [1:0] saved_segment_status;
  logic [7:0] saved_wdata_low, saved_wdata_high;
  logic [7:0] pin_rdata_low, pin_rdata_high;

  assign request_ready = !pin_request_active && !pin_busy;
  assign response_valid = pin_ready;
  assign response_rdata_low = pin_rdata_low;
  assign response_rdata_high = pin_rdata_high;
  assign busy = pin_busy || pin_request_active;

  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      pin_request_active <= 1'b0;
      saved_write <= 1'b0;
      saved_io <= 1'b0;
      saved_word <= 1'b0;
      saved_address <= 20'h00000;
      saved_segment_status <= 2'b00;
      saved_wdata_low <= 8'h00;
      saved_wdata_high <= 8'h00;
    end else begin
      if (request_valid && request_ready) begin
        pin_request_active <= 1'b1;
        saved_write <= request_write;
        saved_io <= request_io;
        saved_word <= request_word;
        saved_address <= request_address;
        saved_segment_status <= request_segment_status;
        saved_wdata_low <= request_wdata_low;
        saved_wdata_high <= request_wdata_high;
      end
      if (pin_ready)
        pin_request_active <= 1'b0;
    end
  end

  pin_bus_8086 u_pin_bus (
    .clk(clk), .reset_n(reset_n),
    .request(pin_request_active),
    .write_not_read(saved_write), .io_not_memory(saved_io),
    .word_transfer(saved_word), .address(saved_address),
    .segment_status(saved_segment_status),
    .interrupt_enable(interrupt_enable),
    .write_data(saved_wdata_low), .write_data_hi(saved_wdata_high),
    .read_data(pin_rdata_low), .read_data_hi(pin_rdata_high),
    .ready(pin_ready), .busy(pin_busy),
    .ale(ale), .bhe_n(bhe_n), .ad(ad),
    .a16_s3(a16_s3), .a17_s4(a17_s4),
    .a18_s5(a18_s5), .a19_s6(a19_s6),
    .m_io_n(m_io_n), .dt_r_n(dt_r_n), .den_n(den_n),
    .rd_n(rd_n), .wr_n(wr_n), .bus_ready(ready)
  );
endmodule
