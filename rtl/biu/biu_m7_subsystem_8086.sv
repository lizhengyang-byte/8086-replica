// M7 BIU subsystem: instruction prefetch, EU queue, data arbitration,
// and a transaction-level external bus request/response boundary.
module biu_m7_subsystem_8086 #(
  parameter logic [15:0] RESET_IP = 16'h0000,
  parameter logic [3:0] EPOCH_WIDTH = 4
) (
  input logic clk, reset_n,
  input logic enable, hold, lock,
  input logic flush,
  input logic [15:0] redirect_ip, cs,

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
  output logic fetch_inflight,
  output logic protocol_error,

  output logic bus_valid,
  input logic bus_ready,
  output logic [19:0] bus_address,
  output logic bus_write, bus_is_io,
  output logic [1:0] bus_segment_status,
  output logic bus_word,
  output logic [7:0] bus_wdata_low, bus_wdata_high,
  input logic bus_response_valid,
  input logic [7:0] bus_rdata_low, bus_rdata_high,
  output logic bus_transaction_inflight
);
  logic fetch_valid, fetch_ready, fetch_word;
  logic [19:0] fetch_address;
  logic fetch_response_valid;
  logic [7:0] fetch_rdata_low, fetch_rdata_high;
  logic arbiter_fetch_ready;
  logic arbiter_data_ready;
  logic [7:0] unused_fetch_low, unused_fetch_high;

  biu_instruction_frontend_8086 #(
    .RESET_IP(RESET_IP), .EPOCH_WIDTH(EPOCH_WIDTH)
  ) u_frontend (
    .clk(clk), .reset_n(reset_n), .enable(enable),
    .data_request_active(data_valid), .hold(hold),
    .flush(flush), .redirect_ip(redirect_ip), .cs(cs),
    .fetch_valid(fetch_valid), .fetch_ready(fetch_ready),
    .fetch_address(fetch_address), .fetch_word(fetch_word),
    .response_valid(fetch_response_valid),
    .response_low(fetch_rdata_low), .response_high(fetch_rdata_high),
    .eu_pop(eu_pop), .eu_data(eu_data),
    .eu_empty(eu_empty), .eu_full(eu_full), .queue_count(queue_count),
    .fetch_ip(fetch_ip), .fetch_epoch(fetch_epoch),
    .fetch_inflight(fetch_inflight), .protocol_error(protocol_error)
  );

  biu_bus_arbiter_8086 u_arbiter (
    .clk(clk), .reset_n(reset_n), .hold(hold), .lock(lock),
    .data_valid(data_valid), .data_ready(data_ready),
    .data_address(data_address), .data_write(data_write),
    .data_is_io(data_is_io), .data_segment_status(data_segment_status),
    .data_word(data_word), .data_wdata_low(data_wdata_low),
    .data_wdata_high(data_wdata_high),
    .fetch_valid(fetch_valid), .fetch_ready(fetch_ready),
    .fetch_address(fetch_address), .fetch_word(fetch_word),
    .bus_valid(bus_valid), .bus_ready(bus_ready),
    .bus_address(bus_address), .bus_write(bus_write),
    .bus_is_io(bus_is_io), .bus_segment_status(bus_segment_status),
    .bus_word(bus_word), .bus_wdata_low(bus_wdata_low),
    .bus_wdata_high(bus_wdata_high),
    .bus_response_valid(bus_response_valid),
    .bus_rdata_low(bus_rdata_low), .bus_rdata_high(bus_rdata_high),
    .data_response_valid(data_response_valid),
    .data_rdata_low(data_rdata_low), .data_rdata_high(data_rdata_high),
    .fetch_response_valid(fetch_response_valid),
    .fetch_rdata_low(fetch_rdata_low), .fetch_rdata_high(fetch_rdata_high),
    .transaction_inflight(bus_transaction_inflight),
    .inflight_is_fetch()
  );
endmodule
