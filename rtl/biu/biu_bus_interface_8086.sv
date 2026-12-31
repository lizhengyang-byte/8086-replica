module biu_bus_interface_8086 (
 input logic clk,reset_n,start,
 input logic [19:0] address,
 input logic [15:0] write_data,
 input logic is_io,is_write,
 input logic [1:0] bank_enable,
 input logic [3:0] status_s3_s6,
 input logic ready,
 inout wire [15:0] ad,
 output logic [3:0] a_hi_s,
 output logic bhe_n,ale,rd_n,wr_n,m_io,dt_r,den_n,
 output logic [15:0] read_data,
 output logic busy,done,
 output logic [2:0] phase
);
 localparam logic [2:0] IDLE=0,T1=1,T2=2,T3=3,TW=4,T4=5;
 logic [2:0] state;
 logic [15:0] address_low,write_data_latched;
 logic [3:0] address_high,status_latched;
 logic [1:0] bank_enable_latched;
 logic io_latched,write_latched,ad_drive;
 logic [15:0] ad_out;
 assign ad=ad_drive ? ad_out : 16'hzzzz;
 assign busy=(state!=IDLE);
 assign phase=state;
 always_comb begin
  ale=(state==T1);
  rd_n=!((state==T2 || state==T3 || state==TW) && !write_latched);
  wr_n=!((state==T2 || state==T3 || state==TW) && write_latched);
  den_n=!(state==T2 || state==T3 || state==TW);
  dt_r=write_latched;
  m_io=!io_latched;
  bhe_n=!bank_enable_latched[1];
  ad_drive=(state==T1) || ((state==T2 || state==T3 || state==TW) && write_latched);
  ad_out=(state==T1) ? address_low : write_data_latched;
  a_hi_s=(state==T1) ? address_high : status_latched;
 end
 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin
   state<=IDLE; address_low<=0; address_high<=0; write_data_latched<=0;
   bank_enable_latched<=0; io_latched<=0; write_latched<=0;
   status_latched<=0; read_data<=0; done<=0;
  end else begin
   done<=0;
   case(state)
    IDLE: if(start && bank_enable!=0) begin
     address_low<=address[15:0]; address_high<=address[19:16];
     write_data_latched<=write_data; bank_enable_latched<=bank_enable;
     io_latched<=is_io; write_latched<=is_write; status_latched<=status_s3_s6;
     state<=T1;
    end
    T1: state<=T2;
    T2: state<=T3;
    T3: if(ready) begin if(!write_latched) read_data<=ad; state<=T4; end
        else state<=TW;
    TW: if(ready) begin if(!write_latched) read_data<=ad; state<=T4; end
        else state<=TW;
    T4: begin state<=IDLE; done<=1; end
    default: state<=IDLE;
   endcase
  end
 end
endmodule
