// 8086 architectural core with a minimum-mode multiplexed bus interface.
// Memory and I/O requests are bridged to ALE/AD/BHE# bus cycles. INTR uses
// two full INTA# bus cycles and takes the vector from AD[7:0] in the second.
module cpu8086_pin #(
 parameter logic [15:0] RESET_CS = 16'hffff
) (
 input logic clk,reset_n,
 output logic ale,bhe_n,
 inout wire [15:0] ad,
 output logic a16_s3,a17_s4,a18_s5,a19_s6,
 output logic m_io_n,dt_r_n,den_n,rd_n,wr_n,
 input logic ready,
 input logic intr,nmi,hold,test_n,
 output logic hlda,inta_n,lock_n,
 output logic halted,illegal_opcode,
 output logic [15:0] ax,bx,cx,dx,sp,bp,si,di,
 output logic [15:0] ip,cs,ds,ss,es,flags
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
 logic bridge_req,bridge_we,bridge_io,bridge_ready,bridge_busy;
 logic [19:0] bridge_address;
 logic [1:0] selected_segment_status,bridge_segment_status;
 logic bridge_word;
 logic [7:0] bridge_wdata,bridge_wdata_hi,bridge_rdata,bridge_rdata_hi;
 logic selected_req,selected_we,selected_io,selected_word_access;
 logic selected_word_second;
 logic [19:0] selected_address;
 logic [7:0] selected_wdata;
 logic word_read_cache_hit,word_write_first,word_write_bridge;
 logic word_read_cache_valid,word_read_cache_io;
 logic [19:0] word_read_cache_address;
 logic [7:0] word_read_cache_hi;
 logic word_write_buffer_valid,word_write_buffer_io;
 logic [19:0] word_write_buffer_address;
 logic [7:0] word_write_buffer_low;
 logic [1:0] word_write_buffer_segment;
logic bus_ale,bus_bhe_n,bus_a16_s3,bus_a17_s4,bus_a18_s5,bus_a19_s6;
logic bus_m_io_n,bus_dt_r_n,bus_den_n,bus_rd_n,bus_wr_n;
logic core_inta_n,inta_active;
logic core_hlda,core_bus_lock;
logic inta_cycle_active,inta_cycle_ale,inta_cycle_den_n;
logic inta_cycle_inta_n,inta_cycle_ready,inta_cycle_first;
 logic [7:0] intr_vector;

 assign inta_active=!core_inta_n;
 assign intr_vector=inta_active ? ad[7:0] : 8'h00;
 assign inta_n=inta_cycle_active ? inta_cycle_inta_n : 1'b1;
 assign lock_n=!core_bus_lock;
 assign hlda=core_hlda && !bridge_busy && !inta_cycle_active;

 always_comb begin
  ale=bus_ale; bhe_n=bus_bhe_n;
  a16_s3=bus_a16_s3; a17_s4=bus_a17_s4;
  a18_s5=bus_a18_s5; a19_s6=bus_a19_s6;
  m_io_n=bus_m_io_n; dt_r_n=bus_dt_r_n; den_n=bus_den_n;
  rd_n=bus_rd_n; wr_n=bus_wr_n;
  if(hlda) begin
   ale=1'bz; bhe_n=1'bz;
   a16_s3=1'bz; a17_s4=1'bz; a18_s5=1'bz; a19_s6=1'bz;
   m_io_n=1'bz; dt_r_n=1'bz; den_n=1'bz;
   rd_n=1'bz; wr_n=1'bz;
  end else if(inta_cycle_active) begin
   ale=inta_cycle_ale;
   bhe_n=(inta_cycle_first && inta_cycle_ale) ? 1'b0 : 1'b1;
   a16_s3=1'b0; a17_s4=1'b0; a18_s5=1'b0; a19_s6=1'b0;
   m_io_n=1'b0; dt_r_n=1'b0; den_n=inta_cycle_den_n;
   rd_n=1'b1; wr_n=1'b1;
  end
 end

 always_comb begin
  selected_req=1'b0; selected_we=1'b0; selected_io=1'b0;
  selected_address=20'h00000; selected_wdata=8'h00;
  selected_segment_status=2'b00;
  selected_word_access=1'b0; selected_word_second=1'b0;
  if(mem_req) begin
   selected_req=1'b1;
   selected_we=mem_we;
   selected_address=mem_addr;
   selected_segment_status=mem_segment;
   selected_wdata=mem_wdata;
   selected_word_access=mem_word_access;
   selected_word_second=mem_word_second;
  end else if(io_req) begin
   selected_req=1'b1;
   selected_we=io_we;
   selected_io=1'b1;
   selected_address={4'h0,io_addr};
   selected_segment_status=2'b00;
   selected_wdata=io_wdata;
   selected_word_access=io_word_access;
   selected_word_second=io_word_second;
  end
 end

 always_comb begin
  word_read_cache_hit=1'b0;
  word_write_first=1'b0;
  word_write_bridge=1'b0;
  if(selected_req) begin
   if(!selected_we && selected_word_access && selected_word_second &&
      word_read_cache_valid && (selected_io==word_read_cache_io) &&
      (selected_address==(word_read_cache_io ?
       {4'h0,word_read_cache_address[15:0]+16'd1} :
       word_read_cache_address+20'd1)))
    word_read_cache_hit=1'b1;
   if(selected_we && selected_word_access && !selected_word_second &&
      !selected_address[0] && !word_write_buffer_valid)
    word_write_first=1'b1;
   if(selected_we && selected_word_access && selected_word_second &&
      word_write_buffer_valid && (selected_io==word_write_buffer_io) &&
      (selected_address==(word_write_buffer_io ?
       {4'h0,word_write_buffer_address[15:0]+16'd1} :
       word_write_buffer_address+20'd1)))
    word_write_bridge=1'b1;
  end
 end

 always_comb begin
  bridge_req=1'b0; bridge_we=1'b0; bridge_io=1'b0; bridge_word=1'b0;
  bridge_address=20'h00000; bridge_wdata=8'h00; bridge_wdata_hi=8'h00;
  bridge_segment_status=2'b00;
  if(selected_req) begin
   if(!word_read_cache_hit && !word_write_first) begin
    bridge_req=1'b1;
    bridge_we=selected_we;
    bridge_io=selected_io;
    bridge_segment_status=selected_segment_status;
    if(word_write_bridge) begin
     bridge_address=word_write_buffer_address;
     bridge_segment_status=word_write_buffer_segment;
     bridge_word=1'b1;
     bridge_wdata=word_write_buffer_low;
     bridge_wdata_hi=selected_wdata;
    end else begin
     bridge_address=selected_address;
     bridge_word=selected_word_access && !selected_word_second &&
                 !selected_address[0];
     bridge_wdata=selected_wdata;
     bridge_wdata_hi=8'h00;
    end
   end
  end
 end

 assign mem_ready=mem_req ?
                  (word_write_first || word_read_cache_hit || bridge_ready) : 1'b0;
 assign io_ready=inta_active ? inta_cycle_ready :
                 (io_req ? (word_write_first || word_read_cache_hit || bridge_ready) : 1'b0);
 assign mem_rdata=word_read_cache_hit ? word_read_cache_hi : bridge_rdata;
 assign io_rdata=word_read_cache_hit ? word_read_cache_hi : bridge_rdata;

 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin
   word_read_cache_valid<=1'b0; word_read_cache_io<=1'b0;
   word_read_cache_address<=20'h00000; word_read_cache_hi<=8'h00;
   word_write_buffer_valid<=1'b0; word_write_buffer_io<=1'b0;
   word_write_buffer_address<=20'h00000; word_write_buffer_low<=8'h00;
   word_write_buffer_segment<=2'b00;
  end else begin
   if(word_read_cache_hit) word_read_cache_valid<=1'b0;
   if(selected_req && !selected_we && selected_word_access &&
      !selected_word_second && !selected_address[0] && bridge_ready) begin
    word_read_cache_valid<=1'b1;
    word_read_cache_io<=selected_io;
    word_read_cache_address<=selected_address;
    word_read_cache_hi<=bridge_rdata_hi;
   end
   if(word_write_bridge && bridge_ready) word_write_buffer_valid<=1'b0;
   if(word_write_first) begin
    word_write_buffer_valid<=1'b1;
    word_write_buffer_io<=selected_io;
    word_write_buffer_address<=selected_address;
    word_write_buffer_low<=selected_wdata;
    word_write_buffer_segment<=selected_segment_status;
   end
  end
 end

 pin_bus_8086 u_bus (
  .clk(clk),.reset_n(reset_n),
  .request(bridge_req),.write_not_read(bridge_we),
  .io_not_memory(bridge_io),.word_transfer(bridge_word),
  .address(bridge_address),.segment_status(bridge_segment_status),
  .interrupt_enable(flags[9]),
  .write_data(bridge_wdata),
  .write_data_hi(bridge_wdata_hi),
  .read_data(bridge_rdata),.read_data_hi(bridge_rdata_hi),
  .ready(bridge_ready),.busy(bridge_busy),
  .ale(bus_ale),.bhe_n(bus_bhe_n),.ad(ad),
  .a16_s3(bus_a16_s3),.a17_s4(bus_a17_s4),
  .a18_s5(bus_a18_s5),.a19_s6(bus_a19_s6),
  .m_io_n(bus_m_io_n),.dt_r_n(bus_dt_r_n),.den_n(bus_den_n),
  .rd_n(bus_rd_n),.wr_n(bus_wr_n),
  .bus_ready(ready)
 );

 inta_cycle_8086 u_inta (
  .clk(clk),.reset_n(reset_n),.start(inta_active),
  .ready(ready),.bridge_busy(bridge_busy),
  .core_ready(inta_cycle_ready),.active(inta_cycle_active),
  .ale(inta_cycle_ale),.den_n(inta_cycle_den_n),
   .inta_n(inta_cycle_inta_n),.first_cycle(inta_cycle_first)
 );

 cpu8086_m5 #(.RESET_CS(RESET_CS)) u_core (
  .clk(clk),.reset_n(reset_n),
  .biu_external_enable(1'b0),.biu_queue_data(8'h00),.biu_queue_empty(1'b1),
  .biu_queue_pop(),.biu_flush(),.biu_redirect_ip(),.biu_redirect_cs(),
  .mem_req(mem_req),.mem_we(mem_we),.mem_addr(mem_addr),
  .mem_segment(mem_segment),
  .mem_wdata(mem_wdata),.mem_rdata(mem_rdata),.mem_ready(mem_ready),
  .mem_word_access(mem_word_access),.mem_word_second(mem_word_second),
  .io_req(io_req),.io_we(io_we),.io_addr(io_addr),
  .io_wdata(io_wdata),.io_rdata(io_rdata),.io_ready(io_ready),
  .io_word_access(io_word_access),.io_word_second(io_word_second),
  .intr(intr),.nmi(nmi),.test_n(test_n),.intr_vector(intr_vector),
  .hold(hold),.hlda(core_hlda),.inta_n(core_inta_n),
  .bus_lock(core_bus_lock),
  .halted(halted),.illegal_opcode(illegal_opcode),
  .ax(ax),.bx(bx),.cx(cx),.dx(dx),.sp(sp),.bp(bp),.si(si),.di(di),
  .ip(ip),.cs(cs),.ds(ds),.ss(ss),.es(es),.flags(flags)
 );
endmodule
