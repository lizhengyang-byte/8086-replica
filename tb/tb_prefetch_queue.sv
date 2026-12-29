module tb_prefetch_queue;
 logic clk=0,reset_n=0,flush=0,push=0,pop=0;
 logic [7:0] push_data,pop_data; logic empty,full; logic [2:0] count;
 always #5 clk=~clk;
 prefetch_queue dut(.*);
 task automatic tick; @(posedge clk);#1; endtask
 initial begin
  push_data=0;tick();reset_n=1;tick();
  if(!empty||count!=0)$fatal(1,"reset");
  push=1;push_data=8'h11;tick();push_data=8'h22;tick();push_data=8'h33;tick();push=0;
  if(count!=3||empty)$fatal(1,"push/count");
  if(pop_data!=8'h11)$fatal(1,"order 1");
  pop=1;tick();if(pop_data!=8'h22)$fatal(1,"order 2");
  tick();if(pop_data!=8'h33)$fatal(1,"order 3");tick();pop=0;
  if(!empty)$fatal(1,"drain");
  push=1;push_data=8'haa;tick();push=0;flush=1;tick();flush=0;
  if(!empty||count!=0)$fatal(1,"flush");
  $display("PASS: tb_prefetch_queue");$finish;
 end
endmodule
