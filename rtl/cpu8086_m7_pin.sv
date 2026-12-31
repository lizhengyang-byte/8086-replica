// Integrated M7 CPU: M5 execution core, external six-byte BIU queue,
// legacy operand-request bridge, and the minimum-mode physical BIU bus.
// The only remaining compatibility behavior is inside the EU's byte-phase
// operand sequencing; instruction fetch is owned by the M7 BIU.
module cpu8086_m7_pin #(
  parameter logic [15:0] RESET_CS = 16'hffff
) (
  input logic clk, reset_n,
  output logic ale, bhe_n,
  inout wire [15:0] ad,
  output logic a16_s3,a17_s4,a18_s5,a19_s6,
  output logic m_io_n,dt_r_n,den_n,rd_n,wr_n,
  input logic ready,
  input logic intr,nmi,hold,test_n,
  output logic hlda,inta_n,lock_n,
  output logic halted,illegal_opcode,protocol_error,
  output logic [15:0] ax,bx,cx,dx,sp,bp,si,di,
  output logic [15:0] ip,cs,ds,ss,es,flags,
  output logic [15:0] fetch_ip,
  output logic [2:0] queue_count,
  output logic bus_busy
);
  logic mem_req,mem_we,mem_ready;
  logic [19:0] mem_addr;
  logic [1:0] mem_segment;
  logic [7:0] mem_wdata,mem_rdata;
  logic mem_word_access,mem_word_second;
  logic io_req,io_we,io_ready;
  logic [15:0] io_addr;
  logic [7:0] io_wdata,io_rdata;
  logic io_word_access,io_word_second;
  logic core_hlda,core_bus_lock,core_inta_n;
  logic [7:0] intr_vector;
  logic [7:0] eu_queue_data;
  logic eu_queue_empty,eu_queue_full,eu_queue_pop;
  logic biu_flush;
  logic [15:0] biu_redirect_ip,biu_redirect_cs;
  logic data_valid,data_ready,data_write,data_is_io,data_word;
  logic [19:0] data_address;
  logic [1:0] data_segment_status;
  logic [7:0] data_wdata_low,data_wdata_high;
  logic data_response_valid;
  logic [7:0] data_rdata_low,data_rdata_high;
  logic bridge_mem_ready,bridge_io_ready,bridge_busy,bridge_error;
  logic [7:0] bridge_mem_rdata,bridge_io_rdata;
  logic biu_error;
  logic physical_enable,biu_hold;
  logic inta_active,core_inta_active,inta_ale,inta_den_n,inta_signal_n,inta_first;
  logic inta_core_ready;
  logic bus_ale,bus_bhe_n,bus_a16_s3,bus_a17_s4,bus_a18_s5,bus_a19_s6;
  logic bus_m_io_n,bus_dt_r_n,bus_den_n,bus_rd_n,bus_wr_n;

  assign core_inta_active = !core_inta_n;
  assign physical_enable = !(core_inta_active || inta_active);
  // HOLD is deferred across LOCK and the complete two-cycle INTA sequence.
  assign biu_hold = hold && !core_bus_lock && !core_inta_active && !inta_active;
  assign intr_vector = inta_active ? ad[7:0] : 8'h00;
  assign mem_ready = bridge_mem_ready;
  assign io_ready = inta_active ? inta_core_ready : bridge_io_ready;
  assign mem_rdata = bridge_mem_rdata;
  assign io_rdata = bridge_io_rdata;
  assign hlda = core_hlda && !bridge_busy && !bus_busy && !core_inta_active && !inta_active;
  assign lock_n = !core_bus_lock;
  assign inta_n = inta_active ? inta_signal_n : 1'b1;
  assign protocol_error = biu_error || bridge_error;

  cpu8086_m5 #(.RESET_CS(RESET_CS)) u_eu (
    .clk(clk), .reset_n(reset_n),
    .biu_external_enable(1'b1),
    .biu_queue_data(eu_queue_data), .biu_queue_empty(eu_queue_empty),
    .biu_queue_pop(eu_queue_pop), .biu_flush(biu_flush),
    .biu_redirect_ip(biu_redirect_ip), .biu_redirect_cs(biu_redirect_cs),
    .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr),
    .mem_segment(mem_segment), .mem_wdata(mem_wdata),
    .mem_rdata(mem_rdata), .mem_ready(mem_ready),
    .mem_word_access(mem_word_access), .mem_word_second(mem_word_second),
    .io_req(io_req), .io_we(io_we), .io_addr(io_addr),
    .io_wdata(io_wdata), .io_rdata(io_rdata), .io_ready(io_ready),
    .io_word_access(io_word_access), .io_word_second(io_word_second),
    .intr(intr), .nmi(nmi), .test_n(test_n), .intr_vector(intr_vector),
    .hold(hold), .hlda(core_hlda), .inta_n(core_inta_n),
    .bus_lock(core_bus_lock),
    .halted(halted), .illegal_opcode(illegal_opcode),
    .ax(ax), .bx(bx), .cx(cx), .dx(dx), .sp(sp), .bp(bp), .si(si), .di(di),
    .ip(ip), .cs(cs), .ds(ds), .ss(ss), .es(es), .flags(flags)
  );

  biu_m7_legacy_data_bridge_8086 u_data_bridge (
    .clk(clk), .reset_n(reset_n), .hold(biu_hold),
    .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr),
    .mem_segment(mem_segment), .mem_wdata(mem_wdata),
    .mem_rdata(bridge_mem_rdata), .mem_ready(bridge_mem_ready),
    .io_req(io_req), .io_we(io_we), .io_addr(io_addr),
    .io_wdata(io_wdata), .io_rdata(bridge_io_rdata),
    .io_ready(bridge_io_ready),
    .data_valid(data_valid), .data_ready(data_ready),
    .data_address(data_address), .data_write(data_write),
    .data_is_io(data_is_io), .data_segment_status(data_segment_status),
    .data_word(data_word), .data_wdata_low(data_wdata_low),
    .data_wdata_high(data_wdata_high),
    .data_response_valid(data_response_valid),
    .data_rdata_low(data_rdata_low), .data_rdata_high(data_rdata_high),
    .busy(bridge_busy), .protocol_error(bridge_error)
  );

  biu_m7_physical_8086 #(.RESET_IP(16'h0000)) u_biu (
    .clk(clk), .reset_n(reset_n),
    .enable(physical_enable), .hold(biu_hold), .lock(core_bus_lock),
    .flush(biu_flush), .redirect_ip(biu_redirect_ip), .cs(biu_redirect_cs),
    .interrupt_enable(flags[9]),
    .data_valid(data_valid), .data_ready(data_ready),
    .data_address(data_address), .data_write(data_write),
    .data_is_io(data_is_io), .data_segment_status(data_segment_status),
    .data_word(data_word), .data_wdata_low(data_wdata_low),
    .data_wdata_high(data_wdata_high),
    .data_response_valid(data_response_valid),
    .data_rdata_low(data_rdata_low), .data_rdata_high(data_rdata_high),
    .eu_pop(eu_queue_pop), .eu_data(eu_queue_data),
    .eu_empty(eu_queue_empty), .eu_full(eu_queue_full),
    .queue_count(queue_count), .fetch_ip(fetch_ip), .fetch_epoch(),
    .fetch_inflight(), .protocol_error(biu_error),
    .ale(bus_ale), .bhe_n(bus_bhe_n), .ad(ad),
    .a16_s3(bus_a16_s3), .a17_s4(bus_a17_s4),
    .a18_s5(bus_a18_s5), .a19_s6(bus_a19_s6),
    .m_io_n(bus_m_io_n), .dt_r_n(bus_dt_r_n), .den_n(bus_den_n),
    .rd_n(bus_rd_n), .wr_n(bus_wr_n), .ready(ready), .bus_busy(bus_busy)
  );

  inta_cycle_8086 u_inta (
    .clk(clk), .reset_n(reset_n), .start(core_inta_active),
    .ready(ready), .bridge_busy(bridge_busy || bus_busy),
    .core_ready(inta_core_ready), .active(inta_active), .ale(inta_ale),
    .den_n(inta_den_n), .inta_n(inta_signal_n), .first_cycle(inta_first)
  );

  always_comb begin
    ale=bus_ale; bhe_n=bus_bhe_n;
    a16_s3=bus_a16_s3; a17_s4=bus_a17_s4;
    a18_s5=bus_a18_s5; a19_s6=bus_a19_s6;
    m_io_n=bus_m_io_n; dt_r_n=bus_dt_r_n; den_n=bus_den_n;
    rd_n=bus_rd_n; wr_n=bus_wr_n;
    if (inta_active) begin
      ale=inta_ale;
      bhe_n=(inta_first && inta_ale) ? 1'b0 : 1'b1;
      a16_s3=1'b0; a17_s4=1'b0; a18_s5=1'b0; a19_s6=1'b0;
      m_io_n=1'b0; dt_r_n=1'b0; den_n=inta_den_n;
      rd_n=1'b1; wr_n=1'b1;
    end
    if (hlda) begin
      ale=1'bz; bhe_n=1'bz;
      a16_s3=1'bz; a17_s4=1'bz; a18_s5=1'bz; a19_s6=1'bz;
      m_io_n=1'bz; dt_r_n=1'bz; den_n=1'bz;
      rd_n=1'bz; wr_n=1'bz;
    end
  end
endmodule
