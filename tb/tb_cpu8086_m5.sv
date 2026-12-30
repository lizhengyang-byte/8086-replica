module tb_cpu8086_m5;
 logic clk=0, reset_n=0;
 logic mem_req, mem_we;
 logic [19:0] mem_addr;
 logic [7:0] mem_wdata, mem_rdata;
 logic mem_ready, halted, illegal_opcode;
 logic stall_enable=1'b1;
 integer wait_counter=0;
 logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
 logic [7:0] memory [0:65535];
 integer i, cycles, snapshot_fd;

 always #5 clk=~clk;
 assign mem_ready = !stall_enable || (wait_counter==0);
 assign mem_rdata=memory[mem_addr[15:0]];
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

 cpu8086_m5 dut(.*);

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
   if (!halted) $fatal(1,"CPU timeout, IP=%h",ip);
  end
 endtask

 initial begin
  for (i=0;i<65536;i=i+1) memory[i]=8'h00;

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
  // must fall through and execute MOV CX,5678h.
  for (i=0;i<64;i=i+1) memory[i]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h01; memory[2]=8'h00; // MOV AX,1
  memory[3]=8'hbb; memory[4]=8'h01; memory[5]=8'h00; // MOV BX,1
  memory[6]=8'h39; memory[7]=8'hd8;                 // CMP AX,BX
  memory[8]=8'h74; memory[9]=8'h03;                 // JZ +3
  memory[10]=8'hb8; memory[11]=8'h00; memory[12]=8'h00; // skipped MOV AX,0
  memory[13]=8'h75; memory[14]=8'h03;               // JNZ +3 (not taken)
  memory[15]=8'hb9; memory[16]=8'h78; memory[17]=8'h56; // MOV CX,5678h
  memory[18]=8'hf4;
  reset_core(); wait_halt();
  if (ax!==16'h0001 || bx!==16'h0001 || cx!==16'h5678)
   $fatal(1,"conditional branch test failed AX=%h BX=%h CX=%h",ax,bx,cx);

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

  $display("PASS tb_cpu8086_m5");
  $finish;
 end
endmodule
