// Complete M7 BIU path from EU request/queue ports to the minimum-mode pins.
module biu_m7_physical_8086 #(
  parameter logic [15:0] RESET_IP = 16'h0000,
  parameter logic [3:0] EPOCH_WIDTH = 4
) (
  input logic clk, reset_n,
  input logic enable, hold, lock, flush,
  input logic [15:0] redirect_ip, cs,
  input logic interrupt_enable,

  input logic data_valid,
  output logic data_ready,
  input logic [19:0] data_address,
  input logic data_write, data_is_io,
  input logic [1:0] data_segment_status,
  input logic data_word,
  input logic [7:0] data_wdata_low, data_wdata_high,
  output logic data_response_valid,
  output logic [7:0] data_rdata_low, data_rdata_high,

  input logic eu_pop,
  output logic [7:0] eu_data,
  output logic eu_empty, eu_full,
  output logic [2:0] queue_count,
  output logic [15:0] fetch_ip,
  output logic [EPOCH_WIDTH-1:0] fetch_epoch,
  output logic fetch_inflight, protocol_error,

  output logic ale, bhe_n,
  inout wire [15:0] ad,
  output logic a16_s3,a17_s4,a18_s5,a19_s6,
  output logic m_io_n,dt_r_n,den_n,rd_n,wr_n,
  input logic ready,
  output logic bus_busy
);
  logic bus_valid,bus_ready,bus_write,bus_is_io,bus_word;
  logic [19:0] bus_address;
  logic [1:0] bus_segment_status;
  logic [7:0] bus_wdata_low,bus_wdata_high;
  logic bus_response_valid;
  logic [7:0] bus_rdata_low,bus_rdata_high;
  logic bus_transaction_inflight;

  biu_m7_subsystem_8086 #(
    .RESET_IP(RESET_IP), .EPOCH_WIDTH(EPOCH_WIDTH)
  ) u_biu (
    .clk(clk), .reset_n(reset_n), .enable(enable), .hold(hold), .lock(lock),
    .flush(flush), .redirect_ip(redirect_ip), .cs(cs),
    .data_valid(data_valid), .data_ready(data_ready),
    .data_address(data_address), .data_write(data_write),
    .data_is_io(data_is_io), .data_segment_status(data_segment_status),
    .data_word(data_word), .data_wdata_low(data_wdata_low),
    .data_wdata_high(data_wdata_high),
    .data_response_valid(data_response_valid),
    .data_rdata_low(data_rdata_low), .data_rdata_high(data_rdata_high),
    .eu_pop(eu_pop), .eu_data(eu_data), .eu_empty(eu_empty),
    .eu_full(eu_full), .queue_count(queue_count),
    .fetch_ip(fetch_ip), .fetch_epoch(fetch_epoch),
    .fetch_inflight(fetch_inflight), .protocol_error(protocol_error),
    .bus_valid(bus_valid), .bus_ready(bus_ready),
    .bus_address(bus_address), .bus_write(bus_write),
    .bus_is_io(bus_is_io), .bus_segment_status(bus_segment_status),
    .bus_word(bus_word), .bus_wdata_low(bus_wdata_low),
    .bus_wdata_high(bus_wdata_high),
    .bus_response_valid(bus_response_valid),
    .bus_rdata_low(bus_rdata_low), .bus_rdata_high(bus_rdata_high),
    .bus_transaction_inflight(bus_transaction_inflight)
  );

  biu_m7_pin_adapter_8086 u_pin_adapter (
    .clk(clk), .reset_n(reset_n),
    .request_valid(bus_valid), .request_ready(bus_ready),
    .request_address(bus_address), .request_write(bus_write),
    .request_io(bus_is_io), .request_word(bus_word),
    .request_segment_status(bus_segment_status),
    .interrupt_enable(interrupt_enable),
    .request_wdata_low(bus_wdata_low),
    .request_wdata_high(bus_wdata_high),
    .response_valid(bus_response_valid),
    .response_rdata_low(bus_rdata_low),
    .response_rdata_high(bus_rdata_high),
    .ready(ready),
    .ale(ale), .bhe_n(bhe_n), .ad(ad),
    .a16_s3(a16_s3), .a17_s4(a17_s4),
    .a18_s5(a18_s5), .a19_s6(a19_s6),
    .m_io_n(m_io_n), .dt_r_n(dt_r_n), .den_n(den_n),
    .rd_n(rd_n), .wr_n(wr_n), .busy(bus_busy)
  );
endmodule
