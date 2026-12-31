module tb_cpu8086_m7_external_queue;
  logic clk=0, reset_n=0;
  logic mem_req,mem_we,io_req,io_we;
  logic [19:0] mem_addr;
  logic [1:0] mem_segment;
  logic [7:0] mem_wdata;
  logic [15:0] io_addr;
  logic [7:0] io_wdata;
  logic mem_word_access,mem_word_second,io_word_access,io_word_second;
  logic halted,illegal_opcode,hlda,bus_lock,inta_n;
  logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
  logic [7:0] queue_data;
  logic queue_pop,queue_flush,queue_empty=0;
  logic [15:0] redirect_ip,redirect_cs;
  logic [7:0] code[0:255];
  logic [7:0] mem_rdata,io_rdata=0;
  logic [7:0] data_memory[0:255];
  logic mem_ready=1,io_ready=0;
  logic intr=0,nmi=0,test_n=0,hold=0;
  logic [7:0] intr_vector=0;
  integer pc=0,cycles=0,flush_count=0;

  always #5 clk=~clk;
  assign queue_data=code[pc];
  assign mem_rdata=data_memory[mem_addr[7:0]];

  cpu8086_m5 #(.RESET_CS(16'h0000)) dut(
    .clk(clk),.reset_n(reset_n),
    .mem_req(mem_req),.mem_we(mem_we),.mem_addr(mem_addr),
    .mem_segment(mem_segment),.mem_wdata(mem_wdata),
    .mem_rdata(mem_rdata),.mem_ready(mem_ready),
    .io_req(io_req),.io_we(io_we),.io_addr(io_addr),
    .io_wdata(io_wdata),.io_rdata(io_rdata),.io_ready(io_ready),
    .intr(intr),.nmi(nmi),.test_n(test_n),.intr_vector(intr_vector),
    .biu_external_enable(1'b1),.biu_queue_data(queue_data),
    .biu_queue_empty(queue_empty),.biu_queue_pop(queue_pop),
    .biu_flush(queue_flush),.biu_redirect_ip(redirect_ip),
    .biu_redirect_cs(redirect_cs),
    .hold(hold),.hlda(hlda),.bus_lock(bus_lock),.inta_n(inta_n),
    .mem_word_access(mem_word_access),.mem_word_second(mem_word_second),
    .io_word_access(io_word_access),.io_word_second(io_word_second),
    .halted(halted),.illegal_opcode(illegal_opcode),
    .ax(ax),.bx(bx),.cx(cx),.dx(dx),.sp(sp),.bp(bp),.si(si),.di(di),
    .ip(ip),.cs(cs),.ds(ds),.ss(ss),.es(es),.flags(flags)
  );

  always @(posedge clk) begin
    if(!reset_n) begin
      pc<=0;
      flush_count<=0;
    end else begin
      if(queue_flush) begin
        pc<=redirect_ip;
        flush_count<=flush_count+1;
      end else if(queue_pop) pc<=pc+1;
    end
  end

  initial begin
    for(integer i=0;i<256;i=i+1) code[i]=8'h90;
    // MOV AX,1234h; JMP short +2; skip two NOPs; HLT.
    code[0]=8'hb8; code[1]=8'h34; code[2]=8'h12;
    code[3]=8'heb; code[4]=8'h02;
    code[5]=8'h90; code[6]=8'h90; code[7]=8'hf4;
    repeat(3) @(negedge clk);
    reset_n=1;
    while(!halted && !illegal_opcode && cycles<300) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode) $fatal(1,"external BIU queue caused illegal opcode");
    if(!halted) $fatal(1,"external BIU queue timed out IP=%h pc=%h",ip,pc);
    if(ax!==16'h1234) $fatal(1,"external queue MOV failed AX=%h",ax);
    if(ip!==16'h0008) $fatal(1,"external queue IP incorrect %h",ip);
    if(flush_count!==1 || pc!==8)
      $fatal(1,"branch flush/redirect failed count=%0d pc=%0d",flush_count,pc);
    if(mem_req || io_req)
      $fatal(1,"legacy fetch path still drove bus under external BIU");

    // POP CS must redirect using the architectural IP, not the frozen
    // internal prefetch pointer (which remains at reset in external mode).
    for(integer i=0;i<256;i=i+1) begin
      code[i]=8'h90;
      data_memory[i]=8'h00;
    end
    code[0]=8'h0f; // POP CS
    code[1]=8'hf4; // HLT at the fall-through IP
    data_memory[0]=8'h10;
    data_memory[1]=8'h00;
    @(negedge clk); reset_n=1'b0;
    repeat(3) @(negedge clk);
    cycles=0;
    reset_n=1'b1;
    while(!halted && !illegal_opcode && cycles<300) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode || !halted)
      $fatal(1,"external queue POP CS test failed to halt IP=%h CS=%h pc=%0d",ip,cs,pc);
    if(cs!==16'h0010 || ip!==16'h0002 || pc!==2)
      $fatal(1,"POP CS redirect used stale IP/CS: CS=%h IP=%h pc=%0d",cs,ip,pc);
    if(flush_count!==1)
      $fatal(1,"POP CS must flush external queue exactly once, count=%0d",flush_count);

    // RETF loads IP from the first stack word and CS from the second.
    // The external queue must restart at the popped IP, not at the segment.
    for(integer i=0;i<256;i=i+1) begin
      code[i]=8'h90;
      data_memory[i]=8'h00;
    end
    code[0]=8'hcb; // RETF
    code[3]=8'hf4; // target IP=0003h
    data_memory[0]=8'h03;
    data_memory[1]=8'h00;
    data_memory[2]=8'h10;
    data_memory[3]=8'h00;
    @(negedge clk); reset_n=1'b0;
    repeat(3) @(negedge clk);
    cycles=0;
    reset_n=1'b1;
    while(!halted && !illegal_opcode && cycles<400) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode || !halted)
      $fatal(1,"external queue RETF test failed to halt IP=%h CS=%h pc=%0d",ip,cs,pc);
    if(cs!==16'h0010 || ip!==16'h0004 || pc!==4)
      $fatal(1,"RETF redirect mismatch: CS=%h IP=%h pc=%0d",cs,ip,pc);
    if(flush_count!==1)
      $fatal(1,"RETF must flush external queue exactly once, count=%0d",flush_count);

    $display("PASS tb_cpu8086_m7_external_queue");
    $finish;
  end
endmodule
