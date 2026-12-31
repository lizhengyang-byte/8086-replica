module tb_cpu8086_m7_inta;
  logic clk=0,reset_n=0;
  logic ale,bhe_n;
  tri [15:0] ad;
  logic a16_s3,a17_s4,a18_s5,a19_s6;
  logic m_io_n,dt_r_n,den_n,rd_n,wr_n;
  logic ready=1,intr=0,nmi=0,hold=0,test_n=0;
  logic [7:0] ready_lfsr=8'h5B;
  logic hlda,inta_n,lock_n,halted,illegal_opcode,protocol_error;
  logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
  logic [15:0] fetch_ip;
  logic [2:0] queue_count;
  logic bus_busy;
  logic [7:0] memory[0:65535];
  logic [15:0] memory_bus_data;
  logic [19:0] latched_address=0;
  integer i,cycles,inta_pulses=0;

  always #5 clk=~clk;
  // Deterministic pseudo-random READY stalls exercise T3/Tw backpressure.
  always @(negedge clk) begin
    ready_lfsr <= {ready_lfsr[6:0],ready_lfsr[7]^ready_lfsr[5]^ready_lfsr[4]^ready_lfsr[3]};
    ready <= ready_lfsr[0] | ready_lfsr[1];
  end
  always_comb begin
    if(latched_address[0])
      memory_bus_data={memory[latched_address[15:0]],memory[latched_address[15:0]-16'd1]};
    else
      memory_bus_data={memory[latched_address[15:0]+16'd1],memory[latched_address[15:0]]};
  end
  assign ad=(!rd_n && !den_n) ? memory_bus_data :
            ((!inta_n && !den_n && inta_pulses>=2) ? {8'h00,8'h20} : 16'hzzzz);

  always @(negedge inta_n or negedge reset_n) begin
    if(!reset_n) inta_pulses<=0;
    else inta_pulses<=inta_pulses+1;
  end

  always @(posedge clk) begin
    if(ale)
      latched_address<={a19_s6,a18_s5,a17_s4,a16_s3,ad};
    if(!wr_n && !den_n && !ale) begin
      if(latched_address[0])
        memory[latched_address[15:0]]<=ad[15:8];
      else begin
        memory[latched_address[15:0]]<=ad[7:0];
        if(!bhe_n)
          memory[latched_address[15:0]+16'd1]<=ad[15:8];
      end
    end
  end

  cpu8086_m7_pin #(.RESET_CS(16'h0000)) dut(.*);

  initial begin
    for(i=0;i<65536;i=i+1) memory[i]=8'h00;
    // STI; NOP; NOP; HLT. Assert INTR after the STI shadow has expired so
    // the acknowledge sequence must resume at the HLT after IRET.
    memory[16'h0000]=8'hfb;
    memory[16'h0001]=8'h90;
    memory[16'h0002]=8'h90;
    memory[16'h0003]=8'hf4;
    // INT 20h vector table -> 0000:0100.
    memory[16'h0080]=8'h00;
    memory[16'h0081]=8'h01;
    memory[16'h0082]=8'h00;
    memory[16'h0083]=8'h00;
    // Handler returns to the interrupted HLT.
    memory[16'h0100]=8'hcf;

    repeat(3) @(negedge clk);
    reset_n=1;
    cycles=0;
    while(ip!==16'h0003 && !illegal_opcode && cycles<400) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(ip!==16'h0003)
      $fatal(1,"M7 INTA test did not reach the intended interrupt boundary IP=%h",ip);
    intr=1'b1;
    @(posedge clk); #1;
    intr=1'b0;
    cycles=0;
    while(!halted && !illegal_opcode && cycles<6000) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode)
      $fatal(1,"M7 INTA integration trapped at IP=%h",ip);
    if(!halted)
      $fatal(1,"M7 INTA integration timed out IP=%h CS=%h pulses=%0d intr=%b flags=%h",ip,cs,inta_pulses,intr,flags);
    if(inta_pulses!==2)
      $fatal(1,"expected exactly two physical INTA# pulses, got %0d",inta_pulses);
    if(ip!==16'h0004 || cs!==16'h0000)
      $fatal(1,"IRET did not resume at HLT: IP=%h CS=%h",ip,cs);
    if(protocol_error)
      $fatal(1,"M7 INTA integration protocol error");
    $display("PASS: M7 integrated two-cycle INTA, vector fetch and IRET");
    $finish;
  end

  initial begin
    #80000;
    $fatal(1,"M7 INTA integration watchdog");
  end
endmodule
