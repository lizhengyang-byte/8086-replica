// Abstract READY-aware bus transaction controller; not pin-accurate 8086 timing.
module biu_bus_controller (
 input logic clk,reset_n,request,write_not_read,
 input logic [19:0] address,input logic [15:0] write_data,
 output logic [15:0] read_data,output logic busy,done,
 output logic mem_read,mem_write,output logic [19:0] mem_address,
 output logic [15:0] mem_write_data,input logic [15:0] mem_read_data,input logic mem_ready
);
 typedef enum logic [2:0] {IDLE,T1,T2,T3,TW,T4} state_t;
 state_t state; logic saved_write; logic [19:0] saved_address; logic [15:0] saved_data;
 assign busy=(state!=IDLE); assign mem_address=saved_address; assign mem_write_data=saved_data;
 assign mem_read=((state==T2)||(state==T3)||(state==TW))&&!saved_write;
 assign mem_write=((state==T2)||(state==T3)||(state==TW))&&saved_write;
 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin state<=IDLE; saved_write<=0; saved_address<=0; saved_data<=0; read_data<=0; done<=0; end
  else begin
   done<=0;
   case(state)
    IDLE: if(request) begin saved_write<=write_not_read; saved_address<=address; saved_data<=write_data; state<=T1; end
    T1: state<=T2;
    T2: state<=T3;
    T3: if(mem_ready) begin if(!saved_write) read_data<=mem_read_data; state<=T4; end else state<=TW;
    TW: if(mem_ready) begin if(!saved_write) read_data<=mem_read_data; state<=T4; end
    T4: begin state<=IDLE; done<=1; end
    default: state<=IDLE;
   endcase
  end
 end
endmodule
