// M7 BIU instruction-prefetch scheduler.
// One outstanding fetch is tracked at a time. Aligned words are requested
// when two queue slots are free; odd addresses and near-full queues use bytes.
// Responses from an old redirect epoch are discarded.
module biu_prefetch_scheduler_8086 #(
  parameter logic [15:0] RESET_IP = 16'h0000,
  parameter logic [3:0] EPOCH_WIDTH = 4
) (
  input logic clk, reset_n, enable, data_request_active, hold, flush,
  input logic [15:0] redirect_ip, cs,
  input logic [2:0] queue_count,
  output logic fetch_valid,
  input logic fetch_ready,
  output logic [19:0] fetch_address,
  output logic fetch_word,
  input logic response_valid,
  input logic [7:0] response_low, response_high,
  output logic queue_push,
  output logic [1:0] queue_push_count,
  output logic [7:0] queue_push_low, queue_push_high,
  output logic [15:0] fetch_ip,
  output logic [EPOCH_WIDTH-1:0] fetch_epoch,
  output logic fetch_inflight
);
  logic [EPOCH_WIDTH-1:0] inflight_epoch;
  logic inflight_word;
  logic [1:0] inflight_bytes;

  always_comb begin
    fetch_valid = 1'b0;
    fetch_address = {cs,4'b0000} + {4'b0000,fetch_ip};
    fetch_word = 1'b0;
    if (reset_n && enable && !data_request_active && !hold &&
        !flush && !fetch_inflight && (queue_count < 3'd6)) begin
      fetch_valid = 1'b1;
      fetch_word = !fetch_ip[0] && (queue_count <= 3'd4);
    end

    queue_push = 1'b0;
    queue_push_count = 2'd0;
    queue_push_low = response_low;
    queue_push_high = response_high;
    if (response_valid && fetch_inflight && !flush &&
        (inflight_epoch == fetch_epoch)) begin
      queue_push = 1'b1;
      queue_push_count = inflight_bytes;
    end
  end

  always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
      fetch_ip <= RESET_IP;
      fetch_epoch <= '0;
      fetch_inflight <= 1'b0;
      inflight_epoch <= '0;
      inflight_word <= 1'b0;
      inflight_bytes <= 2'd0;
    end else begin
      if (flush) begin
        fetch_ip <= redirect_ip;
        fetch_epoch <= fetch_epoch + {{(EPOCH_WIDTH-1){1'b0}},1'b1};
      end
      if (fetch_valid && fetch_ready) begin
        fetch_inflight <= 1'b1;
        inflight_epoch <= fetch_epoch;
        inflight_word <= fetch_word;
        inflight_bytes <= fetch_word ? 2'd2 : 2'd1;
        if (!flush)
          fetch_ip <= fetch_ip + (fetch_word ? 16'd2 : 16'd1);
      end
      if (response_valid && fetch_inflight) begin
        fetch_inflight <= 1'b0;
        inflight_word <= 1'b0;
        inflight_bytes <= 2'd0;
      end
    end
  end
endmodule
