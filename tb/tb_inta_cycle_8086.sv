module tb_inta_cycle_8086;
 logic clk=1'b0,reset_n=1'b0,start=1'b0,ready=1'b0,bridge_busy=1'b0;
 logic core_ready,active,ale,den_n,inta_n,first_cycle;
 logic inta_delayed=1'b1;
 integer pulse_count=0;

 always #5 clk=~clk;
 always @(posedge clk) begin
  inta_delayed<=inta_n;
  if(inta_delayed && !inta_n) pulse_count<=pulse_count+1;
 end

 inta_cycle_8086 dut(.*);

 initial begin
  repeat(2) @(negedge clk);
  reset_n=1'b1;
  start=1'b1; bridge_busy=1'b1;
  repeat(2) @(posedge clk); #1;
  if(active || !inta_n) $fatal(1,"INTA must wait for the bus bridge");
  bridge_busy=1'b0;
  @(posedge clk); #1;
  if(!active || !ale || !den_n || !inta_n || !first_cycle)
   $fatal(1,"first INTA T1");
  @(posedge clk); #1;
  if(ale || den_n || inta_n) $fatal(1,"first INTA T2");
  @(posedge clk); #1;
  if(core_ready || ale || den_n || inta_n) $fatal(1,"first INTA T3");
  @(posedge clk); #1;
  if(ale || den_n || inta_n) $fatal(1,"first INTA Tw");
  ready=1'b1; #1;
  if(!core_ready) $fatal(1,"first INTA ready pulse");
  @(posedge clk); #1;
  if(core_ready || ale || !den_n || !inta_n) $fatal(1,"first INTA T4");
  @(posedge clk); #1;
  if(!active || !ale || !den_n || !inta_n || first_cycle)
   $fatal(1,"second INTA T1 gap");
  @(posedge clk); #1;
  if(ale || den_n || inta_n) $fatal(1,"second INTA T2");
  @(posedge clk); #1;
  if(!core_ready || ale || den_n || inta_n)
   $fatal(1,"second INTA T3 vector capture");
  @(posedge clk); #1;
  start=1'b0;
  if(ale || !den_n || !inta_n) $fatal(1,"second INTA T4");
  @(posedge clk); #1;
  if(active || !inta_n || !den_n) $fatal(1,"INTA should return idle");
  if(pulse_count!=2) $fatal(1,"expected two INTA# pulses, got %0d",pulse_count);
  $display("PASS tb_inta_cycle_8086");
  $finish;
 end
endmodule
