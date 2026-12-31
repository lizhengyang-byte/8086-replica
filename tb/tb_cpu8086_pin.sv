module tb_cpu8086_pin;
 logic clk=1'b0,reset_n=1'b0,ready=1'b1;
 logic intr=1'b0,nmi=1'b0,hold=1'b0,test_n=1'b0;
 logic hlda,inta_n,lock_n,halted,illegal_opcode;
 logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
 logic ale,bhe_n,a16_s3,a17_s4,a18_s5,a19_s6;
 logic m_io_n,dt_r_n,den_n,rd_n,wr_n;
 wire [15:0] ad;
 logic [19:0] latched_address=20'h00000;
 logic latched_bhe_n=1'b1;
 logic [7:0] memory[0:1048575];
 logic inta_delayed=1'b1;
 integer index,inta_pulses=0;
 logic inta_first_bhe_ok=1'b0,inta_second_bhe_ok=1'b0;
 logic lock_during_memory=1'b0;
 integer lock_cycles=0;
 integer ale_pulses=0;
 integer bus0100_cycles=0,bus0101_cycles=0,bus0102_cycles=0;
 integer cs_prefetch_status_cycles=0,ds0100_status_cycles=0;
 integer ds1010_status_cycles=0,es2010_status_cycles=0;
 integer ss30fe_status_cycles=0,vector_status_cycles=0;
 integer bad_segment_status=0;
 logic check_ds0100=1'b1;

 assign ad=((rd_n===1'b0) && (m_io_n===1'b1)) ?
           (latched_address[0] ? {memory[latched_address],8'h00} :
            latched_bhe_n ? {8'h00,memory[latched_address]} :
                    {memory[latched_address+20'd1],memory[latched_address]}) :
           16'hzzzz;
 assign ad=(!inta_n && reset_n && inta_pulses>=2) ? 16'h0020 : 16'hzzzz;

 always #5 clk=~clk;
 always @(posedge clk) begin
  inta_delayed<=inta_n;
  if(inta_delayed && !inta_n) inta_pulses<=inta_pulses+1;
  if(ale===1'b1) begin
    ale_pulses<=ale_pulses+1;
    if(inta_pulses==0 && bhe_n===1'b0) inta_first_bhe_ok<=1'b1;
    if(inta_pulses==1 && bhe_n===1'b1) inta_second_bhe_ok<=1'b1;
   end
  if(!lock_n) lock_cycles<=lock_cycles+1;
  if(!lock_n && (!rd_n || !wr_n)) lock_during_memory<=1'b1;
  if(ale && ad===16'h0100) bus0100_cycles<=bus0100_cycles+1;
  if(ale && ad===16'h0101) bus0101_cycles<=bus0101_cycles+1;
  if(ale && ad===16'h0102) bus0102_cycles<=bus0102_cycles+1;
  if((m_io_n===1'b1) && (!rd_n || !wr_n)) begin
   if(a18_s5!==flags[9] || a19_s6) bad_segment_status<=bad_segment_status+1;
   if(latched_address<20'h00040) begin
    if({a17_s4,a16_s3}==2'b10) cs_prefetch_status_cycles<=cs_prefetch_status_cycles+1;
    else bad_segment_status<=bad_segment_status+1;
   end
   if(check_ds0100 && latched_address==20'h00100) begin
    if({a17_s4,a16_s3}==2'b11) ds0100_status_cycles<=ds0100_status_cycles+1;
    else bad_segment_status<=bad_segment_status+1;
   end
   if(latched_address==20'h00080) begin
    if({a17_s4,a16_s3}==2'b11) vector_status_cycles<=vector_status_cycles+1;
    else bad_segment_status<=bad_segment_status+1;
   end
   if(latched_address==20'h01010) begin
    if({a17_s4,a16_s3}==2'b11) ds1010_status_cycles<=ds1010_status_cycles+1;
    else bad_segment_status<=bad_segment_status+1;
   end
   if(latched_address==20'h02010) begin
    if({a17_s4,a16_s3}==2'b00) es2010_status_cycles<=es2010_status_cycles+1;
    else bad_segment_status<=bad_segment_status+1;
   end
   if(latched_address==20'h030fe) begin
    if({a17_s4,a16_s3}==2'b01) ss30fe_status_cycles<=ss30fe_status_cycles+1;
    else bad_segment_status<=bad_segment_status+1;
   end
  end
 end
 always @(posedge clk) if(ale) begin
  latched_address<={a19_s6,a18_s5,a17_s4,a16_s3,ad};
  latched_bhe_n<=bhe_n;
 end
 always @(posedge clk) if(reset_n && (wr_n===1'b0) && (m_io_n===1'b1)) begin
  if(!latched_address[0] && !latched_bhe_n) begin
   memory[latched_address]<=ad[7:0];
   memory[latched_address+20'd1]<=ad[15:8];
  end else if(latched_bhe_n) memory[latched_address]<=ad[7:0];
  else memory[latched_address]<=ad[15:8];
 end

 cpu8086_pin #(.RESET_CS(16'h0000)) dut(.*);

 initial begin
  for(index=0;index<2048;index=index+1) memory[index]=8'h00;
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234
  memory[3]=8'ha3; memory[4]=8'h00; memory[5]=8'h01; // MOV [0100],AX
  memory[6]=8'h8b; memory[7]=8'h1e; memory[8]=8'h00; memory[9]=8'h01; // MOV BX,[0100]
  memory[10]=8'ha2; memory[11]=8'h03; memory[12]=8'h01; // MOV [0103],AL
  memory[13]=8'h8a; memory[14]=8'h0e; memory[15]=8'h03; memory[16]=8'h01; // MOV CL,[0103]
  memory[17]=8'hf4; // HLT
  repeat(4) @(negedge clk);
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted) begin
   $display("timeout ip=%h ax=%h bx=%h state=%0d ale=%b rd_n=%b wr_n=%b ad=%h addr=%h cache=%b buf=%b breq=%b",
            ip,ax,bx,dut.u_core.state,ale,rd_n,wr_n,ad,latched_address,
            dut.word_read_cache_valid,dut.word_write_buffer_valid,dut.bridge_req);
   $fatal(1,"pin-level CPU did not halt");
  end
  if(illegal_opcode) $fatal(1,"unexpected illegal opcode");
  if(ax!==16'h1234 || bx!==16'h1234 || cx!==16'h0034)
   begin
    $display("memory[0100..0103]=%h %h %h %h",
             memory[16'h0100],memory[16'h0101],memory[16'h0102],memory[16'h0103]);
    $fatal(1,"pin-level register result AX=%h BX=%h CX=%h",ax,bx,cx);
   end
  if(memory[16'h0100]!==8'h34 || memory[16'h0101]!==8'h12 ||
     memory[16'h0103]!==8'h34)
   $fatal(1,"pin-level memory result %h %h %h",
          memory[16'h0100],memory[16'h0101],memory[16'h0103]);
  if(bus0100_cycles!=2 || bus0101_cycles!=0)
   $fatal(1,"aligned word cycles at 0100=%0d 0101=%0d",
          bus0100_cycles,bus0101_cycles);
  if(cs_prefetch_status_cycles==0 || ds0100_status_cycles==0 ||
     bad_segment_status!=0)
   $fatal(1,"segment status CS=%0d DS=%0d bad=%0d",
          cs_prefetch_status_cycles,ds0100_status_cycles,bad_segment_status);

  // WAIT is pin-visible through TEST# and does not execute the following
  // instruction until TEST# returns high.
  reset_n=1'b0; hold=1'b0; nmi=1'b0; intr=1'b0; test_n=1'b1;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'h34; memory[2]=8'h12; // MOV AX,1234h
  memory[3]=8'h9b;                                  // WAIT
  memory[4]=8'hbb; memory[5]=8'h78; memory[6]=8'h56; // MOV BX,5678h
  memory[7]=8'hf4;                                  // HLT
  reset_n=1'b1;
  repeat(80) @(posedge clk);
  if(halted || bx!==16'h0000 || ip!==16'h0004)
   $fatal(1,"pin WAIT did not hold: halted=%b BX=%h IP=%h",halted,bx,ip);
  test_n=1'b0;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || bx!==16'h5678 || ip!==16'h0008)
   $fatal(1,"pin WAIT resume failed: halted=%b BX=%h IP=%h",halted,bx,ip);
  test_n=1'b0;

  // Distinct segment bases verify T1 upper-address multiplexing and the
  // T2-T4 status for DS, ES override, and SS stack accesses.
  reset_n=1'b0; hold=1'b0; nmi=1'b0; intr=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h01; // MOV AX,0100h
  memory[3]=8'h8e; memory[4]=8'hd8;                  // MOV DS,AX
  memory[5]=8'hb8; memory[6]=8'h00; memory[7]=8'h02; // MOV AX,0200h
  memory[8]=8'h8e; memory[9]=8'hc0;                  // MOV ES,AX
  memory[10]=8'hb8; memory[11]=8'h00; memory[12]=8'h03; // MOV AX,0300h
  memory[13]=8'h8e; memory[14]=8'hd0;                // MOV SS,AX
  memory[15]=8'hb8; memory[16]=8'h34; memory[17]=8'h12; // MOV AX,1234h
  memory[18]=8'hbc; memory[19]=8'h00; memory[20]=8'h01; // MOV SP,0100h
  memory[21]=8'h89; memory[22]=8'h06; memory[23]=8'h10; memory[24]=8'h00; // MOV DS:[0010],AX
  memory[25]=8'h26; memory[26]=8'h89; memory[27]=8'h06;
  memory[28]=8'h10; memory[29]=8'h00;                // ES: MOV [0010],AX
  memory[30]=8'h50;                                  // PUSH AX
  memory[31]=8'hf4;
  memory[16'h1010]=8'h00; memory[16'h1011]=8'h00;
  memory[16'h2010]=8'h00; memory[16'h2011]=8'h00;
  memory[16'h30fe]=8'h00; memory[16'h30ff]=8'h00;
  ds1010_status_cycles=0; es2010_status_cycles=0;
  ss30fe_status_cycles=0; bad_segment_status=0;
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || ax!==16'h1234 || ds!==16'h0100 || es!==16'h0200 ||
     ss!==16'h0300 || sp!==16'h00fe ||
     memory[16'h1010]!==8'h34 || memory[16'h1011]!==8'h12 ||
     memory[16'h2010]!==8'h34 || memory[16'h2011]!==8'h12 ||
     memory[16'h30fe]!==8'h34 || memory[16'h30ff]!==8'h12)
   $fatal(1,"segment-base memory result AX=%h DS=%h ES=%h SS=%h SP=%h",
          ax,ds,es,ss,sp);
  if(ds1010_status_cycles==0 || es2010_status_cycles==0 ||
     ss30fe_status_cycles==0 || bad_segment_status!=0)
   $fatal(1,"segment status DS=%0d ES=%0d SS=%0d bad=%0d",
          ds1010_status_cycles,es2010_status_cycles,
          ss30fe_status_cycles,bad_segment_status);

  // An unaligned word must remain two byte cycles, one on each adjacent
  // address, while preserving little-endian byte order.
  reset_n=1'b0; hold=1'b0; nmi=1'b0; intr=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'hcd; memory[2]=8'hab;
  memory[3]=8'ha3; memory[4]=8'h01; memory[5]=8'h01;
  memory[6]=8'h8b; memory[7]=8'h1e; memory[8]=8'h01; memory[9]=8'h01;
  memory[10]=8'hf4;
  memory[16'h0101]=8'h00; memory[16'h0102]=8'h00;
  bus0101_cycles=0; bus0102_cycles=0;
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || ax!==16'habcd || bx!==16'habcd ||
     memory[16'h0101]!==8'hcd || memory[16'h0102]!==8'hab ||
     bus0101_cycles!=2 || bus0102_cycles!=2)
   $fatal(1,"unaligned word result AX=%h BX=%h mem=%h%h cycles=%0d/%0d",
          ax,bx,memory[16'h0102],memory[16'h0101],
          bus0101_cycles,bus0102_cycles);

  // Reset and accept INTR through two INTA# states. The external controller
  // supplies vector 0x20 on AD[7:0]; the handler at 0000:0100 loads BEEF.
  reset_n=1'b0; hold=1'b0; nmi=1'b0; intr=1'b1;
  repeat(3) @(negedge clk);
  memory[0]=8'hfb; memory[1]=8'h90; // STI; defer one instruction
  memory[2]=8'heb; memory[3]=8'hfe; // JMP $
  memory[16'h0080]=8'h00; memory[16'h0081]=8'h01;
  memory[16'h0100]=8'hb8; memory[16'h0101]=8'hef; memory[16'h0102]=8'hbe;
  memory[16'h0103]=8'hf4; // MOV AX,BEEF; HLT
  inta_pulses=0;
  check_ds0100=1'b0;
  vector_status_cycles=0; bad_segment_status=0;
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || ax!==16'hbeef || inta_pulses!=2) begin
   $display("INTRDBG state=%0d ip=%h vector=%h tgt=%h ad=%h",
            dut.u_core.state,ip,dut.u_core.int_vector,
            dut.u_core.data_address,ad);
   $fatal(1,"pin-level INTR result halted=%b AX=%h inta_pulses=%0d",
          halted,ax,inta_pulses);
  end
  if(vector_status_cycles==0 || bad_segment_status!=0 ||
      !inta_first_bhe_ok || !inta_second_bhe_ok)
   $fatal(1,"interrupt vector/status BHE first=%b second=%b cycles=%0d bad=%0d",
          inta_first_bhe_ok,inta_second_bhe_ok,vector_status_cycles,bad_segment_status);

  // A valid locked memory read-modify-write holds LOCK# low across its bus
  // cycles and updates both bytes of the word at 0100.
  reset_n=1'b0; intr=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hf0; memory[1]=8'hff; memory[2]=8'h06;
  memory[3]=8'h00; memory[4]=8'h01; memory[5]=8'hf4;
  memory[16'h0100]=8'hff; memory[16'h0101]=8'h00;
  lock_during_memory=1'b0; lock_cycles=0;
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || memory[16'h0100]!==8'h00 || memory[16'h0101]!==8'h01 ||
     !lock_during_memory || lock_cycles==0 || !lock_n)
   $fatal(1,"LOCK# pin result halted=%b mem=%h%h cycles=%0d membus=%b lock_n=%b",
          halted,memory[16'h0101],memory[16'h0100],lock_cycles,
          lock_during_memory,lock_n);

  // HOLD must not be acknowledged between the two bus cycles of an
  // odd-address word write. The first byte uses the upper lane at 0101h,
  // followed by the second byte on the lower lane at 0102h.
  reset_n=1'b0; hold=1'b0; ready=1'b1; intr=1'b0; nmi=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'hcd; memory[2]=8'hab; // MOV AX,ABCDh
  memory[3]=8'ha3; memory[4]=8'h01; memory[5]=8'h01; // MOV [0101],AX
  memory[6]=8'hf4;
  memory[16'h0101]=8'h00; memory[16'h0102]=8'h00;
  bus0101_cycles=0; bus0102_cycles=0; ale_pulses=0;
  reset_n=1'b1;
  index=0;
  while(!(wr_n===1'b0 && latched_address==20'h00101) && index<4000) begin
   @(posedge clk); index=index+1;
  end
  if(!(wr_n===1'b0 && latched_address==20'h00101))
   $fatal(1,"odd-word HOLD setup did not reach first byte write");
  @(negedge clk);
  hold=1'b1;
  index=0;
  while(bus0102_cycles==0 && index<4000) begin
   @(posedge clk); index=index+1;
   if(hlda) $fatal(1,"HLDA asserted between odd-word byte cycles");
  end
  if(bus0101_cycles!=1 || bus0102_cycles!=1 || hlda)
   $fatal(1,"odd-word HOLD byte-cycle sequence incomplete %0d/%0d HLDA=%b",
          bus0101_cycles,bus0102_cycles,hlda);
  index=0;
  while(!hlda && index<4000) begin @(posedge clk); index=index+1; end
  if(!hlda || ad!==16'hzzzz)
   $fatal(1,"odd-word HOLD was not granted after second byte");
  if(memory[16'h0101]!==8'hcd || memory[16'h0102]!==8'hab)
   $fatal(1,"odd-word HOLD write data mismatch %h/%h",
          memory[16'h0101],memory[16'h0102]);
  hold=1'b0;
  index=0;
  while(!halted && index<4000) begin @(posedge clk); index=index+1; end
  if(!halted || hlda) $fatal(1,"odd-word HOLD resume failed");

  // A word operand at offset FFFFh wraps to offset 0000h inside the same
  // segment. With DS=1000h, the two bytes belong to physical 1FFFFh and
  // 10000h, not the directly incremented physical address 20000h.
  reset_n=1'b0; intr=1'b0; hold=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h10; // MOV AX,1000h
  memory[3]=8'h8e; memory[4]=8'hd8;                  // MOV DS,AX
  memory[5]=8'ha1; memory[6]=8'hff; memory[7]=8'hff; // MOV AX,[FFFF]
  memory[8]=8'h89; memory[9]=8'hc3;                  // MOV BX,AX
  memory[10]=8'hb8; memory[11]=8'hcd; memory[12]=8'hab; // MOV AX,ABCDh
  memory[13]=8'ha3; memory[14]=8'hff; memory[15]=8'hff; // MOV [FFFF],AX
  memory[16]=8'hf4;
  memory[20'h10000]=8'h12;
  memory[20'h1ffff]=8'h34;
  memory[20'h20000]=8'hee;
  memory[20'h20001]=8'hee;
  bad_segment_status=0;
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || bx!==16'h1234 ||
     memory[20'h1ffff]!==8'hcd || memory[20'h10000]!==8'hab ||
     bad_segment_status!=0)
   $fatal(1,"segment-wrap word result BX=%h low=%h high=%h bad=%0d",
          bx,memory[20'h1ffff],memory[20'h10000],bad_segment_status);

  // Word string moves use the same logical-offset stepping for both source
  // and destination, including SI wrapping after the second source byte.
  reset_n=1'b0; intr=1'b0; hold=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'h00; memory[2]=8'h10; // MOV AX,1000h
  memory[3]=8'h8e; memory[4]=8'hd8;                  // MOV DS,AX
  memory[5]=8'hb8; memory[6]=8'h00; memory[7]=8'h20; // MOV AX,2000h
  memory[8]=8'h8e; memory[9]=8'hc0;                  // MOV ES,AX
  memory[10]=8'hbe; memory[11]=8'hff; memory[12]=8'hff; // MOV SI,FFFFh
  memory[13]=8'hbf; memory[14]=8'h00; memory[15]=8'h00; // MOV DI,0000h
  memory[16]=8'ha5;                                  // MOVSW
  memory[17]=8'hf4;
  memory[20'h10000]=8'h12;
  memory[20'h1ffff]=8'h34;
  memory[20'h20000]=8'hee;
  memory[20'h20001]=8'hee;
  bad_segment_status=0;
  reset_n=1'b1;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || si!==16'h0001 || di!==16'h0002 ||
     memory[20'h20000]!==8'h34 || memory[20'h20001]!==8'h12 ||
     bad_segment_status!=0)
   $fatal(1,"segment-wrap MOVSW result SI=%h DI=%h mem=%h%h bad=%0d",
          si,di,memory[20'h20001],memory[20'h20000],
          bad_segment_status);

  // HOLD requested during a READY wait is not acknowledged until the current
  // cycle finishes. HLDA then releases the bus without starting a queued T1.
  reset_n=1'b0; intr=1'b0; hold=1'b0; ready=1'b0;
  repeat(3) @(negedge clk);
  memory[0]=8'hb8; memory[1]=8'h21; memory[2]=8'h43;
  memory[3]=8'hf4;
  ale_pulses=0;
  reset_n=1'b1;
  index=0;
  while(rd_n!==1'b0 && index<2000) begin @(posedge clk); index=index+1; end
  if(rd_n!==1'b0) $fatal(1,"pin-level HOLD setup never entered read");
  @(negedge clk);
  hold=1'b1;
  repeat(4) @(posedge clk);
  if(hlda || ale_pulses!=1)
   $fatal(1,"HOLD acknowledged before READY completion HLDA=%b ALE=%0d",
          hlda,ale_pulses);
  @(negedge clk);
  ready=1'b1;
  index=0;
  while(!hlda && index<2000) begin @(posedge clk); index=index+1; end
  if(!hlda || ad!==16'hzzzz || ale!==1'bz || bhe_n!==1'bz ||
     m_io_n!==1'bz || dt_r_n!==1'bz || den_n!==1'bz ||
     rd_n!==1'bz || wr_n!==1'bz)
   $fatal(1,"pin-level HOLD bus release failed HLDA=%b AD=%h",hlda,ad);
  if(ale_pulses!=1)
   $fatal(1,"HOLD allowed a queued bus cycle ALE=%0d",ale_pulses);
  repeat(4) @(posedge clk);
  if(ale_pulses!=1)
   $fatal(1,"HOLD window started a bus cycle ALE=%0d",ale_pulses);
  hold=1'b0;
  index=0;
  while(!halted && index<20000) begin @(posedge clk); index=index+1; end
  if(!halted || hlda || ax!==16'h4321)
   $fatal(1,"pin-level HOLD resume failed halted=%b HLDA=%b AX=%h",
          halted,hlda,ax);

  $display("PASS tb_cpu8086_pin");
  $finish;
 end
endmodule
