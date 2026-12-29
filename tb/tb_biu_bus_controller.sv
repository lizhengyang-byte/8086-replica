module tb_biu_bus_controller;
 logic clk=0,reset_n=0,request=0,write_not_read=0; logic [19:0] address=0;
 logic [15:0] write_data=0,read_data; logic busy,done,mem_read,mem_write;
 logic [19:0] mem_address; logic [15:0] mem_write_data,mem_read_data=16'hbeef; logic mem_ready=0;
 always #5 clk=~clk;
 biu_bus_controller dut(.*);
 initial begin
  repeat(2) @(negedge clk); reset_n=1;
  @(negedge clk); request=1; address=20'h12345; write_not_read=0;
  @(negedge clk); request=0;
  repeat(3) @(negedge clk);
  if(!busy || !mem_read || mem_address!==20'h12345) $fatal(1,"read transaction active");
  mem_ready=1; @(negedge clk); mem_ready=0;
  repeat(2) @(negedge clk);
  if(busy) $fatal(1,"transaction should return idle");
  $display("PASS tb_biu_bus_controller"); $finish;
 end
endmodule
