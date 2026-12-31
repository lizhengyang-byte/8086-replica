// M7 BIU instruction-stream frontend: scheduler + six-byte EU queue.
// The external bus adapter returns one byte for byte requests, or low/high
// bytes for an aligned word request. EU consumption is a separate FIFO pop.
module biu_instruction_frontend_8086 #(
  parameter logic [15:0] RESET_IP = 16'h0000,
  parameter logic [3:0] EPOCH_WIDTH = 4
) (
  input logic clk, reset_n,
  input logic enable,
  input logic data_request_active,
  input logic hold,
  input logic flush,
  input logic [15:0] redirect_ip,
  input logic [15:0] cs,

  output logic fetch_valid,
  input logic fetch_ready,
  output logic [19:0] fetch_address,
  output logic fetch_word,

  input logic response_valid,
  input logic [7:0] response_low,
  input logic [7:0] response_high,

  input logic eu_pop,
  output logic [7:0] eu_data,
  output logic eu_empty,
  output logic eu_full,
  output logic [2:0] queue_count,
  output logic [15:0] fetch_ip,
  output logic [EPOCH_WIDTH-1:0] fetch_epoch,
  output logic fetch_inflight,
  output logic protocol_error
);
  logic queue_push;
  logic [1:0] queue_push_count;
  logic [7:0] queue_push_low, queue_push_high;
  logic queue_push_accepted;

  biu_prefetch_scheduler_8086 #(
    .RESET_IP(RESET_IP), .EPOCH_WIDTH(EPOCH_WIDTH)
  ) u_scheduler (
    .clk(clk), .reset_n(reset_n),
    .enable(enable), .data_request_active(data_request_active),
    .hold(hold), .flush(flush), .redirect_ip(redirect_ip), .cs(cs),
    .queue_count(queue_count),
    .fetch_valid(fetch_valid), .fetch_ready(fetch_ready),
    .fetch_address(fetch_address), .fetch_word(fetch_word),
    .response_valid(response_valid), .response_low(response_low),
    .response_high(response_high),
    .queue_push(queue_push), .queue_push_count(queue_push_count),
    .queue_push_low(queue_push_low), .queue_push_high(queue_push_high),
    .fetch_ip(fetch_ip), .fetch_epoch(fetch_epoch),
    .fetch_inflight(fetch_inflight)
  );

  prefetch_queue_6 u_queue (
    .clk(clk), .reset_n(reset_n), .flush(flush),
    .push_valid(queue_push), .push_count(queue_push_count),
    .push_data_low(queue_push_low), .push_data_high(queue_push_high),
    .push_accepted(queue_push_accepted),
    .pop(eu_pop), .pop_data(eu_data),
    .empty(eu_empty), .full(eu_full), .count(queue_count)
  );

  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n)
      protocol_error <= 1'b0;
    else if (flush)
      protocol_error <= 1'b0;
    else if (queue_push && !queue_push_accepted)
      protocol_error <= 1'b1;
  end
endmodule
