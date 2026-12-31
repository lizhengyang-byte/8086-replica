// Minimum-mode 8086 multiplexed-byte bus adapter.
// One request occupies T1,T2,T3,(Tw...),T4. Address is driven only during T1;
// read data is sampled in T3/Tw when READY is high. A changed request can start
// in T1 immediately after T4; otherwise the bus returns to IDLE.
module pin_bus_8086 (
 input logic clk,reset_n,
 input logic request,write_not_read,io_not_memory,
 input logic word_transfer,
 input logic [19:0] address,
 input logic [1:0] segment_status,
 input logic interrupt_enable,
 input logic [7:0] write_data,input logic [7:0] write_data_hi,
 output logic [7:0] read_data,read_data_hi,
 output logic ready,busy,
 output logic ale,bhe_n,
 inout wire [15:0] ad,
 output logic a16_s3,a17_s4,a18_s5,a19_s6,
 output logic m_io_n,dt_r_n,den_n,rd_n,wr_n,
 input logic bus_ready
);
 typedef enum logic [2:0] {IDLE,T1,T2,T3,TW,T4} state_t;
 state_t state;
 logic saved_write,saved_io,saved_word;
 logic [1:0] saved_segment;
 logic [19:0] saved_address;
 logic [7:0] saved_data,saved_data_hi;
 logic [15:0] ad_out;
 logic ad_output_enable;
 logic request_matches;
 logic [19:0] request_address;
 logic request_word;

 assign busy=(state!=IDLE);
 // BHE# is valid only in T1. The pin carries the always-high S7 status
 // during T2-T4 and in the idle state.
 assign bhe_n=((state!=T1)||(!saved_address[0]&&!saved_word));
 assign read_data=saved_address[0] ? ad[15:8] : ad[7:0];
 assign read_data_hi=ad[15:8];
 assign request_address={io_not_memory ? 4'h0 : address[19:16],address[15:0]};
 assign request_word=word_transfer && !address[0];
 assign request_matches=request && (write_not_read==saved_write) &&
                         (io_not_memory==saved_io) &&
                         (segment_status==saved_segment) &&
                         (request_word==saved_word) &&
                         (request_address==saved_address) &&
                         (!saved_write || ((write_data==saved_data) &&
                          (!saved_word || (write_data_hi==saved_data_hi))));
 assign ready=((state==T3)||(state==TW)) && bus_ready && request_matches;
 assign ad=ad_output_enable ? ad_out : 16'hzzzz;

 always_comb begin
  ale=1'b0;
  a16_s3=1'b0; a17_s4=1'b0; a18_s5=1'b0; a19_s6=1'b0;
  m_io_n=1'b1;
  dt_r_n=1'b0;
  den_n=1'b1;
  rd_n=1'b1;
  wr_n=1'b1;
  ad_output_enable=1'b0;
  ad_out=16'h0000;
  if(state!=IDLE) begin
   if(state==T1) begin
    a16_s3=saved_address[16]; a17_s4=saved_address[17];
    a18_s5=saved_address[18]; a19_s6=saved_address[19];
   end else if(!saved_io) begin
    a16_s3=saved_segment[0]; a17_s4=saved_segment[1];
   end
   if(state!=T1) a18_s5=interrupt_enable;
   m_io_n=!saved_io;
   dt_r_n=saved_write;
   den_n=!((state==T2)||(state==T3)||(state==TW)||(state==T4));
   if((state==T2)||(state==T3)||(state==TW)) begin
    rd_n=saved_write;
    wr_n=!saved_write;
   end
  end
  case(state)
   T1: begin
    ale=1'b1;
    ad_output_enable=1'b1;
    ad_out=saved_address[15:0];
   end
   T2,T3,TW,T4: if(saved_write) begin
    ad_output_enable=1'b1;
    if(saved_word) ad_out={saved_data_hi,saved_data};
    else if(saved_address[0]) ad_out={saved_data,8'h00};
    else ad_out={8'h00,saved_data};
   end
   default: ;
  endcase
 end

 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin
   state<=IDLE;
   saved_write<=1'b0; saved_io<=1'b0; saved_word<=1'b0;
   saved_segment<=2'b00;
   saved_address<=20'h00000; saved_data<=8'h00; saved_data_hi<=8'h00;
  end else begin
   case(state)
    IDLE: if(request) begin
     saved_write<=write_not_read;
     saved_io<=io_not_memory;
     saved_word<=request_word;
     saved_segment<=segment_status;
     saved_address<=request_address;
     saved_data<=write_data;
     saved_data_hi<=write_data_hi;
     state<=T1;
    end
    T1: state<=T2;
    T2: state<=T3;
    T3: if(bus_ready) state<=T4; else state<=TW;
    TW: if(bus_ready) state<=T4;
    T4: if(request && !request_matches) begin
     saved_write<=write_not_read;
     saved_io<=io_not_memory;
     saved_word<=request_word;
     saved_segment<=segment_status;
     saved_address<=request_address;
     saved_data<=write_data;
     saved_data_hi<=write_data_hi;
     state<=T1;
    end else state<=IDLE;
    default: state<=IDLE;
   endcase
  end
 end
endmodule
