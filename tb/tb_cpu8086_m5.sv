module tb_cpu8086_m5;
 logic clk=0, reset_n=0;
 logic mem_req, mem_we;
 logic [19:0] mem_addr;
 logic [1:0] mem_segment;
 logic [7:0] mem_wdata, mem_rdata;
 logic mem_ready, halted, illegal_opcode;
 logic io_req, io_we;
 logic [15:0] io_addr;
 logic [7:0] io_wdata, io_rdata;
 logic io_ready;
 logic intr, nmi, test_n=1'b0;
 logic hold, hlda;
 logic bus_lock;
 logic inta_n;
 logic mem_word_access,mem_word_second,io_word_access,io_word_second;
 logic [7:0] intr_vector;
 logic biu_external_enable=1'b0;
 logic [7:0] biu_queue_data=8'h00;
 logic biu_queue_empty=1'b1;
 logic biu_queue_pop,biu_flush;
 logic [15:0] biu_redirect_ip,biu_redirect_cs;
 logic stall_enable=1'b1;
 integer wait_counter=0;
 logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
 logic [15:0] observed_restart_ip;
 logic [7:0] memory [0:65535];
 logic [7:0] io_ports [0:65535];
 integer i, cycles, snapshot_fd, intr_sent;
 integer esc_memory_reads=0;

 always #5 clk=~clk;
 assign mem_ready = !stall_enable || (wait_counter==0);
 assign mem_rdata=memory[mem_addr[15:0]];
 assign io_ready = 1'b1;
 assign io_rdata = io_ports[io_addr];
 always @(posedge clk) begin
  if (!reset_n) wait_counter<=0;
  else if (stall_enable) begin
   if (mem_req && mem_ready) wait_counter<=2;
   else if (wait_counter>0) wait_counter<=wait_counter-1;
  end
 end
 always @(posedge clk)
  if (mem_req && mem_we && mem_ready)
   memory[mem_addr[15:0]]<=mem_wdata;
 always @(posedge clk)
  if (reset_n && mem_req && !mem_we && mem_addr==20'h00100)
   esc_memory_reads<=esc_memory_reads+1;
 always @(posedge clk)
  if (io_req && io_we && io_ready)
   io_ports[io_addr]<=io_wdata;

 cpu8086_m5 #(.RESET_CS(16'h0000)) dut(.*);

 task automatic reset_core;
  begin
   @(negedge clk); reset_n=1'b0;
   repeat (3) @(negedge clk);
   reset_n=1'b1;
  end
 endtask

 task automatic wait_halt;
  begin
   cycles=0;
   while (!halted && !illegal_opcode && cycles<2000) begin
    @(negedge clk);
    cycles=cycles+1;
   end
   if (illegal_opcode) $fatal(1,"CPU trapped on unsupported opcode at IP=%h",ip);
   if (!halted) begin
    $display("timeout IP=%h SP=%h CS=%h AX=%h BX=%h state=%0d opcode=%h modrm=%h mem_req=%b mem_addr=%h fetch_active=%b io_active=%b queue_empty=%b queue_full=%b halted=%b illegal=%b",
             ip,sp,cs,ax,bx,dut.state,dut.opcode,dut.modrm_latched,dut.mem_req,dut.mem_addr,dut.fetch_active,dut.io_active,dut.queue_empty,dut.queue_full,dut.halted,dut.illegal_opcode);
    $fatal(1,"CPU timeout, IP=%h",ip);
   end
  end
 endtask

  task automatic expect_illegal;
   begin
    cycles=0;
    while (!illegal_opcode && cycles<500) begin
     @(negedge clk);
     cycles=cycles+1;
    end
    if (!illegal_opcode) $fatal(1,"expected illegal_opcode, timed out IP=%h",ip);
   end
  endtask

 initial begin
  intr=1'b0; nmi=1'b0; intr_vector=8'h00; hold=1'b0;
  for (i=0;i<65536;i=i+1) memory[i]=8'h00;
  for (i=0;i<65536;i=i+1) io_ports[i]=8'h00;

  // MOV AX,1234h; MOV BX,0002h; ADD AX,BX; INC AX;
  // JMP short over two NOPs; HLT.
  memory[16'h0000]=8'hb8; memory[16'h0001]=8'h34; memory[16'h0002]=8'h12;
  memory[16'h0003]=8'hbb; memory[16'h0004]=8'h02; memory[16'h0005]=8'h00;
  memory[16'h0006]=8'h01; memory[16'h0007]=8'hd8;
  memory[16'h0008]=8'h40;
  memory[16'h0009]=8'heb; memory[16'h000a]=8'h02;
  memory[16'h000b]=8'h90; memory[16'h000c]=8'h90; memory[16'h000d]=8'hf4;

  reset_core(); wait_halt();
  if (ax!==16'h1237 || bx!==16'h0002)
   $fatal(1,"register/ALU/INC test failed AX=%h BX=%h",ax,bx);
  if (ip!==16'h000e)
   $fatal(1,"relative jump/IP update failed IP=%h",ip);

  // NOP and WAIT leave architectural state unchanged.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'h90;                                  // NOP
  memory[4]=8'h9b;                                  // WAIT
  memory[5]=8'h90;                                  // NOP
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1234 || ip!==16'h0007)
   $fatal(1,"NOP/WAIT failed AX=%h IP=%h",ax,ip);

  // WAIT must suspend at its post-instruction IP while TEST# is high.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'h9b;                                  // WAIT
  memory[4]=8'hbb; memory[5]=8'h78; memory[6]=8'h56; // MOV BX,5678h
  memory[7]=8'hf4;                                  // HLT
  test_n=1'b1;
  reset_core();
  repeat(80) @(negedge clk);
  if(halted || bx!==16'h0000 || ip!==16'h0004)
   $fatal(1,"WAIT did not hold: halted=%b BX=%h IP=%h",halted,bx,ip);
  test_n=1'b0;
  wait_halt();
  if(bx!==16'h5678 || ip!==16'h0008)
   $fatal(1,"WAIT resume failed: BX=%h IP=%h",bx,ip);
  test_n=1'b0;

  // A suspended WAIT may be interrupted. IRET must return to WAIT and
  // re-evaluate TEST# before allowing the following instruction to execute.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20; hold=1'b0;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h01;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00;
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56;
  memory[16'h0103]=8'hcf;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hfb;                                  // STI
  memory[4]=8'h9b;                                  // WAIT
  memory[5]=8'hb9; memory[6]=8'h34; memory[7]=8'h12; // MOV CX,1234h
  memory[8]=8'hf4;                                  // HLT
  test_n=1'b1;
  reset_core();
  cycles=0;
  while(dut.state!==6'd45 && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  if(dut.state!==6'd45) $fatal(1,"WAIT did not reach suspended state");
  intr=1'b1;
  cycles=0;
  while(dut.state!==6'd35 && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  if(dut.state!==6'd35) $fatal(1,"interrupt did not terminate WAIT");
  intr=1'b0;
  cycles=0;
  while(dut.state!==6'd45 && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  if(dut.state!==6'd45 || bx!==16'h5678 || cx!==16'h0000)
   $fatal(1,"IRET did not return to WAIT: state=%0d BX=%h CX=%h",
          dut.state,bx,cx);
  test_n=1'b0;
  wait_halt();
  if(cx!==16'h1234 || sp!==16'h0200 || ip!==16'h0009)
   $fatal(1,"WAIT interrupt resume failed: CX=%h SP=%h IP=%h",cx,sp,ip);

  // A segment override consumed by WAIT must not leak into an interrupt
  // handler that terminates the suspended wait.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20; hold=1'b0;
  for (i=0;i<16'h1200;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h03;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00;
  memory[16'h0300]=8'h89; memory[16'h0301]=8'h06;
  memory[16'h0302]=8'h00; memory[16'h0303]=8'h01; // MOV [0100],AX
  memory[16'h0304]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h10; memory[5]=8'h00; // MOV AX,0010h
  memory[6]=8'h8e; memory[7]=8'hc0;                   // MOV ES,AX
  memory[8]=8'hb8; memory[9]=8'h34; memory[10]=8'h12; // MOV AX,1234h
  memory[11]=8'hfb;                                   // STI
  memory[12]=8'h26;                                   // ES override
  memory[13]=8'h9b;                                   // WAIT
  memory[14]=8'hf4;                                   // HLT after release
  test_n=1'b1;
  reset_core();
  cycles=0;
  while(dut.state!==6'd45 && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  if(dut.state!==6'd45) $fatal(1,"prefixed WAIT did not suspend");
  intr=1'b1;
  cycles=0;
  while(dut.state!==6'd35 && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  intr=1'b0;
  cycles=0;
  while(dut.state!==6'd45 && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
  end
  if(dut.state!==6'd45) $fatal(1,"prefixed WAIT did not resume suspended state");
  test_n=1'b0;
  wait_halt();
  if(memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12)
   $fatal(1,"WAIT interrupt handler lost DS memory operand");
  if(memory[16'h1100]!==8'h00 || memory[16'h1101]!==8'h00)
   $fatal(1,"segment override leaked from WAIT into interrupt handler");

  // MOV AX,0001h; MOV [0100h],AX; MOV BX,0002h;
  // ADD [0100h],BX; MOV CX,[0100h]; HLT.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00;
  memory[3]=8'h89; memory[4]=8'h06; memory[5]=8'h00; memory[6]=8'h01;
  memory[7]=8'hbb; memory[8]=8'h02; memory[9]=8'h00;
  memory[10]=8'h01; memory[11]=8'h1e; memory[12]=8'h00; memory[13]=8'h01;
  memory[14]=8'h8b; memory[15]=8'h0e; memory[16]=8'h00; memory[17]=8'h01;
  memory[18]=8'hf4;

  reset_core(); wait_halt();
  if (ax!==16'h0001 || bx!==16'h0002 || cx!==16'h0003)
   $fatal(1,"direct memory ALU test failed AX=%h BX=%h CX=%h",ax,bx,cx);
  if (memory[16'h0100]!==8'h03 || memory[16'h0101]!==8'h00)
   $fatal(1,"memory read-modify-write failed [%h,%h]",memory[16'h0100],memory[16'h0101]);

  // ModR/M base+index with disp8, then BP-based addressing (SS default).
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hef; memory[2]=8'hbe; // MOV AX,BEEFh
  memory[3]=8'hbb; memory[4]=8'h00; memory[5]=8'h02; // MOV BX,0200h
  memory[6]=8'hbe; memory[7]=8'h10; memory[8]=8'h00; // MOV SI,0010h
  memory[9]=8'h89; memory[10]=8'h40; memory[11]=8'h04; // MOV [BX+SI+4],AX
  memory[12]=8'h8b; memory[13]=8'h48; memory[14]=8'h04; // MOV CX,[BX+SI+4]
  memory[15]=8'hbd; memory[16]=8'h00; memory[17]=8'h03; // MOV BP,0300h
  memory[18]=8'h89; memory[19]=8'h46; memory[20]=8'h02; // MOV [BP+2],AX
  memory[21]=8'h8b; memory[22]=8'h4e; memory[23]=8'h02; // MOV CX,[BP+2]
  memory[24]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hbeef || bx!==16'h0200 || si!==16'h0010 || bp!==16'h0300 || cx!==16'hbeef)
   $fatal(1,"ModR/M addressing test failed AX=%h BX=%h SI=%h BP=%h CX=%h",ax,bx,si,bp,cx);
  if (memory[16'h0214]!==8'hef || memory[16'h0215]!==8'hbe ||
      memory[16'h0302]!==8'hef || memory[16'h0303]!==8'hbe)
   $fatal(1,"effective address store failed");

  // Byte register operations, high/low-byte preservation, byte memory load/store,
  // and byte memory-destination read-modify-write.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbb; memory[4]=8'haa; memory[5]=8'h00; // MOV BX,00AAh
  memory[6]=8'h88; memory[7]=8'hd8;                 // MOV AL,BL
  memory[8]=8'h00; memory[9]=8'hd8;                 // ADD AL,BL
  memory[10]=8'h30; memory[11]=8'hdc;               // XOR AH,BL
  memory[12]=8'h88; memory[13]=8'h06; memory[14]=8'h00; memory[15]=8'h01; // MOV [0100],AL
  memory[16]=8'h8a; memory[17]=8'h0e; memory[18]=8'h00; memory[19]=8'h01; // MOV CL,[0100]
  memory[20]=8'h00; memory[21]=8'h1e; memory[22]=8'h00; memory[23]=8'h01; // ADD [0100],BL
  memory[24]=8'h8a; memory[25]=8'h16; memory[26]=8'h00; memory[27]=8'h01; // MOV DL,[0100]
  memory[28]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hb854 || bx!==16'h00aa || cx!==16'h0054 || dx!==16'h00fe)
   $fatal(1,"byte register execution failed AX=%h BX=%h CX=%h DX=%h",ax,bx,cx,dx);
  if (memory[16'h0100]!==8'hfe || memory[16'h0101]!==8'h00)
   $fatal(1,"byte memory transaction failed [%h,%h]",memory[16'h0100],memory[16'h0101]);

  // MOV r8,imm8: immediate writes to AL, AH, BL and BH.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb0; memory[1]=8'h11; // MOV AL,11h
  memory[2]=8'hb4; memory[3]=8'h22; // MOV AH,22h
  memory[4]=8'hb3; memory[5]=8'h33; // MOV BL,33h
  memory[6]=8'hb7; memory[7]=8'h44; // MOV BH,44h
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h2211 || bx!==16'h4433)
   $fatal(1,"MOV r8,imm8 failed AX=%h BX=%h",ax,bx);

  // MOV DS,AX and MOV BX,DS (8E/8C segment-register forms).
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h11; memory[2]=8'h11; // MOV AX,1111h
  memory[3]=8'h8e; memory[4]=8'hd8; // MOV DS,AX
  memory[5]=8'h8c; memory[6]=8'hdb; // MOV BX,DS
  memory[7]=8'h26; memory[8]=8'h8c; memory[9]=8'h1e;
  memory[10]=8'h00; memory[11]=8'h01; // MOV ES:[0100],DS
  memory[12]=8'h26; memory[13]=8'h8e; memory[14]=8'h06;
  memory[15]=8'h00; memory[16]=8'h01; // MOV ES,ES:[0100]
  memory[17]=8'hf4;
  reset_core(); wait_halt();
  if (ds!==16'h1111 || es!==16'h1111 || bx!==16'h1111)
   $fatal(1,"segment register move failed DS=%h ES=%h BX=%h",ds,es,bx);
  if (memory[16'h0100]!==8'h11 || memory[16'h0101]!==8'h11)
   $fatal(1,"segment memory transfer failed [%h,%h]",memory[16'h0100],memory[16'h0101]);

  // PUSH/POP r16 use the SS:SP stack, little-endian word order,
  // and restore SP after a balanced push/pop pair.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h34; memory[5]=8'h12; // MOV AX,1234h
  memory[6]=8'h50;                                  // PUSH AX
  memory[7]=8'hb8; memory[8]=8'h00; memory[9]=8'h00; // MOV AX,0000h
  memory[10]=8'h5b;                                 // POP BX
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0000 || bx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"PUSH/POP register test failed AX=%h BX=%h SP=%h",ax,bx,sp);
  if (memory[16'h01fe]!==8'h34 || memory[16'h01ff]!==8'h12)
   $fatal(1,"PUSH stack byte order/address failed [%h,%h]",memory[16'h01fe],memory[16'h01ff]);

  // Conditional short branches: JZ taken skips MOV AX,0; JNZ not taken
  // must fall through and execute MOV SI,5678h. Neither Jcc may alter CX.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,1
  memory[3]=8'hbb; memory[4]=8'h01; memory[5]=8'h00; // MOV BX,1
  memory[6]=8'hb9; memory[7]=8'hc3; memory[8]=8'h00; // MOV CX,00C3h
  memory[9]=8'h39; memory[10]=8'hd8;                // CMP AX,BX
  memory[11]=8'h74; memory[12]=8'h03;               // JZ +3
  memory[13]=8'hb8; memory[14]=8'h00; memory[15]=8'h00; // skipped MOV AX,0
  memory[16]=8'h75; memory[17]=8'h03;               // JNZ +3 (not taken)
  memory[18]=8'hbe; memory[19]=8'h78; memory[20]=8'h56; // MOV SI,5678h
  memory[21]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001 || bx!==16'h0001 || cx!==16'h00c3 || si!==16'h5678)
   $fatal(1,"conditional branch test failed AX=%h BX=%h CX=%h SI=%h",ax,bx,cx,si);

  // LOOP decrements CX and branches while the post-decrement value is
  // nonzero. JCXZ branches without changing CX.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb9; memory[1]=8'h03; memory[2]=8'h00; // MOV CX,3
  memory[3]=8'hb8; memory[4]=8'h00; memory[5]=8'h00; // MOV AX,0
  memory[6]=8'h40;                                 // INC AX
  memory[7]=8'he2; memory[8]=8'hfd;               // LOOP -3
  memory[9]=8'he3; memory[10]=8'h03;              // JCXZ +3
  memory[11]=8'hbb; memory[12]=8'h00; memory[13]=8'h00; // skipped MOV BX,0
  memory[14]=8'hbb; memory[15]=8'h34; memory[16]=8'h12; // MOV BX,1234h
  memory[17]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0003 || cx!==16'h0000 || bx!==16'h1234)
   $fatal(1,"LOOP/JCXZ test failed AX=%h CX=%h BX=%h",ax,cx,bx);

  // Near relative CALL pushes the return IP; near RET restores it.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'he8; memory[4]=8'h04; memory[5]=8'h00; // CALL 000Ah
  memory[6]=8'hb8; memory[7]=8'h34; memory[8]=8'h12; // return: MOV AX,1234h
  memory[9]=8'hf4;                                 // HLT
  memory[10]=8'hbb; memory[11]=8'h78; memory[12]=8'h56; // callee: MOV BX,5678h
  memory[13]=8'hc3;                                // RET
  reset_core(); wait_halt();
  if (ax!==16'h1234 || bx!==16'h5678 || sp!==16'h0200)
   $fatal(1,"CALL/RET test failed AX=%h BX=%h SP=%h IP=%h",ax,bx,sp,ip);
  if (memory[16'h01fe]!==8'h06 || memory[16'h01ff]!==8'h00)
   $fatal(1,"CALL return-address push failed [%h,%h]",memory[16'h01fe],memory[16'h01ff]);

  // Near RET imm16 restores IP and releases stack arguments by adding
  // the immediate to SP after the pop.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'he8; memory[4]=8'h04; memory[5]=8'h00; // CALL 000Ah
  memory[6]=8'hb8; memory[7]=8'h34; memory[8]=8'h12; // return: MOV AX,1234h
  memory[9]=8'hf4;                                  // HLT
  memory[10]=8'hbb; memory[11]=8'h78; memory[12]=8'h56; // callee: MOV BX,5678h
  memory[13]=8'hc2; memory[14]=8'h02; memory[15]=8'h00; // RET 0002h
  reset_core(); wait_halt();
  if (ax!==16'h1234 || bx!==16'h5678 || sp!==16'h0202)
   $fatal(1,"RET imm16 failed AX=%h BX=%h SP=%h IP=%h",ax,bx,sp,ip);

  // JMP far loads CS:IP from ptr16:16 and flushes the old prefetch stream.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0110]=8'hf4;
  memory[0]=8'hea; memory[1]=8'h00; memory[2]=8'h01;
  memory[3]=8'h01; memory[4]=8'h00;                    // JMP 0001:0100
  memory[5]=8'h00;                                     // must be skipped
  reset_core(); wait_halt();
  if (cs!==16'h0001 || ip!==16'h0101)
   $fatal(1,"JMP far failed CS=%h IP=%h",cs,ip);

  // CALL far pushes CS then IP and RET far restores both.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02;   // MOV SP,0200h
  memory[3]=8'h9a; memory[4]=8'h20; memory[5]=8'h00;
  memory[6]=8'h00; memory[7]=8'h00;                    // CALL 0000:0020
  memory[8]=8'hb8; memory[9]=8'h34; memory[10]=8'h12;  // return: MOV AX,1234h
  memory[11]=8'hf4;                                    // HLT
  memory[16'h0020]=8'hbb; memory[16'h0021]=8'h78; memory[16'h0022]=8'h56; // callee: MOV BX,5678h
  memory[16'h0023]=8'hcb;                              // RET far
  reset_core(); wait_halt();
  if (ax!==16'h1234 || bx!==16'h5678 || sp!==16'h0200 || cs!==16'h0000)
   $fatal(1,"CALL/RET far failed AX=%h BX=%h SP=%h CS=%h",ax,bx,sp,cs);
  if (memory[16'h01fc]!==8'h08 || memory[16'h01fd]!==8'h00 ||
      memory[16'h01fe]!==8'h00 || memory[16'h01ff]!==8'h00)
   $fatal(1,"CALL far return-address stack bytes failed");

  // RET far imm16 pops CS:IP and then releases the immediate stack bytes.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02;   // MOV SP,0200h
  memory[3]=8'h9a; memory[4]=8'h20; memory[5]=8'h00;
  memory[6]=8'h00; memory[7]=8'h00;                    // CALL 0000:0020
  memory[8]=8'hb8; memory[9]=8'h34; memory[10]=8'h12;  // return: MOV AX,1234h
  memory[11]=8'hf4;                                    // HLT
  memory[16'h0020]=8'hbb; memory[16'h0021]=8'h78; memory[16'h0022]=8'h56; // callee: MOV BX,5678h
  memory[16'h0023]=8'hca; memory[16'h0024]=8'h04; memory[16'h0025]=8'h00; // RET far 0004h
  reset_core(); wait_halt();
  if (ax!==16'h1234 || bx!==16'h5678 || sp!==16'h0204 || cs!==16'h0000)
   $fatal(1,"RET far imm16 failed AX=%h BX=%h SP=%h CS=%h",ax,bx,sp,cs);

  // LDS/LES load a far pointer: register gets the offset word and the
  // named segment register gets the following word.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h34; memory[16'h0101]=8'h12;
  memory[16'h0102]=8'h78; memory[16'h0103]=8'h56;
  memory[0]=8'hc4; memory[1]=8'h1e; memory[2]=8'h00; memory[3]=8'h01; // LES BX,[0100]
  memory[4]=8'hc5; memory[5]=8'h06; memory[6]=8'h00; memory[7]=8'h01; // LDS AX,[0100]
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (bx!==16'h1234 || es!==16'h5678 || ax!==16'h1234 || ds!==16'h5678)
   $fatal(1,"LDS/LES failed AX=%h BX=%h DS=%h ES=%h",ax,bx,ds,es);

  // MUL word: DX:AX = AX * r/m16, with CF/OF tracking the high half.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h04; memory[2]=8'h00; // MOV AX,0004h
  memory[3]=8'hbb; memory[4]=8'h03; memory[5]=8'h00; // MOV BX,0003h
  memory[6]=8'hf7; memory[7]=8'he3;                  // MUL BX
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h000c || dx!==16'h0000 || (flags & 16'h0801)!==16'h0000)
   $fatal(1,"MUL word failed AX=%h DX=%h FLAGS=%h",ax,dx,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hff; memory[2]=8'hff; // MOV AX,FFFFh
  memory[3]=8'hbb; memory[4]=8'hff; memory[5]=8'hff; // MOV BX,FFFFh
  memory[6]=8'hf7; memory[7]=8'he3;                  // MUL BX
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001 || dx!==16'hfffe || (flags & 16'h0801)!==16'h0801)
   $fatal(1,"MUL word high half failed AX=%h DX=%h FLAGS=%h",ax,dx,flags);

  // MUL byte must preserve the full 16-bit product in AX.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb0; memory[1]=8'h0e;                  // MOV AL,0Eh
  memory[2]=8'hb3; memory[3]=8'h40;                  // MOV BL,40h
  memory[4]=8'hf6; memory[5]=8'he3;                  // MUL BL
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0380 || (flags & 16'h0801)!==16'h0801)
   $fatal(1,"MUL byte high half failed AX=%h FLAGS=%h",ax,flags);

  // IMUL word and byte sign-extend the multiplier and product.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hfe; memory[2]=8'hff; // MOV AX,FFFEh
  memory[3]=8'hbb; memory[4]=8'h03; memory[5]=8'h00; // MOV BX,0003h
  memory[6]=8'hf7; memory[7]=8'heb;                  // IMUL BX
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hfffa || dx!==16'hffff || (flags & 16'h0801)!==16'h0000)
   $fatal(1,"IMUL word failed AX=%h DX=%h FLAGS=%h",ax,dx,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h40; // MOV AX,4000h
  memory[3]=8'hbb; memory[4]=8'h04; memory[5]=8'h00; // MOV BX,0004h
  memory[6]=8'hf7; memory[7]=8'heb;                  // IMUL BX
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0000 || dx!==16'h0001 || (flags & 16'h0801)!==16'h0801)
   $fatal(1,"IMUL word overflow failed AX=%h DX=%h FLAGS=%h",ax,dx,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hfe; memory[2]=8'h00; // MOV AX,00FEh
  memory[3]=8'hb3; memory[4]=8'h03;                  // MOV BL,03h
  memory[5]=8'hf6; memory[6]=8'heb;                  // IMUL BL
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hfffa || (flags & 16'h0801)!==16'h0000)
   $fatal(1,"IMUL byte failed AX=%h FLAGS=%h",ax,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h80; memory[2]=8'h00; // MOV AX,0080h
  memory[3]=8'hb3; memory[4]=8'h02;                  // MOV BL,02h
  memory[5]=8'hf6; memory[6]=8'heb;                  // IMUL BL
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hff00 || (flags & 16'h0801)!==16'h0801)
   $fatal(1,"IMUL byte overflow failed AX=%h FLAGS=%h",ax,flags);

  // DIV word and byte: AX gets quotient, DX/AH get remainder.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h10; memory[2]=8'h00; // MOV AX,0010h
  memory[3]=8'hba; memory[4]=8'h00; memory[5]=8'h00; // MOV DX,0000h
  memory[6]=8'hbb; memory[7]=8'h03; memory[8]=8'h00; // MOV BX,0003h
  memory[9]=8'hf7; memory[10]=8'hf3;                 // DIV BX
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0005 || dx!==16'h0001)
   $fatal(1,"DIV word failed AX=%h DX=%h",ax,dx);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h10; memory[2]=8'h00; // MOV AX,0010h
  memory[3]=8'hb3; memory[4]=8'h03;                  // MOV BL,03h
  memory[5]=8'hf6; memory[6]=8'hf3;                  // DIV BL
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0105) $fatal(1,"DIV byte failed AX=%h",ax);

  // IDIV word and byte divide signed DX:AX or AX operands.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hfb; memory[2]=8'hff; // MOV AX,FFFBh
  memory[3]=8'hba; memory[4]=8'hff; memory[5]=8'hff; // MOV DX,FFFFh
  memory[6]=8'hbb; memory[7]=8'h02; memory[8]=8'h00; // MOV BX,0002h
  memory[9]=8'hf7; memory[10]=8'hfb;                 // IDIV BX
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hfffe || dx!==16'hffff)
   $fatal(1,"IDIV word failed AX=%h DX=%h",ax,dx);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hfb; memory[2]=8'hff; // MOV AX,FFFBh
  memory[3]=8'hb3; memory[4]=8'h02;                  // MOV BL,02h
  memory[5]=8'hf6; memory[6]=8'hfb;                  // IDIV BL
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hfffe) $fatal(1,"IDIV byte failed AX=%h",ax);

  // MUL and DIV with memory operands.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc7; memory[1]=8'h06; memory[2]=8'h00; memory[3]=8'h01;
  memory[4]=8'h03; memory[5]=8'h00;                  // MOV word [0100],0003h
  memory[6]=8'hb8; memory[7]=8'h04; memory[8]=8'h00; // MOV AX,0004h
  memory[9]=8'hf7; memory[10]=8'h26; memory[11]=8'h00; memory[12]=8'h01; // MUL word [0100]
  memory[13]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h000c || dx!==16'h0000)
   $fatal(1,"MUL memory failed AX=%h DX=%h",ax,dx);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc6; memory[1]=8'h06; memory[2]=8'h02; memory[3]=8'h01; memory[4]=8'h03; // MOV byte [0102],03h
  memory[5]=8'hb8; memory[6]=8'h10; memory[7]=8'h00; // MOV AX,0010h
  memory[8]=8'hf6; memory[9]=8'h36; memory[10]=8'h02; memory[11]=8'h01; // DIV byte [0102]
  memory[12]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0105) $fatal(1,"DIV memory failed AX=%h",ax);

  // DAA/DAS correct packed BCD sums and differences in AL.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h09; memory[2]=8'h00; // MOV AX,0009h
  memory[3]=8'h04; memory[4]=8'h01;                  // ADD AL,01h
  memory[5]=8'h27;                                   // DAA
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0010 || flags[0]!==1'b0 || flags[4]!==1'b1 ||
      flags[2]!==1'b0 || flags[6]!==1'b0 || flags[7]!==1'b0)
   $fatal(1,"DAA failed AX=%h FLAGS=%h",ax,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h10; memory[2]=8'h00; // MOV AX,0010h
  memory[3]=8'h2c; memory[4]=8'h01;                  // SUB AL,01h
  memory[5]=8'h2f;                                   // DAS
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0009 || flags[0]!==1'b0 || flags[4]!==1'b1 ||
      flags[2]!==1'b1 || flags[6]!==1'b0 || flags[7]!==1'b0)
   $fatal(1,"DAS failed AX=%h FLAGS=%h",ax,flags);

  // A low-nibble DAS borrow from 00h produces CF even when the high-nibble
  // correction is not taken. Reassert AF through POPF without disturbingly
  // modifying AL, then adjust zero.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hbb; memory[4]=8'h10; memory[5]=8'h00; // MOV BX,0010h
  memory[6]=8'h53;                                   // PUSH BX
  memory[7]=8'h9d;                                   // POPF (AF=1, CF=0)
  memory[8]=8'hb0; memory[9]=8'h00;                  // MOV AL,00h
  memory[10]=8'h2f;                                  // DAS
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h00fa || flags[0]!==1'b1 || flags[4]!==1'b1 ||
      flags[7]!==1'b1 || sp!==16'h0200)
   $fatal(1,"DAS low-nibble borrow failed AX=%h FLAGS=%h SP=%h",
          ax,flags,sp);

  // AAA/AAS adjust unpacked BCD in AL and increment/decrement AH.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h09; memory[2]=8'h00; // MOV AX,0009h
  memory[3]=8'h04; memory[4]=8'h01;                  // ADD AL,01h
  memory[5]=8'h37;                                   // AAA
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0100 || flags[0]!==1'b1 || flags[4]!==1'b1)
   $fatal(1,"AAA failed AX=%h FLAGS=%h",ax,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'h2c; memory[4]=8'h01;                  // SUB AL,01h
  memory[5]=8'h3f;                                   // AAS
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hff09 || flags[0]!==1'b1 || flags[4]!==1'b1)
   $fatal(1,"AAS failed AX=%h FLAGS=%h",ax,flags);

  // AAM/AAD convert between binary and unpacked BCD in AX.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h2d; memory[2]=8'h00; // MOV AX,002Dh
  memory[3]=8'hd4; memory[4]=8'h0a;                  // AAM 0Ah
  memory[5]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0405) $fatal(1,"AAM failed AX=%h",ax);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h05; memory[2]=8'h04; // MOV AX,0405h
  memory[3]=8'hd5; memory[4]=8'h0a;                  // AAD 0Ah
  memory[5]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h002d) $fatal(1,"AAD failed AX=%h",ax);

  // AAM with a zero divisor raises divide error through vector 0, exactly like
  // DIV/IDIV overflow; it is not an illegal opcode.
  for (i=0;i<65536;i=i+1) memory[i]=8'h00;
  memory[16'h0000]=8'hea; memory[16'h0001]=8'hea;
  memory[16'h0002]=8'h00; memory[16'h0003]=8'h01;
  memory[16'h0004]=8'h00; // JMP 0001:00EA, doubles as vector 0 -> 0100:EAEA
  memory[16'h00fa]=8'hbc; memory[16'h00fb]=8'h00; memory[16'h00fc]=8'h02; // MOV SP,0200h
  memory[16'h00fd]=8'hb8; memory[16'h00fe]=8'h34; memory[16'h00ff]=8'h12; // MOV AX,1234h
  memory[16'h0100]=8'hd4; memory[16'h0101]=8'h00;                         // AAM 0 -> divide error
  memory[16'h0102]=8'hb9; memory[16'h0103]=8'h78; memory[16'h0104]=8'h56; // MOV CX,5678h
  memory[16'h0105]=8'hf4;
  memory[16'hfaea]=8'hba; memory[16'hfaeb]=8'h34; memory[16'hfaec]=8'h12; // MOV DX,1234h
  memory[16'hfaed]=8'hcf;                                                 // IRET
  reset_core(); wait_halt();
  if (ax!==16'h1234 || cx!==16'h5678 || dx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"AAM zero divisor failed AX=%h CX=%h DX=%h SP=%h",ax,cx,dx,sp);

  // String primitives: MOVS, LODS, STOS, SCAS and CMPS update SI/DI.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h5a;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'ha4;                                  // MOVSB
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (si!==16'h0101 || di!==16'h0201 || memory[16'h0200]!==8'h5a)
   $fatal(1,"MOVSB failed SI=%h DI=%h mem=%h",si,di,memory[16'h0200]);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h34; memory[16'h0101]=8'h12;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'ha5;                                  // MOVSW
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (si!==16'h0102 || di!==16'h0202 ||
      memory[16'h0200]!==8'h34 || memory[16'h0201]!==8'h12)
   $fatal(1,"MOVSW failed SI=%h DI=%h",si,di);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h7b;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'hbe; memory[4]=8'h00; memory[5]=8'h01; // MOV SI,0100h
  memory[6]=8'hac;                                  // LODSB
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h007b || si!==16'h0101)
   $fatal(1,"LODSB failed AX=%h SI=%h",ax,si);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h44; memory[2]=8'h00; // MOV AX,0044h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'haa;                                  // STOSB
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (di!==16'h0201 || memory[16'h0200]!==8'h44)
   $fatal(1,"STOSB failed DI=%h mem=%h",di,memory[16'h0200]);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0200]=8'h33;
  memory[0]=8'hb8; memory[1]=8'h33; memory[2]=8'h00; // MOV AX,0033h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hae;                                  // SCASB
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (di!==16'h0201 || flags[6]!==1'b1)
   $fatal(1,"SCASB failed DI=%h FLAGS=%h",di,flags);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h11; memory[16'h0200]=8'h11;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'ha6;                                  // CMPSB
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (si!==16'h0101 || di!==16'h0201 || flags[6]!==1'b1)
   $fatal(1,"CMPSB failed SI=%h DI=%h FLAGS=%h",si,di,flags);

  // REP MOVSB copies CX bytes from DS:SI to ES:DI.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h11; memory[16'h0101]=8'h22; memory[16'h0102]=8'h33;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hb9; memory[7]=8'h03; memory[8]=8'h00; // MOV CX,0003h
  memory[9]=8'hf3; memory[10]=8'ha4;                 // REP MOVSB
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (cx!==16'h0000 || si!==16'h0103 || di!==16'h0203 ||
      memory[16'h0200]!==8'h11 || memory[16'h0201]!==8'h22 || memory[16'h0202]!==8'h33)
   $fatal(1,"REP MOVSB failed CX=%h SI=%h DI=%h",cx,si,di);

  // Nine segment prefixes before REP exceed the original three-bit prefix
  // counter. An interrupt between REP iterations must still restart at the
  // first prefix byte at IP=0009h.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'haa; memory[16'h0101]=8'hbb;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hb9; memory[7]=8'h02; memory[8]=8'h00; // MOV CX,0002h
  for (i=0;i<9;i=i+1) memory[9+i]=8'h26;             // nine ES prefixes
  memory[18]=8'hf3; memory[19]=8'ha4;                // REP MOVSB
  memory[20]=8'hf4;
  reset_core();
  observed_restart_ip=16'hffff;
  cycles=0;
  while (!halted && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.is_string_op && dut.rep_active)
    observed_restart_ip=dut.rep_restart_ip;
  end
  if (!halted || observed_restart_ip!==16'h0009 ||
      cx!==16'h0000 || di!==16'h0202 || memory[16'h0200]!==8'haa ||
      memory[16'h0201]!==8'hbb)
   $fatal(1,"long-prefix REP restart failed IP=%h CX=%h DI=%h mem=%h%h",
          observed_restart_ip,cx,di,memory[16'h0201],memory[16'h0200]);

  // Word string forms move, load, store, scan and compare two bytes at once.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h34; memory[16'h0101]=8'h12;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hb8; memory[4]=8'h00; memory[5]=8'h00; // MOV AX,0000h
  memory[6]=8'had;                                  // LODSW
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1234 || si!==16'h0102)
   $fatal(1,"LODSW failed AX=%h SI=%h",ax,si);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hab;                                  // STOSW
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (di!==16'h0202 || memory[16'h0200]!==8'h34 || memory[16'h0201]!==8'h12)
   $fatal(1,"STOSW failed DI=%h",di);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0200]=8'h34; memory[16'h0201]=8'h12;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'haf;                                  // SCASW
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (di!==16'h0202 || flags[6]!==1'b1)
   $fatal(1,"SCASW failed DI=%h FLAGS=%h",di,flags);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h34; memory[16'h0101]=8'h12;
  memory[16'h0200]=8'h34; memory[16'h0201]=8'h12;
  memory[0]=8'hbe; memory[1]=8'h00; memory[2]=8'h01; // MOV SI,0100h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'ha7;                                  // CMPSW
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (si!==16'h0102 || di!==16'h0202 || flags[6]!==1'b1)
   $fatal(1,"CMPSW failed SI=%h DI=%h FLAGS=%h",si,di,flags);

  // DF=1 makes string instructions decrement SI and DI.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0101]=8'h5a;
  memory[0]=8'hfd;                                   // STD
  memory[1]=8'hbe; memory[2]=8'h01; memory[3]=8'h01; // MOV SI,0101h
  memory[4]=8'hbf; memory[5]=8'h01; memory[6]=8'h02; // MOV DI,0201h
  memory[7]=8'ha4;                                  // MOVSB
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (si!==16'h0100 || di!==16'h0200 || memory[16'h0201]!==8'h5a)
   $fatal(1,"MOVSB with DF=1 failed SI=%h DI=%h",si,di);

  // REP STOSB fills CX bytes, and REPE/REPNE SCASB terminate on ZF.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h44; memory[2]=8'h00; // MOV AX,0044h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hb9; memory[7]=8'h03; memory[8]=8'h00; // MOV CX,0003h
  memory[9]=8'hf3; memory[10]=8'haa;                 // REP STOSB
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (cx!==16'h0000 || di!==16'h0203 ||
      memory[16'h0200]!==8'h44 || memory[16'h0201]!==8'h44 || memory[16'h0202]!==8'h44)
   $fatal(1,"REP STOSB failed CX=%h DI=%h",cx,di);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0200]=8'h33; memory[16'h0201]=8'h33; memory[16'h0202]=8'h55;
  memory[0]=8'hb8; memory[1]=8'h33; memory[2]=8'h00; // MOV AX,0033h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hb9; memory[7]=8'h04; memory[8]=8'h00; // MOV CX,0004h
  memory[9]=8'hf3; memory[10]=8'hae;                 // REPE SCASB
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (di!==16'h0203 || cx!==16'h0001)
   $fatal(1,"REPE SCASB failed DI=%h CX=%h FLAGS=%h",di,cx,flags);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0200]=8'h33; memory[16'h0201]=8'h33; memory[16'h0202]=8'h55;
  memory[0]=8'hb8; memory[1]=8'h55; memory[2]=8'h00; // MOV AX,0055h
  memory[3]=8'hbf; memory[4]=8'h00; memory[5]=8'h02; // MOV DI,0200h
  memory[6]=8'hb9; memory[7]=8'h04; memory[8]=8'h00; // MOV CX,0004h
  memory[9]=8'hf2; memory[10]=8'hae;                 // REPNE SCASB
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (di!==16'h0203 || cx!==16'h0001)
   $fatal(1,"REPNE SCASB failed DI=%h CX=%h FLAGS=%h",di,cx,flags);

  // A maskable interrupt is sampled between REP iterations and resumes at the
  // REP prefix after IRET. The handler records the interrupted DI to prove the
  // interrupt landed mid-string (after one byte), not after the whole string.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0400;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h03;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0300
  memory[16'h0300]=8'hbb; memory[16'h0301]=8'h78; memory[16'h0302]=8'h56; // MOV BX,5678h
  memory[16'h0303]=8'h89; memory[16'h0304]=8'h3e; memory[16'h0305]=8'h00; memory[16'h0306]=8'h04; // MOV [0400],DI
  memory[16'h0307]=8'hcf;                         // IRET
  memory[16'h0100]=8'h11; memory[16'h0101]=8'h22; memory[16'h0102]=8'h33;
  memory[0]=8'hfb;                                // STI
  memory[1]=8'hbc; memory[2]=8'h00; memory[3]=8'h02; // MOV SP,0200h
  memory[4]=8'hb8; memory[5]=8'h00; memory[6]=8'h00; // MOV AX,0000h
  memory[7]=8'hbe; memory[8]=8'h00; memory[9]=8'h01; // MOV SI,0100h
  memory[10]=8'hbf; memory[11]=8'h00; memory[12]=8'h02; // MOV DI,0200h
  memory[13]=8'hb9; memory[14]=8'h03; memory[15]=8'h00; // MOV CX,0003h
  memory[16]=8'hf3; memory[17]=8'ha4;              // REP MOVSB
  memory[18]=8'hf4;                               // HLT
  reset_core();
  intr_sent=0;
  cycles=0;
  while (!halted && !illegal_opcode && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd24 && !intr_sent) begin
    intr=1'b1;
    intr_sent=1;
   end
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"REP interrupt trapped at IP=%h",ip);
  if (!halted) $fatal(1,"REP interrupt timeout IP=%h SP=%h SI=%h DI=%h",ip,sp,si,di);
  intr=1'b0;
  if (bx!==16'h5678 || cx!==16'h0000 || si!==16'h0103 || di!==16'h0203 || sp!==16'h0200)
   $fatal(1,"REP interrupt resume failed BX=%h CX=%h SI=%h DI=%h SP=%h",bx,cx,si,di,sp);
  if (memory[16'h0400]!==8'h01 || memory[16'h0401]!==8'h02)
   $fatal(1,"REP interrupt not taken mid-string DI_record=%h%h",memory[16'h0401],memory[16'h0400]);
  if (memory[16'h0200]!==8'h11 || memory[16'h0201]!==8'h22 || memory[16'h0202]!==8'h33)
   $fatal(1,"REP interrupt copy failed %h %h %h",memory[16'h0200],memory[16'h0201],memory[16'h0202]);

  // NMI is also sampled between REP iterations; it is not gated by IF and uses
  // vector 2. The handler records the interrupted DI to prove mid-string entry.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00;
  for (i=0;i<16'h0400;i=i+1) memory[i]=8'h00;
  memory[16'h0008]=8'h00; memory[16'h0009]=8'h03;
  memory[16'h000a]=8'h00; memory[16'h000b]=8'h00; // vector 2 -> 0000:0300
  memory[16'h0300]=8'hbb; memory[16'h0301]=8'h78; memory[16'h0302]=8'h56; // MOV BX,5678h
  memory[16'h0303]=8'h89; memory[16'h0304]=8'h3e; memory[16'h0305]=8'h00; memory[16'h0306]=8'h04; // MOV [0400],DI
  memory[16'h0307]=8'hcf;                         // IRET
  memory[16'h0100]=8'h11; memory[16'h0101]=8'h22; memory[16'h0102]=8'h33;
  memory[0]=8'heb; memory[1]=8'h0a;               // JMP short +0Ah -> 000Ch
  memory[16'h000c]=8'hbc; memory[16'h000d]=8'h00; memory[16'h000e]=8'h02; // MOV SP,0200h
  memory[16'h000f]=8'hb8; memory[16'h0010]=8'h00; memory[16'h0011]=8'h00; // MOV AX,0000h
  memory[16'h0012]=8'hbe; memory[16'h0013]=8'h00; memory[16'h0014]=8'h01; // MOV SI,0100h
  memory[16'h0015]=8'hbf; memory[16'h0016]=8'h00; memory[16'h0017]=8'h02; // MOV DI,0200h
  memory[16'h0018]=8'hb9; memory[16'h0019]=8'h03; memory[16'h001a]=8'h00; // MOV CX,0003h
  memory[16'h001b]=8'hf3; memory[16'h001c]=8'ha4; // REP MOVSB
  memory[16'h001d]=8'hf4;                         // HLT
  reset_core();
  cycles=0;
  while (dut.state!=6'd24 && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  nmi=1'b1;
  @(posedge clk);
  @(negedge clk); nmi=1'b0;
  cycles=0;
  while (!halted && !illegal_opcode && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (illegal_opcode) $fatal(1,"REP NMI trapped at IP=%h",ip);
  if (!halted) $fatal(1,"REP NMI timeout IP=%h SP=%h SI=%h DI=%h",ip,sp,si,di);
  if (bx!==16'h5678 || cx!==16'h0000 || si!==16'h0103 || di!==16'h0203 || sp!==16'h0200)
   $fatal(1,"REP NMI resume failed BX=%h CX=%h SI=%h DI=%h SP=%h",bx,cx,si,di,sp);
  if (memory[16'h0400]!==8'h01 || memory[16'h0401]!==8'h02)
   $fatal(1,"REP NMI not taken mid-string DI_record=%h%h",memory[16'h0401],memory[16'h0400]);
  if (memory[16'h0200]!==8'h11 || memory[16'h0201]!==8'h22 || memory[16'h0202]!==8'h33)
   $fatal(1,"REP NMI copy failed %h %h %h",memory[16'h0200],memory[16'h0201],memory[16'h0202]);

  // Immediate ALU groups: byte register ADD, sign-extended word SUB,
  // word memory ADD with imm16, and byte memory ADD with imm8.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0102]=8'h01;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,1
  memory[3]=8'h80; memory[4]=8'hc0; memory[5]=8'h02; // ADD AL,2
  memory[6]=8'h83; memory[7]=8'he8; memory[8]=8'h01; // SUB AX,1 (signext imm8)
  memory[9]=8'h89; memory[10]=8'h06; memory[11]=8'h00; memory[12]=8'h01; // MOV [0100],AX
  memory[13]=8'h81; memory[14]=8'h06; memory[15]=8'h00; memory[16]=8'h01;
  memory[17]=8'h34; memory[18]=8'h12; // ADD word [0100],1234h
  memory[19]=8'h80; memory[20]=8'h06; memory[21]=8'h02; memory[22]=8'h01;
  memory[23]=8'h05; // ADD byte [0102],5
  memory[24]=8'h8b; memory[25]=8'h1e; memory[26]=8'h00; memory[27]=8'h01; // MOV BX,[0100]
  memory[28]=8'h8a; memory[29]=8'h0e; memory[30]=8'h02; memory[31]=8'h01; // MOV CL,[0102]
  memory[32]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0002 || bx!==16'h1236 || cx!==16'h0006)
   $fatal(1,"immediate ALU group test failed AX=%h BX=%h CX=%h",ax,bx,cx);


  // Segment-register stack operations: PUSH/POP ES, CS, SS and DS.
  // Also verifies stack traffic always uses SS:SP and little-endian words.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h11; memory[5]=8'h11; // MOV AX,1111h
  memory[6]=8'h8e; memory[7]=8'hd8;                 // MOV DS,AX
  memory[8]=8'h1e;                                  // PUSH DS
  memory[9]=8'hb8; memory[10]=8'h00; memory[11]=8'h00;
  memory[12]=8'h8e; memory[13]=8'hd8;               // MOV DS,AX
  memory[14]=8'h07;                                 // POP ES
  memory[15]=8'h06;                                 // PUSH ES
  memory[16]=8'h07;                                 // POP ES
  memory[17]=8'h0e;                                 // PUSH CS
  memory[18]=8'h1f;                                 // POP DS
  memory[19]=8'h16;                                 // PUSH SS
  memory[20]=8'h07;                                 // POP ES
  memory[21]=8'h1e;                                 // PUSH DS
  memory[22]=8'h17;                                 // POP SS
  memory[23]=8'h06;                                 // PUSH ES
  memory[24]=8'h0f;                                 // POP CS (8086)
  memory[25]=8'hf4;
  reset_core(); wait_halt();
  if (cs!==16'h0000 || ds!==16'h0000 || ss!==16'h0000 || es!==16'h0000 || sp!==16'h0200)
   $fatal(1,"segment PUSH/POP failed DS=%h ES=%h SP=%h",ds,es,sp);
  if (memory[16'h01fe]!==8'h00 || memory[16'h01ff]!==8'h00)
   $fatal(1,"segment stack byte order/data mismatch");

  // POP CS must flush old-CS prefetched bytes and restart fetch at the
  // sequential IP under the new CS base. The old-CS byte at offset 0Bh is
  // deliberately invalid; HLT exists only at physical 001Bh (CS=1, IP=0Bh).
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h01; memory[5]=8'h00; // MOV AX,1
  memory[6]=8'h89; memory[7]=8'h06; memory[8]=8'h00; memory[9]=8'h02; // MOV [0200],AX
  memory[10]=8'h0f;                                // POP CS
  memory[11]=8'h00;                                // invalid if stale queue is used
  memory[16'h001b]=8'hf4;                          // HLT at new CS:IP
  reset_core(); wait_halt();
  if (cs!==16'h0001 || sp!==16'h0202 || ip!==16'h000c)
   $fatal(1,"POP CS prefetch restart failed CS=%h SP=%h IP=%h",cs,sp,ip);

  // FLAGS control: SAHF/LAHF, CLC/STC/CMC, CLI/STI and CLD/STD.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'h9e; // SAHF (AH=0 clears SF,ZF,AF,PF,CF)
  memory[4]=8'hf9; // STC
  memory[5]=8'hf5; // CMC
  memory[6]=8'hf9; // STC
  memory[7]=8'h9f; // LAHF (AH = FLAGS low byte)
  memory[8]=8'hfa; // CLI
  memory[9]=8'hfb; // STI
  memory[10]=8'hfd; // STD
  memory[11]=8'hfc; // CLD
  memory[12]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0300 || (flags & 16'h0603)!==16'h0203)
   $fatal(1,"FLAGS control test failed AX=%h FLAGS=%h",ax,flags);

  // CBW sign-extends AL into AX for both negative and positive operands.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h80; memory[2]=8'h00; // MOV AX,0080h
  memory[3]=8'h98;                                   // CBW -> FF80h
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hff80) $fatal(1,"CBW negative failed AX=%h",ax);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h7f; memory[2]=8'h00; // MOV AX,007Fh
  memory[3]=8'h98;                                   // CBW -> 007Fh
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h007f) $fatal(1,"CBW positive failed AX=%h",ax);

  // CWD sign-extends AX into DX.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h80; // MOV AX,8000h
  memory[3]=8'h99;                                   // CWD -> DX=FFFFh
  memory[4]=8'hb8; memory[5]=8'hff; memory[6]=8'h7f; // MOV AX,7FFFh
  memory[7]=8'h99;                                   // CWD -> DX=0000h
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h7fff || dx!==16'h0000)
   $fatal(1,"CWD test failed AX=%h DX=%h",ax,dx);

  // XCHG AX,r16 swaps the accumulator with another general register.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbb; memory[4]=8'h78; memory[5]=8'h56; // MOV BX,5678h
  memory[6]=8'hb9; memory[7]=8'hbc; memory[8]=8'h9a; // MOV CX,9ABCh
  memory[9]=8'h93;                                   // XCHG AX,BX
  memory[10]=8'h91;                                  // XCHG AX,CX
  memory[11]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h9abc || bx!==16'h1234 || cx!==16'h5678)
   $fatal(1,"XCHG AX,r16 failed AX=%h BX=%h CX=%h",ax,bx,cx);

  // PUSHF/POPF preserve the full FLAGS word through SS:SP. The original 8086
  // drives bits 15:12 high, so its reset FLAGS value is F002h.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h00; memory[5]=8'h00; // MOV AX,0000h
  memory[6]=8'h9e; // SAHF (clear arithmetic flags)
  memory[7]=8'hf9; // STC -> FLAGS=F003h
  memory[8]=8'h9c; // PUSHF
  memory[9]=8'hb8; memory[10]=8'h00; memory[11]=8'h00; // MOV AX,0000h
  memory[12]=8'h9e; // SAHF -> FLAGS=F002h
  memory[13]=8'h9d; // POPF -> FLAGS=F003h
  memory[14]=8'h9f; // LAHF -> AH=03h
  memory[15]=8'hf4;
  reset_core(); wait_halt();
  if (sp!==16'h0200 || ax!==16'h0300)
   $fatal(1,"PUSHF/POPF failed AX=%h SP=%h FLAGS=%h",ax,sp,flags);
  if (memory[16'h01fe]!==8'h03 || memory[16'h01ff]!==8'hf0)
   $fatal(1,"PUSHF stack bytes failed [%h,%h]",memory[16'h01fe],memory[16'h01ff]);

  // POPF setting TF defers the single-step trap by one instruction. Main
  // jumps over the fixed vector-1 table at 0004h-0007h; INC BX executes, then
  // vector 1 fires, and the handler clears TF in the saved FLAGS word.
  for (i=0;i<16'h0300;i=i+1) memory[i]=8'h00;
  memory[0]=8'heb; memory[1]=8'h06;                            // JMP 0008h
  memory[2]=8'h90; memory[3]=8'h90;                            // padding
  memory[16'h0004]=8'h00; memory[16'h0005]=8'h01;
  memory[16'h0006]=8'h00; memory[16'h0007]=8'h00; // vector 1 -> 0000:0100
  memory[16'h0100]=8'h89; memory[16'h0101]=8'he5;              // MOV BP,SP
  memory[16'h0102]=8'h81; memory[16'h0103]=8'h66; memory[16'h0104]=8'h04;
  memory[16'h0105]=8'hff; memory[16'h0106]=8'hfe;              // AND [BP+4],FEFFh
  memory[16'h0107]=8'hba; memory[16'h0108]=8'h78; memory[16'h0109]=8'h56; // MOV DX,5678h
  memory[16'h010a]=8'hcf;                                      // IRET
  memory[16'h0008]=8'hbc; memory[16'h0009]=8'h00; memory[16'h000a]=8'h02; // MOV SP,0200h
  memory[16'h000b]=8'hb8; memory[16'h000c]=8'h00; memory[16'h000d]=8'h01; // MOV AX,0100h (TF)
  memory[16'h000e]=8'h50;                                      // PUSH AX
  memory[16'h000f]=8'h9d;                                      // POPF -> TF=1, deferred
  memory[16'h0010]=8'h43;                                      // INC BX
  memory[16'h0011]=8'hb9; memory[16'h0012]=8'h34; memory[16'h0013]=8'h12; // MOV CX,1234h
  memory[16'h0014]=8'hf4;                                      // HLT
  intr=1'b0; nmi=1'b0; intr_vector=8'h00;
  reset_core(); wait_halt();
  if (bx!==16'h0001 || cx!==16'h1234 || dx!==16'h5678 ||
      sp!==16'h0200 || flags[8]!==1'b0)
   $fatal(1,"TF POPF single-step failed BX=%h CX=%h DX=%h SP=%h FLAGS=%h",
          bx,cx,dx,sp,flags);

  // IRET restoring TF=1 uses the same one-instruction deferral. The INT 10h
  // handler sets TF in the saved FLAGS, the following INC BX executes, and the
  // vector-1 handler clears TF again so the program can halt.
  for (i=0;i<16'h0400;i=i+1) memory[i]=8'h00;
  memory[0]=8'heb; memory[1]=8'h06;                            // JMP 0008h
  memory[2]=8'h90; memory[3]=8'h90;                            // padding
  memory[16'h0004]=8'h00; memory[16'h0005]=8'h01;
  memory[16'h0006]=8'h00; memory[16'h0007]=8'h00; // vector 1 -> 0000:0100
  memory[16'h0040]=8'h00; memory[16'h0041]=8'h02;
  memory[16'h0042]=8'h00; memory[16'h0043]=8'h00; // vector 10h -> 0000:0200
  memory[16'h0100]=8'h89; memory[16'h0101]=8'he5;              // MOV BP,SP
  memory[16'h0102]=8'h81; memory[16'h0103]=8'h66; memory[16'h0104]=8'h04;
  memory[16'h0105]=8'hff; memory[16'h0106]=8'hfe;              // AND [BP+4],FEFFh
  memory[16'h0107]=8'hba; memory[16'h0108]=8'h78; memory[16'h0109]=8'h56; // MOV DX,5678h
  memory[16'h010a]=8'hcf;                                      // IRET
  memory[16'h0200]=8'h89; memory[16'h0201]=8'he5;              // MOV BP,SP
  memory[16'h0202]=8'h81; memory[16'h0203]=8'h4e; memory[16'h0204]=8'h04;
  memory[16'h0205]=8'h00; memory[16'h0206]=8'h01;              // OR [BP+4],0100h
  memory[16'h0207]=8'hba; memory[16'h0208]=8'haa; memory[16'h0209]=8'haa; // MOV DX,AAAAh
  memory[16'h020a]=8'hcf;                                      // IRET
  memory[16'h0008]=8'hbc; memory[16'h0009]=8'h00; memory[16'h000a]=8'h02; // MOV SP,0200h
  memory[16'h000b]=8'hcd; memory[16'h000c]=8'h10;              // INT 10h
  memory[16'h000d]=8'h43;                                      // INC BX
  memory[16'h000e]=8'hb9; memory[16'h000f]=8'h34; memory[16'h0010]=8'h12; // MOV CX,1234h
  memory[16'h0011]=8'hf4;                                      // HLT
  intr=1'b0; nmi=1'b0; intr_vector=8'h00;
  reset_core(); wait_halt();
  if (bx!==16'h0001 || cx!==16'h1234 || dx!==16'h5678 ||
      sp!==16'h0200 || flags[8]!==1'b0)
   $fatal(1,"TF IRET single-step failed BX=%h CX=%h DX=%h SP=%h FLAGS=%h",
          bx,cx,dx,sp,flags);

  // TEST computes flags without writing the destination operand.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hf0; memory[2]=8'h00; // MOV AX,00F0h
  memory[3]=8'hb3; memory[4]=8'h0f;                 // MOV BL,0Fh
  memory[5]=8'h84; memory[6]=8'hd8;                 // TEST AL,BL
  memory[7]=8'h9f;                                  // LAHF
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h46f0 || bx!==16'h000f)
   $fatal(1,"TEST byte register failed AX=%h BX=%h",ax,bx);

  // XCHG r/m swaps register and byte-register operands without data loss.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbb; memory[4]=8'h78; memory[5]=8'h56; // MOV BX,5678h
  memory[6]=8'h87; memory[7]=8'hd8;                 // XCHG AX,BX
  memory[8]=8'h86; memory[9]=8'hd8;                 // XCHG AL,BL
  memory[10]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h5634 || bx!==16'h1278)
   $fatal(1,"XCHG register test failed AX=%h BX=%h",ax,bx);

  // XCHG with a memory operand reads and writes the data operand atomically.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbb; memory[4]=8'h78; memory[5]=8'h56; // MOV BX,5678h
  memory[6]=8'h89; memory[7]=8'h06; memory[8]=8'h00; memory[9]=8'h01; // MOV [0100],AX
  memory[10]=8'h87; memory[11]=8'h1e; memory[12]=8'h00; memory[13]=8'h01; // XCHG [0100],BX
  memory[14]=8'h8b; memory[15]=8'h0e; memory[16]=8'h00; memory[17]=8'h01; // MOV CX,[0100]
  memory[18]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1234 || bx!==16'h1234 || cx!==16'h5678)
   $fatal(1,"XCHG memory test failed AX=%h BX=%h CX=%h",ax,bx,cx);
  if (memory[16'h0100]!==8'h78 || memory[16'h0101]!==8'h56)
   $fatal(1,"XCHG memory bytes failed [%h,%h]",memory[16'h0100],memory[16'h0101]);

  // LEA loads the effective offset without performing a memory read.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbb; memory[1]=8'h00; memory[2]=8'h02; // MOV BX,0200h
  memory[3]=8'hbe; memory[4]=8'h10; memory[5]=8'h00; // MOV SI,0010h
  memory[6]=8'h8d; memory[7]=8'h40; memory[8]=8'h04; // LEA AX,[BX+SI+4]
  memory[9]=8'h8d; memory[10]=8'h0e; memory[11]=8'h00; memory[12]=8'h01; // LEA CX,[0100h]
  memory[13]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0214 || cx!==16'h0100)
   $fatal(1,"LEA test failed AX=%h CX=%h",ax,cx);

  // ADC adds the incoming carry flag as well as the source operand.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hff; memory[2]=8'hff; // MOV AX,FFFFh
  memory[3]=8'hbb; memory[4]=8'h01; memory[5]=8'h00; // MOV BX,0001h
  memory[6]=8'hf9;                                  // STC
  memory[7]=8'h11; memory[8]=8'hd8;                 // ADC AX,BX
  memory[9]=8'h9f;                                  // LAHF
  memory[10]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1301 || bx!==16'h0001)
   $fatal(1,"ADC test failed AX=%h BX=%h",ax,bx);

  // SBB subtracts the incoming carry flag as well as the source operand.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'hbb; memory[4]=8'h01; memory[5]=8'h00; // MOV BX,0001h
  memory[6]=8'hf9;                                  // STC
  memory[7]=8'h19; memory[8]=8'hd8;                 // SBB AX,BX
  memory[9]=8'h9f;                                  // LAHF
  memory[10]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h93fe || bx!==16'h0001)
   $fatal(1,"SBB test failed AX=%h BX=%h",ax,bx);

  // Accumulator byte immediate ALU updates AL and FLAGS without touching AH.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h12; memory[2]=8'h00; // MOV AX,0012h
  memory[3]=8'h04; memory[4]=8'h34;                 // ADD AL,34h
  memory[5]=8'h0c; memory[6]=8'h80;                 // OR AL,80h
  memory[7]=8'h9f;                                  // LAHF
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h86c6)
   $fatal(1,"accumulator byte immediate ALU failed AX=%h",ax);

  // Accumulator word immediate ALU, including a non-destructive CMP.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'h05; memory[4]=8'h01; memory[5]=8'h00; // ADD AX,0001h
  memory[6]=8'h2d; memory[7]=8'h02; memory[8]=8'h00; // SUB AX,0002h
  memory[9]=8'h3d; memory[10]=8'h33; memory[11]=8'h12; // CMP AX,1233h
  memory[12]=8'h9f;                                  // LAHF
  memory[13]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h4633)
   $fatal(1,"accumulator word immediate ALU failed AX=%h",ax);

  // Accumulator immediate TEST and ADC paths.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'hff; // MOV AX,FF00h
  memory[3]=8'ha8; memory[4]=8'h01;                 // TEST AL,01h
  memory[5]=8'h9f;                                  // LAHF
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h4600)
   $fatal(1,"accumulator immediate TEST failed AX=%h",ax);

  // F6/F7 /0 TEST r/m,imm8/16 must set FLAGS without writing the operand.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hf0; memory[2]=8'hf0; // MOV AX,F0F0h
  memory[3]=8'hf7; memory[4]=8'hc0; memory[5]=8'h0f; memory[6]=8'h00; // TEST AX,000Fh
  memory[7]=8'h9f;                                  // LAHF
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h46f0)
   $fatal(1,"TEST AX,imm16 register failed AX=%h",ax);

  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h00; // MOV AX,0034h
  memory[3]=8'hf6; memory[4]=8'hc0; memory[5]=8'h30; // TEST AL,30h
  memory[6]=8'h9f;                                  // LAHF
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0634)
   $fatal(1,"TEST AL,imm8 register failed AX=%h",ax);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'hf6; memory[4]=8'h06; memory[5]=8'h00; memory[6]=8'h01; // TEST byte [0100],imm8
  memory[7]=8'h0f;
  memory[8]=8'h9f;                                  // LAHF
  memory[9]=8'hf4;
  memory[16'h0100]=8'hf0;
  reset_core(); wait_halt();
  if (ax!==16'h4600 || memory[16'h0100]!==8'hf0)
   $fatal(1,"TEST byte [0100],imm8 failed AX=%h mem=%h",ax,memory[16'h0100]);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'hf7; memory[4]=8'h06; memory[5]=8'h00; memory[6]=8'h01; // TEST word [0100],imm16
  memory[7]=8'h0f; memory[8]=8'h00;
  memory[9]=8'h9f;                                  // LAHF
  memory[10]=8'hf4;
  memory[16'h0100]=8'h34; memory[16'h0101]=8'h12;
  reset_core(); wait_halt();
  if (ax!==16'h0200 || memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12)
   $fatal(1,"TEST word [0100],imm16 failed AX=%h mem=%h%h",ax,memory[16'h0101],memory[16'h0100]);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hfe; memory[2]=8'hff; // MOV AX,FFFEh
  memory[3]=8'hf9;                                  // STC
  memory[4]=8'h15; memory[5]=8'h01; memory[6]=8'h00; // ADC AX,0001h
  memory[7]=8'h9f;                                  // LAHF
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h5700)
   $fatal(1,"accumulator immediate ADC failed AX=%h",ax);

  // MOV r/m,imm8 and MOV r/m,imm16 for register and memory destinations.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc6; memory[1]=8'hc1; memory[2]=8'h5a; // MOV CL,5Ah
  memory[3]=8'hc7; memory[4]=8'hc3; memory[5]=8'hbc; memory[6]=8'h9a; // MOV BX,9ABCh
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (cx!==16'h005a || bx!==16'h9abc)
   $fatal(1,"MOV r/m,imm register failed CX=%h BX=%h",cx,bx);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc6; memory[1]=8'h06; memory[2]=8'h00; memory[3]=8'h01; memory[4]=8'h5a; // MOV byte [0100],5Ah
  memory[5]=8'hc7; memory[6]=8'h06; memory[7]=8'h02; memory[8]=8'h01; memory[9]=8'hbc; memory[10]=8'h9a; // MOV word [0102],9ABCh
  memory[11]=8'h8a; memory[12]=8'h06; memory[13]=8'h00; memory[14]=8'h01; // MOV AL,[0100]
  memory[15]=8'h8b; memory[16]=8'h1e; memory[17]=8'h02; memory[18]=8'h01; // MOV BX,[0102]
  memory[19]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h005a || bx!==16'h9abc)
   $fatal(1,"MOV r/m,imm memory failed AX=%h BX=%h",ax,bx);
  if (memory[16'h0100]!==8'h5a || memory[16'h0102]!==8'hbc || memory[16'h0103]!==8'h9a)
   $fatal(1,"MOV r/m,imm memory bytes failed");

  // INC/DEC r/m for both register and memory byte operands.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h41;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h01; // MOV AX,0100h
  memory[3]=8'hff; memory[4]=8'hc0;                 // INC AX
  memory[5]=8'hff; memory[6]=8'hc8;                 // DEC AX
  memory[7]=8'hfe; memory[8]=8'h06; memory[9]=8'h00; memory[10]=8'h01; // INC byte [0100]
  memory[11]=8'hfe; memory[12]=8'h0e; memory[13]=8'h00; memory[14]=8'h01; // DEC byte [0100]
  memory[15]=8'h8a; memory[16]=8'h06; memory[17]=8'h00; memory[18]=8'h01; // MOV AL,[0100]
  memory[19]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0141 || memory[16'h0100]!==8'h41)
   $fatal(1,"INC/DEC r/m failed AX=%h mem=%h",ax,memory[16'h0100]);

  // PUSH r/m16 via FF /6 for register and memory operands.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hbb; memory[4]=8'h34; memory[5]=8'h12; // MOV BX,1234h
  memory[6]=8'hff; memory[7]=8'hf3;                 // PUSH BX (FF /6)
  memory[8]=8'hc7; memory[9]=8'h06; memory[10]=8'h00; memory[11]=8'h01;
  memory[12]=8'h78; memory[13]=8'h56;               // MOV word [0100],5678h
  memory[14]=8'hff; memory[15]=8'h36; memory[16]=8'h00; memory[17]=8'h01; // PUSH word [0100]
  memory[18]=8'h59;                                 // POP CX
  memory[19]=8'h5a;                                 // POP DX
  memory[20]=8'hf4;
  reset_core(); wait_halt();
  if (sp!==16'h0200 || cx!==16'h5678 || dx!==16'h1234)
   $fatal(1,"PUSH r/m16 failed CX=%h DX=%h SP=%h",cx,dx,sp);

  // The FF /6 register form of PUSH SP has the same original-8086
  // pre-decrement quirk as the short 54h encoding.
  for (i=0;i<32;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hff; memory[4]=8'hf4;                 // PUSH SP (FF /6)
  memory[5]=8'h5b;                                   // POP BX
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if(sp!==16'h0200 || bx!==16'h01fe)
   $fatal(1,"FF /6 PUSH SP quirk failed BX=%h SP=%h",bx,sp);

  // POP r/m16 via 8F /0 for register and memory destinations.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h34; memory[5]=8'h12; // MOV AX,1234h
  memory[6]=8'h50;                                  // PUSH AX
  memory[7]=8'hb8; memory[8]=8'h00; memory[9]=8'h00; // MOV AX,0000h
  memory[10]=8'h8f; memory[11]=8'hc3;               // POP BX (8F /0)
  memory[12]=8'h53;                                 // PUSH BX
  memory[13]=8'hc7; memory[14]=8'h06; memory[15]=8'h00; memory[16]=8'h01;
  memory[17]=8'h00; memory[18]=8'h00;               // MOV word [0100],0000h
  memory[19]=8'h8f; memory[20]=8'h06; memory[21]=8'h00; memory[22]=8'h01; // POP word [0100]
  memory[23]=8'h8b; memory[24]=8'h0e; memory[25]=8'h00; memory[26]=8'h01; // MOV CX,[0100]
  memory[27]=8'hf4;
  reset_core(); wait_halt();
  if (bx!==16'h1234 || cx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"POP r/m16 failed BX=%h CX=%h SP=%h",bx,cx,sp);
  if (memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12)
   $fatal(1,"POP r/m16 memory bytes failed");

  // NOT r/m complements register and memory operands without changing FLAGS.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hf0; memory[2]=8'hf0; // MOV AX,F0F0h
  memory[3]=8'hf7; memory[4]=8'hd0;                 // NOT AX
  memory[5]=8'hc6; memory[6]=8'h06; memory[7]=8'h00; memory[8]=8'h01; memory[9]=8'h0f; // MOV byte [0100],0Fh
  memory[10]=8'hf6; memory[11]=8'h16; memory[12]=8'h00; memory[13]=8'h01; // NOT byte [0100]
  memory[14]=8'h8a; memory[15]=8'h06; memory[16]=8'h00; memory[17]=8'h01; // MOV AL,[0100]
  memory[18]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0ff0 || memory[16'h0100]!==8'hf0)
   $fatal(1,"NOT r/m failed AX=%h mem=%h",ax,memory[16'h0100]);

  // NEG r/m computes two's complement and updates the full flag set.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hf7; memory[4]=8'hd8;                 // NEG AX
  memory[5]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hffff) $fatal(1,"NEG register result failed AX=%h",ax);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hf7; memory[4]=8'hd8;                 // NEG AX
  memory[5]=8'h9f;                                  // LAHF
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h97ff) $fatal(1,"NEG register flags failed AX=%h",ax);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc7; memory[1]=8'h06; memory[2]=8'h00; memory[3]=8'h01;
  memory[4]=8'h05; memory[5]=8'h00;                 // MOV word [0100],0005h
  memory[6]=8'hf7; memory[7]=8'h1e; memory[8]=8'h00; memory[9]=8'h01; // NEG word [0100]
  memory[10]=8'h8b; memory[11]=8'h1e; memory[12]=8'h00; memory[13]=8'h01; // MOV BX,[0100]
  memory[14]=8'hf4;
  reset_core(); wait_halt();
  if (bx!==16'hfffb || memory[16'h0100]!==8'hfb || memory[16'h0101]!==8'hff)
   $fatal(1,"NEG memory failed BX=%h",bx);

  // MOV accumulator-memory: AL/AX loads from DS:moffs16.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h78; memory[16'h0101]=8'h56;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'ha0; memory[4]=8'h00; memory[5]=8'h01; // MOV AL,[0100]
  memory[6]=8'ha1; memory[7]=8'h00; memory[8]=8'h01; // MOV AX,[0100]
  memory[9]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h5678)
   $fatal(1,"MOV accumulator load failed AX=%h",ax);

  // MOV accumulator-memory: AL/AX stores to DS:moffs16.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'ha2; memory[4]=8'h00; memory[5]=8'h01; // MOV [0100],AL
  memory[6]=8'ha3; memory[7]=8'h02; memory[8]=8'h01; // MOV [0102],AX
  memory[9]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1234 || memory[16'h0100]!==8'h34 ||
      memory[16'h0102]!==8'h34 || memory[16'h0103]!==8'h12)
   $fatal(1,"MOV accumulator store failed AX=%h",ax);

  // Shift/rotate by one: SHL, SHR, ROL, ROR, RCL and RCR.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h80; // MOV AX,8001h
  memory[3]=8'hd1; memory[4]=8'he0;                 // SHL AX,1
  memory[5]=8'hd1; memory[6]=8'he8;                 // SHR AX,1
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001) $fatal(1,"SHL/SHR by one failed AX=%h",ax);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h80; // MOV AX,8001h
  memory[3]=8'hd1; memory[4]=8'hc0;                 // ROL AX,1
  memory[5]=8'hd1; memory[6]=8'hc8;                 // ROR AX,1
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h8001) $fatal(1,"ROL/ROR by one failed AX=%h",ax);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hd1; memory[4]=8'hc8;                 // ROR AX,1
  memory[5]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h8000 || flags[0]!==1'b1 || flags[11]!==1'b1)
   $fatal(1,"ROR by one flags failed AX=%h FLAGS=%h",ax,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h80; // MOV AX,8000h
  memory[3]=8'hf8;                                  // CLC
  memory[4]=8'hd1; memory[5]=8'hd0;                 // RCL AX,1
  memory[6]=8'hd1; memory[7]=8'hd8;                 // RCR AX,1
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h8000) $fatal(1,"RCL/RCR by one failed AX=%h",ax);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h80; // MOV AX,8000h
  memory[3]=8'hf8;                                  // CLC
  memory[4]=8'hd1; memory[5]=8'hd8;                 // RCR AX,1
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h4000 || flags[0]!==1'b0 || flags[11]!==1'b1)
   $fatal(1,"RCR by one flags failed AX=%h FLAGS=%h",ax,flags);

  // Shift/rotate by CL.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hb1; memory[4]=8'h03;                 // MOV CL,3
  memory[5]=8'hd3; memory[6]=8'he0;                 // SHL AX,CL
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0008) $fatal(1,"SHL by CL failed AX=%h",ax);

  // D1 /6 is the undocumented 8086 SAL/SHL alias for shift-by-one.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hd1; memory[4]=8'hf0;                 // SHL AX,1 (D1 /6 alias)
  memory[5]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0002) $fatal(1,"SHL /6 alias failed AX=%h",ax);

  // Original 8086 uses the full eight-bit CL count without masking; CL=32
  // must shift AX,0001h to zero rather than acting like count zero.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hb9; memory[4]=8'h20; memory[5]=8'h00; // MOV CX,0020h
  memory[6]=8'hd3; memory[7]=8'he0;                 // SHL AX,CL
  memory[8]=8'h9f;                                  // LAHF
  memory[9]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h4600) $fatal(1,"SHL CL=32 unmasked failed AX=%h",ax);

  // A zero CL count performs no shift and must leave FLAGS unchanged.
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hff; memory[2]=8'h7f; // MOV AX,7FFFh
  memory[3]=8'hbb; memory[4]=8'h01; memory[5]=8'h00; // MOV BX,0001h
  memory[6]=8'h01; memory[7]=8'hd8;                 // ADD AX,BX -> OF=1
  memory[8]=8'hb1; memory[9]=8'h00;                 // MOV CL,00h
  memory[10]=8'hd3; memory[11]=8'he0;               // SHL AX,CL (count zero)
  memory[12]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h8000 || (flags & 16'h0800)!==16'h0800)
   $fatal(1,"SHL CL=0 flags failed AX=%h FLAGS=%h",ax,flags);

  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h80; // MOV AX,8000h
  memory[3]=8'hb1; memory[4]=8'h04;                 // MOV CL,4
  memory[5]=8'hd3; memory[6]=8'hf8;                 // SAR AX,CL
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'hf800) $fatal(1,"SAR by CL failed AX=%h",ax);

  // Shift memory word and byte operands.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc7; memory[1]=8'h06; memory[2]=8'h00; memory[3]=8'h01;
  memory[4]=8'h03; memory[5]=8'h00;                 // MOV word [0100],0003h
  memory[6]=8'hd1; memory[7]=8'h26; memory[8]=8'h00; memory[9]=8'h01; // SHL word [0100],1
  memory[10]=8'h8b; memory[11]=8'h1e; memory[12]=8'h00; memory[13]=8'h01; // MOV BX,[0100]
  memory[14]=8'hf4;
  reset_core(); wait_halt();
  if (bx!==16'h0006 || memory[16'h0100]!==8'h06 || memory[16'h0101]!==8'h00)
   $fatal(1,"SHL memory word failed BX=%h",bx);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hc6; memory[1]=8'h06; memory[2]=8'h00; memory[3]=8'h01; memory[4]=8'h81; // MOV byte [0100],81h
  memory[5]=8'hd0; memory[6]=8'h2e; memory[7]=8'h00; memory[8]=8'h01; // SHR byte [0100],1
  memory[9]=8'h8a; memory[10]=8'h06; memory[11]=8'h00; memory[12]=8'h01; // MOV AL,[0100]
  memory[13]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0040 || memory[16'h0100]!==8'h40)
   $fatal(1,"SHR memory byte failed AX=%h mem=%h",ax,memory[16'h0100]);

  // XLAT reads DS:(BX+AL) into AL without disturbing AH.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0301]=8'ha5;
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h00; // MOV AX,0000h
  memory[3]=8'hbb; memory[4]=8'h00; memory[5]=8'h03; // MOV BX,0300h
  memory[6]=8'hb0; memory[7]=8'h01;                  // MOV AL,01h
  memory[8]=8'hd7;                                  // XLAT
  memory[9]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h00a5 || bx!==16'h0300)
   $fatal(1,"XLAT failed AX=%h BX=%h",ax,bx);

  // IN/OUT immediate forms: byte and word I/O transfer on the abstract
  // port bus, with little-endian word order for word transfers.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  for (i=0;i<256;i=i+1) io_ports[i]=8'h00;
  io_ports[16'h0010]=8'h5a;
  memory[0]=8'hb0; memory[1]=8'h00;                 // MOV AL,00h
  memory[2]=8'he4; memory[3]=8'h10;                 // IN AL,10h
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h005a) $fatal(1,"IN AL,imm8 failed AX=%h",ax);

  io_ports[16'h0020]=8'h34; io_ports[16'h0021]=8'h12;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'he5; memory[1]=8'h20;                 // IN AX,20h
  memory[2]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1234) $fatal(1,"IN AX,imm8 failed AX=%h",ax);

  for (i=0;i<256;i=i+1) io_ports[i]=8'h00;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb0; memory[1]=8'h7b;                 // MOV AL,7Bh
  memory[2]=8'he6; memory[3]=8'h30;                 // OUT 30h,AL
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (io_ports[16'h0030]!==8'h7b) $fatal(1,"OUT imm8,AL failed port=%h",io_ports[16'h0030]);

  for (i=0;i<256;i=i+1) io_ports[i]=8'h00;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'hef; memory[2]=8'hbe; // MOV AX,BEEFh
  memory[3]=8'he7; memory[4]=8'h40;                 // OUT 40h,AX
  memory[5]=8'hf4;
  reset_core(); wait_halt();
  if (io_ports[16'h0040]!==8'hef || io_ports[16'h0041]!==8'hbe)
   $fatal(1,"OUT imm8,AX failed [%h,%h]",io_ports[16'h0040],io_ports[16'h0041]);

  // IN/OUT DX forms use the low byte of DX as the 16-bit port address.
  for (i=0;i<256;i=i+1) io_ports[i]=8'h00;
  io_ports[16'h0050]=8'h5a;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hba; memory[1]=8'h50; memory[2]=8'h00; // MOV DX,0050h
  memory[3]=8'hec;                                  // IN AL,DX
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h005a) $fatal(1,"IN AL,DX failed AX=%h",ax);

  io_ports[16'h0060]=8'h34; io_ports[16'h0061]=8'h12;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hba; memory[1]=8'h60; memory[2]=8'h00; // MOV DX,0060h
  memory[3]=8'hed;                                  // IN AX,DX
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1234) $fatal(1,"IN AX,DX failed AX=%h",ax);

  for (i=0;i<256;i=i+1) io_ports[i]=8'h00;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hba; memory[1]=8'h70; memory[2]=8'h00; // MOV DX,0070h
  memory[3]=8'hb0; memory[4]=8'h3c;                 // MOV AL,3Ch
  memory[5]=8'hee;                                  // OUT DX,AL
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (io_ports[16'h0070]!==8'h3c) $fatal(1,"OUT DX,AL failed port=%h",io_ports[16'h0070]);

  for (i=0;i<256;i=i+1) io_ports[i]=8'h00;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hba; memory[1]=8'h80; memory[2]=8'h00; // MOV DX,0080h
  memory[3]=8'hb8; memory[4]=8'hcd; memory[5]=8'hab; // MOV AX,ABCDh
  memory[6]=8'hef;                                  // OUT DX,AX
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (io_ports[16'h0080]!==8'hcd || io_ports[16'h0081]!==8'hab)
   $fatal(1,"OUT DX,AX failed [%h,%h]",io_ports[16'h0080],io_ports[16'h0081]);

  // DX forms use the complete 16-bit DX value as the port address.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  io_ports[16'h1234]=8'h00;
  memory[0]=8'hba; memory[1]=8'h34; memory[2]=8'h12; // MOV DX,1234h
  memory[3]=8'hb0; memory[4]=8'h5a;                 // MOV AL,5Ah
  memory[5]=8'hee;                                  // OUT DX,AL
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (io_ports[16'h1234]!==8'h5a) $fatal(1,"OUT DX,AL high port failed port=%h",io_ports[16'h1234]);

  io_ports[16'h2345]=8'ha5;
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hba; memory[1]=8'h45; memory[2]=8'h23; // MOV DX,2345h
  memory[3]=8'hec;                                  // IN AL,DX
  memory[4]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h00a5) $fatal(1,"IN AL,DX high port failed AX=%h",ax);

  // INT imm8 pushes FLAGS, CS and IP, vectors through the interrupt table,
  // and IRET restores the saved architectural state.
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0040]=8'h00; memory[16'h0041]=8'h01;
  memory[16'h0042]=8'h00; memory[16'h0043]=8'h00; // vector 10h -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hf9;                                // STC
  memory[4]=8'hcd; memory[5]=8'h10;               // INT 10h
  memory[6]=8'hb9; memory[7]=8'h34; memory[8]=8'h12; // MOV CX,1234h
  memory[9]=8'hf4;
  reset_core(); wait_halt();
  if (bx!==16'h5678 || cx!==16'h1234 || sp!==16'h0200 || flags[0]!==1'b1)
   $fatal(1,"INT imm8/IRET failed BX=%h CX=%h SP=%h CF=%b",bx,cx,sp,flags[0]);

  // A segment prefix consumed by INT imm8 must not leak into the handler.
  for (i=0;i<16'h0400;i=i+1) memory[i]=8'h00;
  memory[16'h0040]=8'h00; memory[16'h0041]=8'h03;
  memory[16'h0042]=8'h00; memory[16'h0043]=8'h00; // vector 10h -> 0000:0300
  memory[16'h0300]=8'h89; memory[16'h0301]=8'h06; memory[16'h0302]=8'h00; memory[16'h0303]=8'h01; // MOV [0100],AX
  memory[16'h0304]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h10; memory[5]=8'h00; // MOV AX,0010h
  memory[6]=8'h8e; memory[7]=8'hc0;               // MOV ES,AX
  memory[8]=8'hb8; memory[9]=8'h34; memory[10]=8'h12; // MOV AX,1234h
  memory[11]=8'h26;                               // ES segment override
  memory[12]=8'hcd; memory[13]=8'h10;             // INT 10h
  memory[14]=8'hb9; memory[15]=8'h78; memory[16]=8'h56; // MOV CX,5678h
  memory[17]=8'hf4;                               // HLT
  reset_core(); wait_halt();
  if (ax!==16'h1234 || cx!==16'h5678 || es!==16'h0010 || sp!==16'h0200)
   $fatal(1,"INT prefix state failed AX=%h CX=%h ES=%h SP=%h",ax,cx,es,sp);
  if (memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12 || memory[16'h0200]!==8'h00)
   $fatal(1,"INT prefix leaked into handler: DS/ES targets %h %h %h %h",
          memory[16'h0100],memory[16'h0101],memory[16'h0200],memory[16'h0201]);

  // INT3 uses vector 3 and is a one-byte trap.
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h000c]=8'h00; memory[16'h000d]=8'h01;
  memory[16'h000e]=8'h00; memory[16'h000f]=8'h00; // vector 3 -> 0000:0100
  memory[16'h0100]=8'h40;                         // INC AX
  memory[16'h0101]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h00; memory[5]=8'h00; // MOV AX,0000h
  memory[6]=8'hcc;                                // INT3
  memory[7]=8'hb9; memory[8]=8'h34; memory[9]=8'h12; // MOV CX,1234h
  memory[10]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001 || cx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"INT3/IRET failed AX=%h CX=%h SP=%h",ax,cx,sp);

  // INTO traps to vector 4 when OF is set and otherwise falls through.
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0010]=8'h00; memory[16'h0011]=8'h01;
  memory[16'h0012]=8'h00; memory[16'h0013]=8'h00; // vector 4 -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'hff; memory[5]=8'h7f; // MOV AX,7FFFh
  memory[6]=8'hb9; memory[7]=8'h01; memory[8]=8'h00; // MOV CX,0001h
  memory[9]=8'h01; memory[10]=8'hc8;               // ADD AX,CX -> 8000h, OF=1
  memory[11]=8'hce;                                // INTO
  memory[12]=8'hba; memory[13]=8'h34; memory[14]=8'h12; // MOV DX,1234h
  memory[15]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h8000 || bx!==16'h5678 || dx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"INTO taken failed AX=%h BX=%h DX=%h SP=%h",ax,bx,dx,sp);

  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0010]=8'h00; memory[16'h0011]=8'h01;
  memory[16'h0012]=8'h00; memory[16'h0013]=8'h00; // vector 4 -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h (OF=0)
  memory[3]=8'hce;                                // INTO not taken
  memory[4]=8'hba; memory[5]=8'h34; memory[6]=8'h12; // MOV DX,1234h
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001 || bx!==16'h0000 || dx!==16'h1234)
   $fatal(1,"INTO not taken failed AX=%h BX=%h DX=%h",ax,bx,dx);

  // Divide error is vector 0. Reset code at 00000 is a far jump to main,
  // and its bytes also encode vector 0 as 0100:EAEA, where the handler lives.
  for (i=0;i<65536;i=i+1) memory[i]=8'h00;
  memory[16'h0000]=8'hea; memory[16'h0001]=8'hea;
  memory[16'h0002]=8'h00; memory[16'h0003]=8'h01;
  memory[16'h0004]=8'h00; // JMP 0001:00EA, doubles as vector 0 -> 0100:EAEA
  memory[16'h00fa]=8'hbc; memory[16'h00fb]=8'h00; memory[16'h00fc]=8'h02; // MOV SP,0200h
  memory[16'h00fd]=8'hb8; memory[16'h00fe]=8'h01; memory[16'h00ff]=8'h00; // MOV AX,0001h
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h00; memory[16'h0102]=8'h00; // MOV BX,0000h
  memory[16'h0103]=8'hf7; memory[16'h0104]=8'hf3;                        // DIV BX -> divide error
  memory[16'h0105]=8'hb9; memory[16'h0106]=8'h78; memory[16'h0107]=8'h56; // MOV CX,5678h
  memory[16'h0108]=8'hf4;
  memory[16'hfaea]=8'hba; memory[16'hfaeb]=8'h34; memory[16'hfaec]=8'h12; // MOV DX,1234h
  memory[16'hfaed]=8'hcf;                                                // IRET
  reset_core(); wait_halt();
  if (ax!==16'h0001 || bx!==16'h0000 || cx!==16'h5678 || dx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"divide error vector 0 failed AX=%h BX=%h CX=%h DX=%h SP=%h",ax,bx,cx,dx,sp);

  // Maskable external interrupt uses the intr_vector input when IF is set.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h01;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hfb;                                // STI
  memory[4]=8'hb9; memory[5]=8'h34; memory[6]=8'h12; // MOV CX,1234h
  memory[7]=8'hf4;
  reset_core();
  intr=1'b1;
  cycles=0;
  while (cycles<2000 && !(dut.state==6'd15 && !intr)) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"external INTR trapped at IP=%h",ip);
  if (!halted) $fatal(1,"external INTR timeout IP=%h SP=%h",ip,sp);
  intr=1'b0;
  if (bx!==16'h5678 || cx!==16'h1234 || sp!==16'h0200)
   $fatal(1,"external INTR failed BX=%h CX=%h SP=%h",bx,cx,sp);

  // INTA# handshake: the interrupt controller supplies the vector during the
  // second INTA cycle. Keep intr_vector invalid until INTA# is first asserted,
  // proving the vector is not sampled at the interrupt boundary.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00; hold=1'b0;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h01;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hfb;                                // STI
  memory[4]=8'hb9; memory[5]=8'h34; memory[6]=8'h12; // MOV CX,1234h
  memory[7]=8'hf4;                                // HLT
  reset_core();
  intr=1'b1;
  cycles=0;
  while (inta_n!==1'b0 && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (cycles>=2000) $fatal(1,"INTA# never asserted");
  intr_vector=8'h20;
  cycles=0;
  while (!halted && !illegal_opcode && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"INTA handshake trapped at IP=%h",ip);
  if (!halted) $fatal(1,"INTA handshake timeout IP=%h SP=%h",ip,sp);
  intr=1'b0;
  if (bx!==16'h5678 || cx!==16'h1234 || sp!==16'h0200 || inta_n!==1'b1)
   $fatal(1,"INTA handshake failed BX=%h CX=%h SP=%h INTA#=%b",bx,cx,sp,inta_n);

  // STI must delay maskable-interrupt recognition until after the next
  // instruction, so STI; HLT reaches HLT even with INTR already asserted.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h01;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0100
  memory[16'h0100]=8'hcf;                         // IRET
  memory[0]=8'hfb;                                // STI
  memory[1]=8'hf4;                                // HLT
  reset_core();
  intr=1'b1;
  wait_halt();
  intr=1'b0;

  // A prefix consumed by HLT must not leak into the interrupt handler that
  // wakes the halted core. Without the fix, ES:0100 would be written instead
  // of DS:0100 by the handler's first memory access.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0400;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h03;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0300
  memory[16'h0300]=8'hbb; memory[16'h0301]=8'h78; memory[16'h0302]=8'h56; // MOV BX,5678h
  memory[16'h0303]=8'h89; memory[16'h0304]=8'h06; memory[16'h0305]=8'h00; memory[16'h0306]=8'h01; // MOV [0100],AX
  memory[16'h0307]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h10; memory[5]=8'h00; // MOV AX,0010h
  memory[6]=8'h8e; memory[7]=8'hc0;               // MOV ES,AX
  memory[8]=8'hb8; memory[9]=8'h34; memory[10]=8'h12; // MOV AX,1234h
  memory[11]=8'hfb;                               // STI
  memory[12]=8'h26;                               // ES segment override
  memory[13]=8'hf4;                               // HLT
  memory[14]=8'hf4;                               // HLT after IRET
  reset_core();
  intr=1'b1;
  cycles=0;
  while (cycles<2000 && !(dut.state==6'd15 && !intr)) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"HLT prefix wake trapped at IP=%h",ip);
  if (!halted) $fatal(1,"HLT prefix wake timeout IP=%h SP=%h",ip,sp);
  intr=1'b0;
  if (ax!==16'h1234 || bx!==16'h5678 || es!==16'h0010 || sp!==16'h0200)
   $fatal(1,"HLT prefix wake state failed AX=%h BX=%h ES=%h SP=%h",ax,bx,es,sp);
  if (memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12 || memory[16'h0200]!==8'h00)
   $fatal(1,"HLT prefix leaked into handler: DS/ES targets %h %h %h %h",
          memory[16'h0100],memory[16'h0101],memory[16'h0200],memory[16'h0201]);

  // STI delays INTR until after the full next instruction, including any
  // segment-override prefix. The ES override below must survive and direct
  // the MOV to ES:0100 (physical 0200h), not DS:0100 (physical 0100h).
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0400;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h03;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0300
  memory[16'h0300]=8'hbb; memory[16'h0301]=8'h78; memory[16'h0302]=8'h56; // MOV BX,5678h
  memory[16'h0303]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h10; memory[5]=8'h00; // MOV AX,0010h
  memory[6]=8'h8e; memory[7]=8'hc0;               // MOV ES,AX
  memory[8]=8'hb8; memory[9]=8'h34; memory[10]=8'h12; // MOV AX,1234h
  memory[11]=8'hfb;                               // STI
  memory[12]=8'h26;                               // ES segment override
  memory[13]=8'h89; memory[14]=8'h06; memory[15]=8'h00; memory[16]=8'h01; // MOV [0100],AX
  memory[17]=8'hf4;                               // HLT
  reset_core();
  intr=1'b1;
  cycles=0;
  while (!halted && !illegal_opcode && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"STI prefix INTR trapped at IP=%h",ip);
  if (!halted) $fatal(1,"STI prefix INTR timeout IP=%h SP=%h",ip,sp);
  intr=1'b0;
  if (ax!==16'h1234 || bx!==16'h5678 || es!==16'h0010)
   $fatal(1,"STI prefix INTR state failed AX=%h BX=%h ES=%h",ax,bx,es);
  if (memory[16'h0200]!==8'h34 || memory[16'h0201]!==8'h12 || memory[16'h0100]!==8'h00)
   $fatal(1,"STI prefix override lost: DS/ES targets %h %h %h %h",
          memory[16'h0100],memory[16'h0101],memory[16'h0200],memory[16'h0201]);

  // MOV SS inhibits interrupt recognition until after the next instruction.
  // STI is consumed by MOV SS; the MOV SS inhibit must then protect the
  // ES-prefixed MOV and keep its ES:0100 target intact.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0600;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h05;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0500
  memory[16'h0500]=8'hbb; memory[16'h0501]=8'h78; memory[16'h0502]=8'h56; // MOV BX,5678h
  memory[16'h0503]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h10; memory[5]=8'h00; // MOV AX,0010h
  memory[6]=8'h8e; memory[7]=8'hc0;               // MOV ES,AX
  memory[8]=8'hb8; memory[9]=8'h20; memory[10]=8'h00; // MOV AX,0020h
  memory[11]=8'hfb;                               // STI
  memory[12]=8'h8e; memory[13]=8'hd0;             // MOV SS,AX
  memory[14]=8'h26;                               // ES segment override
  memory[15]=8'h89; memory[16]=8'h06; memory[17]=8'h00; memory[18]=8'h01; // MOV [0100],AX
  memory[19]=8'hf4;                               // HLT
  reset_core();
  intr=1'b1;
  cycles=0;
  while (!halted && !illegal_opcode && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"MOV SS INTR trapped at IP=%h",ip);
  if (!halted) $fatal(1,"MOV SS INTR timeout IP=%h SP=%h",ip,sp);
  intr=1'b0;
  if (ax!==16'h0020 || bx!==16'h5678 || ss!==16'h0020 || es!==16'h0010 || sp!==16'h0200)
   $fatal(1,"MOV SS INTR state failed AX=%h BX=%h SS=%h ES=%h SP=%h",ax,bx,ss,es,sp);
  if (memory[16'h0200]!==8'h20 || memory[16'h0201]!==8'h00 || memory[16'h0100]!==8'h00)
   $fatal(1,"MOV SS override lost: DS/ES targets %h %h %h %h",
          memory[16'h0100],memory[16'h0101],memory[16'h0200],memory[16'h0201]);

  // POP SS has the same one-instruction interrupt inhibit as MOV SS.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0600;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h05;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0500
  memory[16'h0500]=8'hbb; memory[16'h0501]=8'h78; memory[16'h0502]=8'h56; // MOV BX,5678h
  memory[16'h0503]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h20; memory[5]=8'h00; // MOV AX,0020h
  memory[6]=8'h89; memory[7]=8'h06; memory[8]=8'h00; memory[9]=8'h02; // MOV [0200],AX
  memory[10]=8'hb8; memory[11]=8'h10; memory[12]=8'h00; // MOV AX,0010h
  memory[13]=8'h8e; memory[14]=8'hc0;             // MOV ES,AX
  memory[15]=8'hfb;                               // STI
  memory[16]=8'h17;                               // POP SS
  memory[17]=8'h26;                               // ES segment override
  memory[18]=8'h89; memory[19]=8'h06; memory[20]=8'h00; memory[21]=8'h01; // MOV [0100],AX
  memory[22]=8'hf4;                               // HLT
  reset_core();
  intr=1'b1;
  cycles=0;
  while (!halted && !illegal_opcode && cycles<2000) begin
   @(negedge clk);
   cycles=cycles+1;
   if (dut.state==6'd35) intr=1'b0;
  end
  if (illegal_opcode) $fatal(1,"POP SS INTR trapped at IP=%h",ip);
  if (!halted) $fatal(1,"POP SS INTR timeout IP=%h SP=%h",ip,sp);
  intr=1'b0;
  if (ax!==16'h0010 || bx!==16'h5678 || ss!==16'h0020 || es!==16'h0010 || sp!==16'h0202)
   $fatal(1,"POP SS INTR state failed AX=%h BX=%h SS=%h ES=%h SP=%h stack=%h%h",
          ax,bx,ss,es,sp,memory[16'h01ff],memory[16'h01fe]);
  if (memory[16'h0200]!==8'h10 || memory[16'h0201]!==8'h00 || memory[16'h0100]!==8'h00)
   $fatal(1,"POP SS override lost: DS/ES targets %h %h %h %h",
          memory[16'h0100],memory[16'h0101],memory[16'h0200],memory[16'h0201]);

  // NMI is edge-triggered, not gated by IF, and uses vector 2.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0008]=8'h00; memory[16'h0009]=8'h01;
  memory[16'h000a]=8'h00; memory[16'h000b]=8'h00; // vector 2 -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'h01; memory[5]=8'h00; // MOV AX,0001h
  memory[6]=8'hf4;
  reset_core();
  nmi=1'b1;
  @(posedge clk);
  @(negedge clk); nmi=1'b0;
  wait_halt();
  if (bx!==16'h5678 || ax!==16'h0001 || sp!==16'h0200)
   $fatal(1,"NMI failed BX=%h AX=%h SP=%h",bx,ax,sp);

  // NMI is not blocked by the MOV SS/POP SS interrupt inhibit. A pending NMI
  // must be recognized at the boundary immediately after MOV SS, before the
  // following instruction executes; the handler records the interrupted IP.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00;
  for (i=0;i<16'h0300;i=i+1) memory[i]=8'h00;
  memory[0]=8'heb; memory[1]=8'h0a;                            // JMP 000Ch
  memory[2]=8'h90; memory[3]=8'h90;                            // padding
  memory[16'h0008]=8'h00; memory[16'h0009]=8'h01;
  memory[16'h000a]=8'h00; memory[16'h000b]=8'h00; // vector 2 -> 0000:0100
  memory[16'h0100]=8'h89; memory[16'h0101]=8'he5;              // MOV BP,SP
  memory[16'h0102]=8'h8b; memory[16'h0103]=8'h4e; memory[16'h0104]=8'h00; // MOV CX,[BP]
  memory[16'h0105]=8'hba; memory[16'h0106]=8'h78; memory[16'h0107]=8'h56; // MOV DX,5678h
  memory[16'h0108]=8'hcf;                                      // IRET
  memory[16'h000c]=8'hbc; memory[16'h000d]=8'h00; memory[16'h000e]=8'h02; // MOV SP,0200h
  memory[16'h000f]=8'hb8; memory[16'h0010]=8'h10; memory[16'h0011]=8'h00; // MOV AX,0010h
  memory[16'h0012]=8'h8e; memory[16'h0013]=8'hd0;              // MOV SS,AX
  memory[16'h0014]=8'hbb; memory[16'h0015]=8'h01; memory[16'h0016]=8'h00; // MOV BX,0001h
  memory[16'h0017]=8'hf4;                                      // HLT
  reset_core();
  cycles=0;
  while (!(dut.state==6'd11 && dut.opcode==8'h8e) && cycles<2000) begin
   @(negedge clk); cycles=cycles+1;
  end
  if (cycles>=2000) $fatal(1,"NMI inhibit test never reached MOV SS execute");
  nmi=1'b1;
  @(posedge clk);
  @(negedge clk); nmi=1'b0;
  wait_halt();
  if (bx!==16'h0001 || cx!==16'h0014 || dx!==16'h5678 || sp!==16'h0200)
   $fatal(1,"NMI inhibit bypass failed BX=%h CX=%h DX=%h SP=%h",bx,cx,dx,sp);

  // HLT wakes on NMI even with IF clear, resumes at the next instruction,
  // and then halts again after the handler returns.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0008]=8'h00; memory[16'h0009]=8'h01;
  memory[16'h000a]=8'h00; memory[16'h000b]=8'h00; // vector 2 -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hf4;                                // HLT
  memory[1]=8'hb8; memory[2]=8'h34; memory[3]=8'h12; // MOV AX,1234h
  memory[4]=8'hf4;                                // HLT
  reset_core();
  cycles=0;
  while (!halted && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (!halted) $fatal(1,"HLT did not halt before NMI");
  nmi=1'b1;
  @(posedge clk);
  @(negedge clk); nmi=1'b0;
  cycles=0;
  while (halted && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (halted) $fatal(1,"HLT did not wake on NMI");
  cycles=0;
  while (!halted && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (!halted) $fatal(1,"HLT did not re-halt after NMI wake");
  if (ax!==16'h1234 || bx!==16'h5678)
   $fatal(1,"HLT NMI wake failed AX=%h BX=%h",ax,bx);

  // Maskable INTR also wakes HLT when IF is set.
  intr=1'b0; nmi=1'b0; intr_vector=8'h20;
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h01;
  memory[16'h0082]=8'h00; memory[16'h0083]=8'h00; // vector 20h -> 0000:0100
  memory[16'h0100]=8'hbb; memory[16'h0101]=8'h78; memory[16'h0102]=8'h56; // MOV BX,5678h
  memory[16'h0103]=8'hcf;                         // IRET
  memory[0]=8'hfb;                                // STI
  memory[1]=8'hf4;                                // HLT
  memory[2]=8'hb8; memory[3]=8'h34; memory[4]=8'h12; // MOV AX,1234h
  memory[5]=8'hf4;                                // HLT
  reset_core();
  cycles=0;
  while (!halted && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (!halted) $fatal(1,"HLT did not halt before INTR");
  intr=1'b1;
  cycles=0;
  while (halted && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (halted) $fatal(1,"HLT did not wake on INTR");
  intr=1'b0;
  cycles=0;
  while (!halted && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (!halted) $fatal(1,"HLT did not re-halt after INTR wake");
  if (ax!==16'h1234 || bx!==16'h5678)
   $fatal(1,"HLT INTR wake failed AX=%h BX=%h",ax,bx);

  // LOCK is accepted as a prefix and does not change the following instruction.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hf0; memory[1]=8'h40; // LOCK INC AX
  memory[2]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001) $fatal(1,"LOCK prefix failed AX=%h",ax);

  // ESC consumes ModR/M and any displacement without changing CPU state.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hd8; memory[4]=8'hc8;                 // ESC register form
  memory[5]=8'h40;                                  // INC AX
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0002) $fatal(1,"ESC register form failed AX=%h",ax);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'hd9; memory[4]=8'h0e; memory[5]=8'h00; memory[6]=8'h01; // ESC [0100]
  memory[7]=8'h40;                                  // INC AX
  memory[8]=8'hf4;
  esc_memory_reads=0;
  reset_core(); wait_halt();
  if (ax!==16'h0002) $fatal(1,"ESC memory form failed AX=%h",ax);
  if (esc_memory_reads==0) $fatal(1,"ESC memory form performed no bus read");

  // SALC (D6) sets AL from CF without changing FLAGS.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hf9;                                  // STC
  memory[4]=8'hd6;                                  // SALC -> AL=FFh
  memory[5]=8'h89; memory[6]=8'hc3;                 // MOV BX,AX
  memory[7]=8'hf8;                                  // CLC
  memory[8]=8'hd6;                                  // SALC -> AL=00h
  memory[9]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h1200 || bx!==16'h12ff)
   $fatal(1,"SALC failed AX=%h BX=%h",ax,bx);

  // Near relative JMP rel16 reloads IP and flushes prefetch.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,0001h
  memory[3]=8'he9; memory[4]=8'h01; memory[5]=8'h00; // JMP +1 -> offset 7
  memory[6]=8'h40;                                  // skipped INC AX
  memory[7]=8'h40;                                  // INC AX
  memory[8]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0002) $fatal(1,"near JMP rel16 failed AX=%h",ax);

  // FF /2 CALL r/m16 (near indirect) and FF /4 JMP r/m16 (near indirect).
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hbb; memory[4]=8'h10; memory[5]=8'h00; // MOV BX,0010h
  memory[6]=8'hff; memory[7]=8'hd3;                 // CALL BX
  memory[8]=8'hb9; memory[9]=8'h78; memory[10]=8'h56; // MOV CX,5678h
  memory[11]=8'hf4;
  memory[16'h0010]=8'hb8; memory[16'h0011]=8'h34; memory[16'h0012]=8'h12; // MOV AX,1234h
  memory[16'h0013]=8'hc3;                         // RET
  reset_core(); wait_halt();
  if (ax!==16'h1234 || cx!==16'h5678 || sp!==16'h0200)
   $fatal(1,"CALL r/m16 register failed AX=%h CX=%h SP=%h",ax,cx,sp);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbb; memory[1]=8'h06; memory[2]=8'h00; // MOV BX,0006h
  memory[3]=8'hff; memory[4]=8'he3;                 // JMP BX
  memory[5]=8'h40;                                  // skipped INC AX
  memory[6]=8'h40;                                  // INC AX
  memory[7]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001) $fatal(1,"JMP r/m16 register failed AX=%h",ax);

  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h10; memory[16'h0101]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hff; memory[4]=8'h16; memory[5]=8'h00; memory[6]=8'h01; // CALL [0100]
  memory[7]=8'hb9; memory[8]=8'h78; memory[9]=8'h56; // MOV CX,5678h
  memory[10]=8'hf4;
  memory[16'h0010]=8'hb8; memory[16'h0011]=8'h34; memory[16'h0012]=8'h12; // MOV AX,1234h
  memory[16'h0013]=8'hc3;                         // RET
  reset_core(); wait_halt();
  if (ax!==16'h1234 || cx!==16'h5678 || sp!==16'h0200)
   $fatal(1,"CALL r/m16 memory failed AX=%h CX=%h SP=%h",ax,cx,sp);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h05; memory[16'h0101]=8'h00;
  memory[0]=8'hff; memory[1]=8'h26; memory[2]=8'h00; memory[3]=8'h01; // JMP [0100]
  memory[4]=8'h40;                                  // skipped INC AX
  memory[5]=8'h40;                                  // INC AX
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001) $fatal(1,"JMP r/m16 memory failed AX=%h",ax);

  // FF /3 CALL far m16:16 and FF /5 JMP far m16:16.
  for (i=0;i<16'h0120;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h20; memory[16'h0101]=8'h00;
  memory[16'h0102]=8'h00; memory[16'h0103]=8'h00; // far pointer 0000:0020
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hff; memory[4]=8'h1e; memory[5]=8'h00; memory[6]=8'h01; // CALL far [0100]
  memory[7]=8'hb9; memory[8]=8'h78; memory[9]=8'h56; // MOV CX,5678h
  memory[10]=8'hf4;
  memory[16'h0020]=8'hb8; memory[16'h0021]=8'h34; memory[16'h0022]=8'h12; // MOV AX,1234h
  memory[16'h0023]=8'hcb;                         // RET far
  reset_core(); wait_halt();
  if (ax!==16'h1234 || cx!==16'h5678 || sp!==16'h0200 || cs!==16'h0000)
   $fatal(1,"CALL far r/m16 memory failed AX=%h CX=%h SP=%h CS=%h",ax,cx,sp,cs);

  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[16'h0100]=8'h05; memory[16'h0101]=8'h00;
  memory[16'h0102]=8'h00; memory[16'h0103]=8'h00; // far pointer 0000:0005
  memory[0]=8'hff; memory[1]=8'h2e; memory[2]=8'h00; memory[3]=8'h01; // JMP far [0100]
  memory[4]=8'h40;                                  // skipped INC AX
  memory[5]=8'h40;                                  // INC AX
  memory[6]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001) $fatal(1,"JMP far r/m16 memory failed AX=%h",ax);

  // Independent-reference differential scenario: ADD overflow, PUSH/POP,
  // 8086 PUSH SP quirk, and POP SP replacement semantics.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hbc; memory[1]=8'h00; memory[2]=8'h02; // MOV SP,0200h
  memory[3]=8'hb8; memory[4]=8'hff; memory[5]=8'h7f; // MOV AX,7FFFh
  memory[6]=8'hb9; memory[7]=8'h01; memory[8]=8'h00; // MOV CX,1
  memory[9]=8'h01; memory[10]=8'hc8;                // ADD AX,CX => 8000h
  memory[11]=8'h50;                                 // PUSH AX
  memory[12]=8'h5b;                                 // POP BX
  memory[13]=8'h54;                                 // PUSH SP (stores 01FEh)
  memory[14]=8'h5a;                                 // POP DX
  memory[15]=8'hbc; memory[16]=8'h00; memory[17]=8'h02; // MOV SP,0200h
  memory[18]=8'h5c;                                 // POP SP
  memory[19]=8'hf4;
  memory[16'h0200]=8'h56; memory[16'h0201]=8'h34;
  reset_core(); wait_halt();
  if (ax!==16'h8000 || bx!==16'h8000 || dx!==16'h01fe || sp!==16'h3456)
   $fatal(1,"differential scenario failed AX=%h BX=%h DX=%h SP=%h",ax,bx,dx,sp);
  snapshot_fd=$fopen("build/m5_rtl_state.txt","w");
  if (snapshot_fd==0) $fatal(1,"cannot open RTL snapshot");
  $fdisplay(snapshot_fd,"%04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h",
   ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags);
  $fdisplay(snapshot_fd,"%02h %02h %02h %02h",memory[16'h01fe],memory[16'h01ff],memory[16'h0200],memory[16'h0201]);
  $fclose(snapshot_fd);

  // Reserved 8086 encodings and illegal ModR/M group fields must assert
  // illegal_opcode instead of executing an accidental instruction.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00; hold=1'b0;
  for (i=0;i<8;i=i+1) memory[i]=8'h00;
  memory[0]=8'h60; reset_core(); expect_illegal();        // undefined 60
  memory[0]=8'h6f; reset_core(); expect_illegal();        // undefined 6F
  memory[0]=8'hc0; memory[1]=8'hc0; reset_core(); expect_illegal(); // undefined C0
  memory[0]=8'hc1; memory[1]=8'hc0; reset_core(); expect_illegal(); // undefined C1
  memory[0]=8'hc8; reset_core(); expect_illegal();        // 80186 ENTER
  memory[0]=8'hc9; reset_core(); expect_illegal();        // 80186 LEAVE
  memory[0]=8'hf1; reset_core(); expect_illegal();        // undefined F1
  memory[0]=8'h8e; memory[1]=8'hc8; reset_core(); expect_illegal(); // MOV CS,r/m
  memory[0]=8'h8f; memory[1]=8'hc8; reset_core(); expect_illegal(); // POP /1
  memory[0]=8'hf6; memory[1]=8'hc8; reset_core(); expect_illegal(); // F6 /1
  memory[0]=8'hfe; memory[1]=8'hd0; reset_core(); expect_illegal(); // FE /2
  memory[0]=8'hff; memory[1]=8'hf8; reset_core(); expect_illegal(); // FF /7

  // Minimum-mode bus hold: HOLD releases the external buses and asserts HLDA
  // after the current transaction; execution resumes when HOLD is removed.
  intr=1'b0; nmi=1'b0; intr_vector=8'h00; hold=1'b0;
  for (i=0;i<16;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'hbb; memory[4]=8'h78; memory[5]=8'h56; // MOV BX,5678h
  memory[6]=8'hf4;                                   // HLT
  reset_core();
  repeat (4) @(negedge clk);
  hold=1'b1;
  cycles=0;
  while (!hlda && cycles<2000) begin @(negedge clk); cycles=cycles+1; end
  if (!hlda) $fatal(1,"HOLD never asserted HLDA");
  repeat (3) @(negedge clk);
  if (mem_req!==1'b0 || io_req!==1'b0)
   $fatal(1,"bus driven while HLDA asserted mem_req=%b io_req=%b",mem_req,io_req);
  hold=1'b0;
  @(negedge clk);
  wait_halt();
  if (ax!==16'h1234 || bx!==16'h5678)
   $fatal(1,"HOLD/HLDA resume failed AX=%h BX=%h",ax,bx);
  hold=1'b0;

  $display("PASS tb_cpu8086_m5");
  $finish;
 end
endmodule
