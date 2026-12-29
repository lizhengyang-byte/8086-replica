module tb_cpu8086_m4;
 logic clk=0, reset_n=0;
 logic mem_req, mem_we;
 logic [19:0] mem_addr;
 logic [7:0] mem_wdata, mem_rdata;
 logic mem_ready=1, halted, illegal_opcode;
 logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;
 logic [7:0] memory [0:65535];
 integer i, cycles;

 always #5 clk=~clk;
 assign mem_rdata=memory[mem_addr[15:0]];
 always @(posedge clk)
  if (mem_req && mem_we && mem_ready)
   memory[mem_addr[15:0]]<=mem_wdata;

 cpu8086_m4 dut(.*);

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

  $display("PASS tb_cpu8086_m4");
  $finish;
 end
endmodule
