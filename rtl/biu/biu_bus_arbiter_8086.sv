// M7 single-outstanding BIU bus arbiter.
// EU data/I/O requests have priority over new speculative instruction fetches.
// Once a request is accepted, its bus transaction completes before ownership
// can move to the other requester.
module biu_bus_arbiter_8086 (
  input logic clk, reset_n, hold, lock,

  input logic data_valid,
  output logic data_ready,
  input logic [19:0] data_address,
  input logic data_write,
  input logic data_is_io,
  input logic [1:0] data_segment_status,
  input logic data_word,
  input logic [7:0] data_wdata_low, data_wdata_high,

  input logic fetch_valid,
  output logic fetch_ready,
  input logic [19:0] fetch_address,
  input logic fetch_word,

  output logic bus_valid,
  input logic bus_ready,
  output logic [19:0] bus_address,
  output logic bus_write,
  output logic bus_is_io,
  output logic [1:0] bus_segment_status,
  output logic bus_word,
  output logic [7:0] bus_wdata_low, bus_wdata_high,

  input logic bus_response_valid,
  input logic [7:0] bus_rdata_low, bus_rdata_high,
  output logic data_response_valid,
  output logic [7:0] data_rdata_low, data_rdata_high,
  output logic fetch_response_valid,
  output logic [7:0] fetch_rdata_low, fetch_rdata_high,

  output logic transaction_inflight,
  output logic inflight_is_fetch
);
  logic grant_data, grant_fetch;

  always_comb begin
    // HOLD prevents speculative fetches, but an in-progress EU memory/I/O
    // operation must finish before the core can assert HLDA.
    grant_data = !transaction_inflight && data_valid;
    grant_fetch = !transaction_inflight && !hold && !lock && !data_valid && fetch_valid;

    bus_valid = grant_data || grant_fetch;
    bus_address = grant_data ? data_address : fetch_address;
    bus_write = grant_data ? data_write : 1'b0;
    bus_is_io = grant_data && data_is_io;
    bus_segment_status = grant_data ? data_segment_status : 2'b10;
    bus_word = grant_data ? data_word : fetch_word;
    bus_wdata_low = grant_data ? data_wdata_low : 8'h00;
    bus_wdata_high = grant_data ? data_wdata_high : 8'h00;

    data_ready = grant_data && bus_ready;
    fetch_ready = grant_fetch && bus_ready;

    data_response_valid = bus_response_valid && transaction_inflight &&
                          !inflight_is_fetch;
    fetch_response_valid = bus_response_valid && transaction_inflight &&
                           inflight_is_fetch;
    data_rdata_low = bus_rdata_low;
    data_rdata_high = bus_rdata_high;
    fetch_rdata_low = bus_rdata_low;
    fetch_rdata_high = bus_rdata_high;
  end

  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      transaction_inflight <= 1'b0;
      inflight_is_fetch <= 1'b0;
    end else begin
      if (bus_valid && bus_ready) begin
        transaction_inflight <= 1'b1;
        inflight_is_fetch <= grant_fetch;
      end
      if (bus_response_valid && transaction_inflight)
        transaction_inflight <= 1'b0;
    end
  end
endmodule
