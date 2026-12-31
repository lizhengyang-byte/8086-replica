module tb_cpu8086_reset;
 logic clk=1'b0,reset_n=1'b0;
 logic mem_req,mem_we,mem_ready;
 logic [19:0] mem_addr;
 logic [1:0] mem_segment;
 logic [7:0] mem_wdata,mem_rdata;
 logic io_req,io_we,io_ready;
 logic [15:0] io_addr;
 logic [7:0] io_wdata,io_rdata;
 logic intr,nmi,hold,hlda,bus_lock,inta_n,test_n=1'b0;
 logic [7:0] intr_vector;
 logic biu_external_enable=1'b0;
 logic [7:0] biu_queue_data=8'h00;
 logic biu_queue_empty=1'b1;
 logic biu_queue_pop,biu_flush;
 logic [15:0] biu_redirect_ip,biu_redirect_cs;
 logic mem_word_access,mem_word_second,io_word_access,io_word_second;
 logic halted,illegal_opcode;
 logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
 logic [7:0] memory [0:65535];
 logic first_fetch_seen=1'b0;
 logic [19:0] first_fetch_addr;
 integer index,cycles;

 always #5 clk=~clk;
 assign mem_ready=1'b1;
 assign mem_rdata=memory[mem_addr[15:0]];
 assign io_ready=1'b1;
 assign io_rdata=8'h00;

 always @(posedge clk)
  if(reset_n && mem_req && !mem_we && !first_fetch_seen) begin
   first_fetch_seen<=1'b1;
   first_fetch_addr<=mem_addr;
  end

 cpu8086_m5 dut(.*);

 task automatic reset_core;
  begin
   @(negedge clk); reset_n=1'b0;
   repeat(3) @(negedge clk);
   reset_n=1'b1;
  end
 endtask

 initial begin
  intr=1'b0; nmi=1'b0; hold=1'b0; intr_vector=8'h00;
  for(index=0;index<65536;index=index+1) memory[index]=8'h00;
  memory[16'hfff0]=8'hb8; // MOV AX,1234h
  memory[16'hfff1]=8'h34;
  memory[16'hfff2]=8'h12;
  memory[16'hfff3]=8'hf4; // HLT

  repeat(3) @(negedge clk);
  if(cs!==16'hffff || ip!==16'h0000 ||
     ds!==16'h0000 || ss!==16'h0000 || es!==16'h0000)
   $fatal(1,"reset architectural state CS:IP=%h:%h DS=%h SS=%h ES=%h",
          cs,ip,ds,ss,es);
  if(flags!==16'hf002)
   $fatal(1,"reset FLAGS=%h, expected f002",flags);

  reset_core();
  cycles=0;
  while(!halted && !illegal_opcode && cycles<200) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  if(illegal_opcode) $fatal(1,"unexpected illegal opcode at IP=%h",ip);
  if(!halted) $fatal(1,"reset startup did not halt, IP=%h",ip);
  if(!first_fetch_seen || first_fetch_addr!==20'hffff0)
   $fatal(1,"first fetch address=%h, expected ffff0",first_fetch_addr);
  if(ax!==16'h1234 || cs!==16'hffff || ip!==16'h0004)
   $fatal(1,"reset startup result AX=%h CS:IP=%h:%h",ax,cs,ip);

  $display("PASS tb_cpu8086_reset");
  $finish;
 end
endmodule
