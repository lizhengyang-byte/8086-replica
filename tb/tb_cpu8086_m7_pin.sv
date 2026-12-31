module tb_cpu8086_m7_pin;
  logic clk=0,reset_n=0;
  logic ale,bhe_n;
  tri [15:0] ad;
  logic a16_s3,a17_s4,a18_s5,a19_s6;
  logic m_io_n,dt_r_n,den_n,rd_n,wr_n;
  logic ready=1,intr=0,nmi=0,test_n=0;
  logic hold_request=0,hold;
  logic hold_injected=0;
  logic lock_data_started=0,lock_fetch_violation=0;
  logic [7:0] ready_lfsr=8'hA5;
  assign hold=hold_request;
  logic hlda,inta_n,lock_n,halted,illegal_opcode,protocol_error;
  logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
  logic [15:0] fetch_ip;
  logic [2:0] queue_count;
  logic bus_busy;
  logic [7:0] memory[0:65535];
  logic [7:0] io_ports[0:65535];
  logic [15:0] memory_bus_data,io_bus_data;
  logic [19:0] latched_address=0;
  integer i,cycles;

  always #5 clk=~clk;
  // Deterministic pseudo-random READY stalls exercise T3/Tw backpressure.
  always @(negedge clk) begin
    ready_lfsr <= {ready_lfsr[6:0],ready_lfsr[7]^ready_lfsr[5]^ready_lfsr[4]^ready_lfsr[3]};
    ready <= ready_lfsr[0] | ready_lfsr[1];
  end
  always_comb begin
    if(latched_address[0]) begin
      memory_bus_data={memory[latched_address[15:0]],memory[latched_address[15:0]-16'd1]};
      io_bus_data={io_ports[latched_address[15:0]],io_ports[latched_address[15:0]-16'd1]};
    end else begin
      memory_bus_data={memory[latched_address[15:0]+16'd1],memory[latched_address[15:0]]};
      io_bus_data={io_ports[latched_address[15:0]+16'd1],io_ports[latched_address[15:0]]};
    end
  end
  assign ad=(!rd_n && !den_n) ? (m_io_n ? memory_bus_data : io_bus_data) : 16'hzzzz;

  always @(posedge clk) begin
    if(!reset_n) begin
      hold_request<=1'b0;
      hold_injected<=1'b0;
      lock_data_started<=1'b0;
      lock_fetch_violation<=1'b0;
    end else if(!hold_injected && ale && ad[15:0]==16'h0100) begin
      // Request HOLD during the first byte of an EU word store. The BIU must
      // finish the second byte before the core can assert HLDA.
      hold_request<=1'b1;
      hold_injected<=1'b1;
    end
    if(reset_n && ale && !lock_n) begin
      if(ad[15:0]==16'h0100 || ad[15:0]==16'h0101)
        lock_data_started<=1'b1;
      else if(lock_data_started)
        lock_fetch_violation<=1'b1;
    end
    if(ale)
      latched_address<={a19_s6,a18_s5,a17_s4,a16_s3,ad};
    if(!wr_n && !den_n && !ale) begin
      if(!m_io_n) begin
        io_ports[latched_address[15:0]]<=latched_address[0] ? ad[15:8] : ad[7:0];
      end else if(latched_address[0])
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
    for(i=0;i<65536;i=i+1) begin memory[i]=8'h00; io_ports[i]=8'h00; end
    // MOV AX,1234h; MOV [0100h],AX; MOV AX,[0100h]; HLT.
    memory[16'h0000]=8'hb8; memory[16'h0001]=8'h34;
    memory[16'h0002]=8'h12;
    memory[16'h0003]=8'ha3; memory[16'h0004]=8'h00;
    memory[16'h0005]=8'h01;
    memory[16'h0006]=8'ha1; memory[16'h0007]=8'h00;
    memory[16'h0008]=8'h01; memory[16'h0009]=8'hf4;

    repeat(3) @(negedge clk);
    reset_n=1;
    cycles=0;
    while((!hold_injected || !hlda) && cycles<3000) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(!hold_injected || !hlda)
      $fatal(1,"HOLD was not acknowledged after the active word operation");
    @(negedge clk);
    hold_request=1'b0;
    cycles=0;
    while(!halted && !illegal_opcode && cycles<3000) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode)
      $fatal(1,"M7 integrated CPU trapped at IP=%h",ip);
    if(!halted)
      $fatal(1,"M7 integrated CPU timed out IP=%h fetch_ip=%h q=%0d busy=%b",ip,fetch_ip,queue_count,bus_busy);
    if(ax!==16'h1234)
      $fatal(1,"M7 integrated data readback failed AX=%h",ax);
    if(memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12)
      $fatal(1,"M7 integrated data write failed [%h:%h]",memory[16'h0101],memory[16'h0100]);
    if(protocol_error)
      $fatal(1,"M7 integrated protocol error");
    if(!lock_n || !inta_n)
      $fatal(1,"M7 integrated control pins did not return idle");

    // Exercise the physical I/O path through the same BIU data bridge.
    // MOV DX,03F8h; MOV AL,5Ah; OUT DX,AL; IN AL,DX; HLT.
    @(negedge clk); reset_n=1'b0;
    repeat(3) @(negedge clk);
    memory[0]=8'hba; memory[1]=8'hf8; memory[2]=8'h03;
    memory[3]=8'hb0; memory[4]=8'h5a;
    memory[5]=8'hee; memory[6]=8'hec; memory[7]=8'hf4;
    io_ports[16'h03f8]=8'h00;
    reset_n=1'b1;
    cycles=0;
    while(!halted && !illegal_opcode && cycles<3000) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode || !halted)
      $fatal(1,"M7 I/O integration failed to halt IP=%h",ip);
    if(ax[7:0]!==8'h5a || io_ports[16'h03f8]!==8'h5a)
      $fatal(1,"M7 I/O round-trip failed AL=%h port=%h",ax[7:0],io_ports[16'h03f8]);
    if(protocol_error)
      $fatal(1,"M7 I/O integration protocol error");

    // Verify odd-address word transfers: the low byte uses the high lane at
    // 0101h, then the high byte uses the low lane at 0102h.
    @(negedge clk); reset_n=1'b0;
    repeat(3) @(negedge clk);
    memory[0]=8'hb8; memory[1]=8'hcd; memory[2]=8'hab;
    memory[3]=8'ha3; memory[4]=8'h01; memory[5]=8'h01;
    memory[6]=8'ha1; memory[7]=8'h01; memory[8]=8'h01;
    memory[9]=8'hf4;
    reset_n=1'b1;
    cycles=0;
    while(!halted && !illegal_opcode && cycles<4000) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode || !halted)
      $fatal(1,"M7 odd-word integration failed to halt IP=%h",ip);
    if(ax!==16'habcd || memory[16'h0101]!==8'hcd ||
       memory[16'h0102]!==8'hab)
      $fatal(1,"M7 odd-word read/write failed AX=%h mem=%h:%h",
             ax,memory[16'h0102],memory[16'h0101]);
    if(protocol_error)
      $fatal(1,"M7 odd-word integration protocol error");

    // LOCK XCHG [0100h],AX: after the first operand bus cycle begins, no
    // speculative instruction fetch may be interleaved before writeback.
    @(negedge clk); reset_n=1'b0;
    repeat(3) @(negedge clk);
    memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12;
    memory[3]=8'hf0; memory[4]=8'h87; memory[5]=8'h06;
    memory[6]=8'h00; memory[7]=8'h01; memory[8]=8'hf4;
    memory[16'h0100]=8'h78; memory[16'h0101]=8'h56;
    reset_n=1'b1;
    cycles=0;
    while(!halted && !illegal_opcode && cycles<5000) begin
      @(negedge clk);
      cycles=cycles+1;
    end
    if(illegal_opcode || !halted)
      $fatal(1,"M7 LOCK/XCHG integration failed to halt IP=%h",ip);
    if(ax!==16'h5678 || memory[16'h0100]!==8'h34 ||
       memory[16'h0101]!==8'h12)
      $fatal(1,"M7 LOCK/XCHG result incorrect AX=%h mem=%h:%h",
             ax,memory[16'h0101],memory[16'h0100]);
    if(!lock_data_started || lock_fetch_violation || !lock_n)
      $fatal(1,"M7 LOCK arbitration failed started=%b violation=%b lock_n=%b",
             lock_data_started,lock_fetch_violation,lock_n);
    if(protocol_error)
      $fatal(1,"M7 LOCK integration protocol error");
    $display("PASS: M7 CPU + BIU + memory/I/O bridge + physical pin bus");
    $finish;
  end

  initial begin
    #50000;
    $fatal(1,"M7 CPU physical integration watchdog");
  end
endmodule
