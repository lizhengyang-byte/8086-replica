// Two minimum-mode interrupt-acknowledge bus cycles. Each cycle has
// T1,T2,T3,(Tw...),T4 and pulses INTA# low from T2 through T4. The first
// completed cycle advances the core to its second INTA state; the second
// completed cycle releases it so the vector on AD[7:0] can be latched.
module inta_cycle_8086 (
 input logic clk,reset_n,start,ready,bridge_busy,
 output logic core_ready,active,ale,den_n,inta_n,first_cycle
);
 typedef enum logic [2:0] {IDLE,T1,T2,T3,TW,T4} state_t;
 state_t state;
 logic cycle;

 assign active=(state!=IDLE);
 assign first_cycle=(state!=IDLE)&&!cycle;
 assign core_ready=((state==T3)||(state==TW)) && ready;
 assign ale=(state==T1);
 assign den_n=!((state==T2)||(state==T3)||(state==TW));
 assign inta_n=!((state==T2)||(state==T3)||(state==TW));

 always_ff @(posedge clk or negedge reset_n) begin
  if(!reset_n) begin
   state<=IDLE;
   cycle<=1'b0;
  end else begin
   case(state)
    IDLE: if(start && !bridge_busy) begin
     cycle<=1'b0;
     state<=T1;
    end
    T1: state<=T2;
    T2: state<=T3;
    T3: if(ready) state<=T4; else state<=TW;
    TW: if(ready) state<=T4;
    T4: if(!cycle) begin
     cycle<=1'b1;
     state<=T1;
    end else state<=IDLE;
    default: state<=IDLE;
   endcase
  end
 end
endmodule
