// Integrated M4 execution core: fetch, bounded decode, register execution,
// relative short branch, segment overrides, and byte-wide memory transactions.
// This is an architectural subset, not a pin-accurate 8086 bus implementation.
module cpu8086_m5 (
 input logic clk, reset_n,
 output logic mem_req, mem_we,
 output logic [19:0] mem_addr,
 output logic [7:0] mem_wdata,
 input logic [7:0] mem_rdata,
 input logic mem_ready,
 output logic halted, illegal_opcode,
 output logic [15:0] ax,bx,cx,dx,sp,bp,si,di,
 output logic [15:0] ip,cs,ds,ss,es,flags
);
 localparam logic [4:0]
  ST_OPCODE=0, ST_DECODE=1, ST_IMM_LO=2, ST_IMM_HI=3,
  ST_MODRM=4, ST_MODRM_DECODE=5, ST_DISP_LO=6, ST_DISP_HI=7,
  ST_MEM_PREP=8, ST_MEM_RLO=9, ST_MEM_RHI=10, ST_EXEC=11,
  ST_MEM_WLO=12, ST_MEM_WHI=13, ST_JMP_DISP=14,
  ST_HALT=15, ST_TRAP=16, ST_ALU_IMM_LO=17, ST_ALU_IMM_HI=18;

 logic [4:0] state;
 logic [15:0] fetch_ip;
 logic [7:0] opcode, imm_lo, disp_lo, modrm_latched;
 logic [1:0] mod;
 logic [2:0] reg_field, rm_field;
 logic is_register, is_memory, has_displacement, direct_address;
 logic [1:0] displacement_bytes;
 logic [15:0] gpr[0:7];
 logic [15:0] displacement, ea_offset, ea_segment;
 logic [19:0] ea_physical, data_address;
 logic uses_ss;
 logic seg_override_valid;
 logic [1:0] seg_override_sel;
 logic [15:0] override_segment;
 logic [2:0] dest_index, src_index;
 logic [15:0] dest_value, src_value, writeback_word;
 logic [7:0] mem_low;
 logic [3:0] alu_op, decoded_alu_op;
 logic [15:0] alu_result;
 logic [11:0] alu_flags, flag_mask;
 logic [2:0] instruction_class;
 logic decoder_valid, decoder_illegal, decoder_uses_modrm;
 logic decoder_direction, decoder_width;
 logic decoder_reg_write, decoder_flags_write, decoder_mem_read, decoder_mem_write;
 logic is_mov, is_cmp, memory_destination, is_segment_mov;
 logic [7:0] queue_data;
 logic queue_empty, queue_full, queue_push, queue_pop, queue_flush;
 logic [2:0] queue_count;
 logic fetch_active, data_active, jump_commit, flags_we;
 logic [15:0] jump_target;
 logic is_byte_op;
 logic is_stack_pop;
 logic is_segment_stack_pop;
 logic [1:0] segment_stack_index;
 logic is_conditional_jump;
 logic is_loop_instruction;
 logic is_imm_alu;
 logic is_near_call, is_near_ret;
 logic call_commit, ret_commit, pop_cs_commit;
 logic [15:0] call_target;
 logic branch_taken;
 logic [7:0] alu8_result;
 logic [11:0] alu8_flags;

 function automatic logic [7:0] read_reg_byte(input logic [15:0] value,input logic [2:0] index);
  begin
   case(index)
    3'd0: read_reg_byte=value[7:0];
    3'd1: read_reg_byte=value[7:0];
    3'd2: read_reg_byte=value[7:0];
    3'd3: read_reg_byte=value[7:0];
    3'd4: read_reg_byte=value[15:8];
    3'd5: read_reg_byte=value[15:8];
    3'd6: read_reg_byte=value[15:8];
    default: read_reg_byte=value[15:8];
   endcase
  end
 endfunction

 function automatic logic [15:0] write_reg_byte(input logic [15:0] old_value,input logic [2:0] index,input logic [7:0] new_value);
  begin
   write_reg_byte=old_value;
   if(index<4) write_reg_byte[7:0]=new_value;
   else write_reg_byte[15:8]=new_value;
  end
 endfunction

 always_comb begin
  branch_taken=1'b1;
  if (is_conditional_jump) begin
   case (opcode)
    8'h70: branch_taken=flags[11];                         // JO
    8'h71: branch_taken=!flags[11];                        // JNO
    8'h72: branch_taken=flags[0];                          // JB/JC
    8'h73: branch_taken=!flags[0];                         // JAE/JNC
    8'h74: branch_taken=flags[6];                          // JE/JZ
    8'h75: branch_taken=!flags[6];                         // JNE/JNZ
    8'h76: branch_taken=flags[0] || flags[6];              // JBE
    8'h77: branch_taken=!flags[0] && !flags[6];            // JA
    8'h78: branch_taken=flags[7];                          // JS
    8'h79: branch_taken=!flags[7];                         // JNS
    8'h7a: branch_taken=flags[2];                          // JP
    8'h7b: branch_taken=!flags[2];                         // JNP
    8'h7c: branch_taken=flags[7] != flags[11];              // JL
    8'h7d: branch_taken=flags[7] == flags[11];              // JGE
    8'h7e: branch_taken=flags[6] || (flags[7] != flags[11]); // JLE
    8'h7f: branch_taken=!flags[6] && (flags[7] == flags[11]); // JG
    8'he0: branch_taken=(gpr[1]!=16'd1) && !flags[6]; // LOOPNZ/LOOPNE
    8'he1: branch_taken=(gpr[1]!=16'd1) && flags[6];  // LOOPZ/LOOPE
    8'he2: branch_taken=(gpr[1]!=16'd1);              // LOOP
    8'he3: branch_taken=(gpr[1]==16'd0);              // JCXZ
    default: branch_taken=1'b0;
   endcase
  end
 end

 assign ax=gpr[0]; assign cx=gpr[1]; assign dx=gpr[2]; assign bx=gpr[3];
 assign sp=gpr[4]; assign bp=gpr[5]; assign si=gpr[6]; assign di=gpr[7];

 always_comb begin
  case (seg_override_sel)
   2'd0: override_segment=es;
   2'd1: override_segment=cs;
   2'd2: override_segment=ss;
   default: override_segment=ds;
  endcase
 end

 modrm_decoder u_modrm(
  .modrm(modrm_latched), .mod(mod), .reg_field(reg_field), .rm_field(rm_field),
  .is_register(is_register), .is_memory(is_memory),
  .has_displacement(has_displacement), .displacement_bytes(displacement_bytes),
  .direct_address(direct_address)
 );
 effective_address_8086 u_ea(
  .mod(mod), .rm(rm_field), .displacement(displacement),
  .bx(gpr[3]), .bp(gpr[5]), .si(gpr[6]), .di(gpr[7]),
  .ds(ds), .ss(ss), .segment_override_valid(seg_override_valid),
  .segment_override(override_segment), .effective_offset(ea_offset),
  .selected_segment(ea_segment), .physical_address(ea_physical),
  .uses_stack_segment(uses_ss)
 );
 instruction_decoder_8086 u_decoder(
  .opcode(opcode), .valid(decoder_valid), .illegal_opcode(decoder_illegal),
  .uses_modrm(decoder_uses_modrm), .direction(decoder_direction),
  .width(decoder_width), .alu_operation(decoded_alu_op),
  .reg_write(decoder_reg_write), .flags_write(decoder_flags_write),
  .memory_read(decoder_mem_read), .memory_write(decoder_mem_write),
  .instruction_class(instruction_class)
 );
 alu16 u_alu(
  .a(dest_value), .b(src_value), .op(alu_op), .carry_in(flags[0]),
  .result(alu_result), .flags(alu_flags)
 );
 alu8 u_alu8(
  .a(dest_value[7:0]), .b(src_value[7:0]), .op(alu_op), .carry_in(flags[0]),
  .result(alu8_result), .flags(alu8_flags)
 );
 flags_register u_flags(
  .clk(clk), .reset_n(reset_n), .write_enable(flags_we),
  .write_data(is_byte_op ? alu8_flags : alu_flags), .write_mask(flag_mask), .flags(flags)
 );

 // Data operands own the memory port while active. Otherwise the fetch engine
 // fills the six-byte queue. A taken branch flushes all stale prefetched bytes.
 always_comb begin
  data_active = (state==ST_MEM_RLO || state==ST_MEM_RHI ||
                 state==ST_MEM_WLO || state==ST_MEM_WHI);
  fetch_active = !data_active && !halted && !illegal_opcode && !queue_full;
  mem_req=1'b0; mem_we=1'b0; mem_addr=20'd0; mem_wdata=8'd0;
  if (data_active) begin
   mem_req=1'b1;
   mem_addr=data_address;
   if (state==ST_MEM_WLO) begin
    mem_we=1'b1; mem_wdata=writeback_word[7:0];
   end else if (state==ST_MEM_WHI) begin
    mem_we=1'b1; mem_wdata=writeback_word[15:8];
   end
  end else if (fetch_active) begin
   mem_req=1'b1;
   mem_addr={cs,4'b0000}+{4'b0000,fetch_ip};
  end
  queue_push=fetch_active && mem_ready;
  queue_pop=!queue_empty &&
    (state==ST_OPCODE || state==ST_IMM_LO || state==ST_IMM_HI ||
     state==ST_MODRM || state==ST_DISP_LO || state==ST_DISP_HI ||
     state==ST_JMP_DISP || state==ST_ALU_IMM_LO || state==ST_ALU_IMM_HI);
  queue_flush=jump_commit || call_commit || ret_commit || pop_cs_commit;
 end

 prefetch_queue u_prefetch(
  .clk(clk), .reset_n(reset_n), .flush(queue_flush),
  .push(queue_push), .push_data(mem_rdata), .pop(queue_pop),
  .pop_data(queue_data), .empty(queue_empty), .full(queue_full), .count(queue_count)
 );

 always_comb begin
  flags_we=(state==ST_EXEC) && !is_mov;
  flag_mask=12'h8d5;
  if (alu_op==4'd8 || alu_op==4'd9) flag_mask=12'h8d4;
 end

 assign jump_commit=(state==ST_JMP_DISP) && !queue_empty && branch_taken;
 assign call_commit=(state==ST_MEM_WHI) && is_near_call && mem_ready;
 assign ret_commit=(state==ST_MEM_RHI) && is_near_ret && mem_ready;
 // POP CS changes the code-segment base; discard bytes prefetched under old CS.
 assign pop_cs_commit=(state==ST_MEM_RHI) && is_segment_stack_pop && (segment_stack_index==2'd1) && mem_ready;
 assign jump_target=ip+16'd1+{{8{queue_data[7]}},queue_data};

 always_ff @(posedge clk or negedge reset_n) begin
  if (!reset_n) begin
   state<=ST_OPCODE; fetch_ip<=16'h0000; ip<=16'h0000;
   cs<=16'h0000; ds<=16'h0000; ss<=16'h0000; es<=16'h0000;
   opcode<=8'h00; imm_lo<=8'h00; disp_lo<=8'h00; displacement<=16'h0000;
   modrm_latched<=8'h00; dest_index<=3'd0; src_index<=3'd0;
   dest_value<=16'h0000; src_value<=16'h0000; writeback_word<=16'h0000;
   mem_low<=8'h00; data_address<=20'h00000; alu_op<=4'd0;
   is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0; is_byte_op<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0; is_segment_stack_pop<=1'b0; segment_stack_index<=2'd0; is_conditional_jump<=1'b0; is_loop_instruction<=1'b0; is_imm_alu<=1'b0; is_near_call<=1'b0; is_near_ret<=1'b0; call_target<=16'h0000;
   seg_override_valid<=1'b0; seg_override_sel<=2'd0;
   halted<=1'b0; illegal_opcode<=1'b0;
   for (integer i=0; i<8; i=i+1) gpr[i]<=16'h0000;
  end else begin
   if (queue_push) fetch_ip<=fetch_ip+16'd1;
   if (queue_pop) ip<=ip+16'd1;

   case (state)
    ST_OPCODE: if (queue_pop) begin
     opcode<=queue_data;
     state<=ST_DECODE;
    end

    ST_DECODE: begin
     if (opcode==8'h26 || opcode==8'h2e || opcode==8'h36 || opcode==8'h3e) begin
      seg_override_valid<=1'b1;
      case (opcode)
       8'h26: seg_override_sel<=2'd0;
       8'h2e: seg_override_sel<=2'd1;
       8'h36: seg_override_sel<=2'd2;
       default: seg_override_sel<=2'd3;
      endcase
      state<=ST_OPCODE;
     end else if (opcode>=8'hb0 && opcode<=8'hb7) begin
      // MOV r8, imm8: B0-B3 target low bytes, B4-B7 target high bytes.
      dest_index<=opcode[2:0];
      is_byte_op<=1'b1;
      is_mov<=1'b1; is_cmp<=1'b0; memory_destination<=1'b0; is_segment_mov<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode>=8'hb8 && opcode<=8'hbf) begin
      dest_index<=opcode[2:0];
      is_byte_op<=1'b0;
      is_mov<=1'b1; is_cmp<=1'b0; memory_destination<=1'b0; is_segment_mov<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'h80 || opcode==8'h81 || opcode==8'h82 || opcode==8'h83) begin
      // Immediate ALU groups: 80/82 r/m8,imm8; 81 r/m16,imm16; 83 r/m16,signext imm8.
      is_imm_alu<=1'b1;
      is_byte_op<=(opcode==8'h80 || opcode==8'h82);
      is_mov<=1'b0; is_cmp<=1'b0; is_segment_mov<=1'b0;
      is_stack_pop<=1'b0; memory_destination<=1'b0;
      state<=ST_MODRM;
     end else if (opcode==8'h06 || opcode==8'h0e || opcode==8'h16 || opcode==8'h1e) begin
      // PUSH ES/CS/SS/DS through SS:SP.
      case (opcode)
       8'h06: writeback_word<=es;
       8'h0e: writeback_word<=cs;
       8'h16: writeback_word<=ss;
       default: writeback_word<=ds;
      endcase
      gpr[4]<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0; is_segment_stack_pop<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_MEM_WLO;
     end else if (opcode==8'h07 || opcode==8'h0f || opcode==8'h17 || opcode==8'h1f) begin
      // POP ES/CS/SS/DS; 0F is POP CS on the original 8086.
      case (opcode)
       8'h07: segment_stack_index<=2'd0;
       8'h0f: segment_stack_index<=2'd1;
       8'h17: segment_stack_index<=2'd2;
       default: segment_stack_index<=2'd3;
      endcase
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0; is_segment_stack_pop<=1'b1;
      seg_override_valid<=1'b0;
      state<=ST_MEM_RLO;
     end else if (opcode>=8'h50 && opcode<=8'h57) begin
      // 8086 PUSH SP stores the decremented value of SP.
      dest_index<=opcode[2:0];
      writeback_word<=(opcode[2:0]==3'd4) ? (gpr[4]-16'd2) : gpr[opcode[2:0]];
      gpr[4]<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_MEM_WLO;
     end else if (opcode>=8'h58 && opcode<=8'h5f) begin
      // POP r16: read SS:SP, then increment SP after the complete word arrives.
      dest_index<=opcode[2:0];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b1;
      seg_override_valid<=1'b0;
      state<=ST_MEM_RLO;
     end else if (opcode>=8'h40 && opcode<=8'h4f) begin
      dest_index<=opcode[2:0];
      is_segment_mov<=1'b0;
      dest_value<=gpr[opcode[2:0]];
      src_value<=16'h0000;
      alu_op<=opcode[3] ? 4'd9 : 4'd8;
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      state<=ST_EXEC;
     end else if (opcode==8'he8) begin
      // Near relative CALL: fetch rel16, push the post-instruction IP.
      is_near_call<=1'b1; is_near_ret<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'hc3) begin
      // Near RET: pop IP from SS:SP and flush prefetched fall-through bytes.
      is_near_call<=1'b0; is_near_ret<=1'b1;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      state<=ST_MEM_RLO;
     end else if (opcode==8'h90) begin
      // A segment override applies to exactly one following instruction.
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (opcode==8'heb) begin
      is_conditional_jump<=1'b0;
      is_loop_instruction<=1'b0;
      state<=ST_JMP_DISP;
     end else if ((opcode>=8'h70 && opcode<=8'h7f) || (opcode>=8'he0 && opcode<=8'he3)) begin
      is_conditional_jump<=1'b1;
      is_loop_instruction<=(opcode!=8'he3);
      state<=ST_JMP_DISP;
     end else if (opcode==8'hf4) begin
      halted<=1'b1;
      state<=ST_HALT;
     end else if (decoder_valid && decoder_uses_modrm) begin
      is_byte_op<=!decoder_width;
      is_segment_mov<=(opcode==8'h8c || opcode==8'h8e);
      is_mov<=(instruction_class==3'd1);
      is_cmp<=(decoded_alu_op==4'd10);
      alu_op<=decoded_alu_op;
      memory_destination<=1'b0;
      state<=ST_MODRM;
     end else begin
      illegal_opcode<=1'b1;
      state<=ST_TRAP;
     end
    end

    ST_IMM_LO: if (queue_pop) begin
     if (is_byte_op) begin
      gpr[{1'b0,dest_index[1:0]}]<=write_reg_byte(gpr[{1'b0,dest_index[1:0]}],dest_index,queue_data);
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      imm_lo<=queue_data;
      state<=ST_IMM_HI;
     end
    end
    ST_IMM_HI: if (queue_pop) begin
     if (is_near_call) begin
      call_target<=ip+16'd1+{queue_data,imm_lo};
      writeback_word<=ip+16'd1;
      gpr[4]<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      state<=ST_MEM_WLO;
     end else begin
      gpr[dest_index]<={queue_data,imm_lo};
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end
    end

    ST_MODRM: if (queue_pop) begin
     modrm_latched<=queue_data;
     state<=ST_MODRM_DECODE;
    end
    ST_MODRM_DECODE: begin
     if (is_imm_alu) begin
      case (reg_field)
       3'd0: alu_op<=4'd0; // ADD
       3'd1: alu_op<=4'd5; // OR
       3'd2: alu_op<=4'd1; // ADC
       3'd3: alu_op<=4'd3; // SBB
       3'd4: alu_op<=4'd4; // AND
       3'd5: alu_op<=4'd2; // SUB
       3'd6: alu_op<=4'd6; // XOR
       default: alu_op<=4'd10; // CMP
      endcase
      is_cmp<=(reg_field==3'd7);
     end
     if (is_segment_mov && (reg_field>3 || (opcode==8'h8e && reg_field==1))) begin
      illegal_opcode<=1'b1;
      state<=ST_TRAP;
     end else if (mod==2'b11) begin
      if (is_imm_alu) begin
       dest_index<=rm_field;
       dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
       memory_destination<=1'b0;
       state<=ST_ALU_IMM_LO;
      end else if (is_segment_mov) begin
       if (decoder_direction) begin
        dest_index<=reg_field; src_index<=rm_field;
        src_value<=gpr[rm_field];
        dest_value<=gpr[rm_field];
       end else begin
        dest_index<=rm_field; src_index<=reg_field;
        src_value<= (reg_field==0)?es:(reg_field==1)?cs:(reg_field==2)?ss:ds;
       end
      end else if (decoder_direction) begin
       dest_index<=reg_field; src_index<=rm_field;
       dest_value<=decoder_width ? gpr[reg_field] : {8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)};
       src_value<=decoder_width ? gpr[rm_field] : {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)};
      end else begin
       dest_index<=rm_field; src_index<=reg_field;
       dest_value<=decoder_width ? gpr[rm_field] : {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)};
       src_value<=decoder_width ? gpr[reg_field] : {8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)};
      end
      if (!is_imm_alu) begin
       memory_destination<=1'b0;
       state<=ST_EXEC;
      end
     end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
      state<=ST_DISP_LO;
     end else if (is_imm_alu) begin
      state<=ST_ALU_IMM_LO;
     end else begin
      state<=ST_MEM_PREP;
     end
    end

    ST_DISP_LO: if (queue_pop) begin
     disp_lo<=queue_data;
     if (mod==2'b01) begin
      displacement<={{8{queue_data[7]}},queue_data};
      state<=is_imm_alu ? ST_ALU_IMM_LO : ST_MEM_PREP;
     end else state<=ST_DISP_HI;
    end
    ST_DISP_HI: if (queue_pop) begin
     displacement<={queue_data,disp_lo};
     state<=is_imm_alu ? ST_ALU_IMM_LO : ST_MEM_PREP;
    end

    ST_ALU_IMM_LO: if (queue_pop) begin
     if (opcode==8'h81) begin
      imm_lo<=queue_data;
      state<=ST_ALU_IMM_HI;
     end else begin
      if (is_byte_op) src_value<={8'h00,queue_data};
      else src_value<={{8{queue_data[7]}},queue_data}; // opcode 83 sign extension
      state<=(mod==2'b11) ? ST_EXEC : ST_MEM_PREP;
     end
    end
    ST_ALU_IMM_HI: if (queue_pop) begin
     src_value<={queue_data,imm_lo};
     state<=(mod==2'b11) ? ST_EXEC : ST_MEM_PREP;
    end

    ST_MEM_PREP: begin
     data_address<=ea_physical;
     if (is_mov && !decoder_direction) begin
      if (is_segment_mov)
       writeback_word<=(reg_field==0)?es:(reg_field==1)?cs:(reg_field==2)?ss:ds;
      else
       writeback_word<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)} : gpr[reg_field];
      state<=ST_MEM_WLO;
     end else state<=ST_MEM_RLO;
    end
    ST_MEM_RLO: if (mem_ready) begin
     if (is_imm_alu && is_byte_op) begin
      dest_value<={8'h00,mem_rdata};
      memory_destination<=1'b1;
      state<=ST_EXEC;
     end else if (is_byte_op) begin
      if (decoder_direction) begin
       dest_index<=reg_field;
       dest_value<={8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)};
       src_value<={8'h00,mem_rdata};
       memory_destination<=1'b0;
      end else begin
       dest_value<={8'h00,mem_rdata};
       src_value<={8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)};
       memory_destination<=1'b1;
      end
      state<=ST_EXEC;
     end else begin
      mem_low<=mem_rdata;
      data_address<=data_address+20'd1;
      state<=ST_MEM_RHI;
     end
    end
    ST_MEM_RHI: if (mem_ready) begin
     if (is_near_ret) begin
      ip<={mem_rdata,mem_low};
      fetch_ip<={mem_rdata,mem_low};
      gpr[4]<=gpr[4]+16'd2;
      is_near_ret<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_stack_pop) begin
      if (dest_index==3'd4) gpr[4]<={mem_rdata,mem_low};
      else begin
       gpr[dest_index]<={mem_rdata,mem_low};
       gpr[4]<=gpr[4]+16'd2;
      end
      is_stack_pop<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_segment_stack_pop) begin
      case (segment_stack_index)
       2'd0: es<={mem_rdata,mem_low};
       2'd1: begin
        cs<={mem_rdata,mem_low};
        fetch_ip<=ip; // restart prefetch at the next IP under the new CS base
       end
       2'd2: ss<={mem_rdata,mem_low};
       default: ds<={mem_rdata,mem_low};
      endcase
      gpr[4]<=gpr[4]+16'd2;
      is_segment_stack_pop<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      if (is_imm_alu) begin
       dest_value<={mem_rdata,mem_low};
       memory_destination<=1'b1;
      end else if (is_segment_mov) begin
       dest_value<={mem_rdata,mem_low};
       src_value<=16'h0000;
       memory_destination<=1'b0;
      end else if (decoder_direction) begin
       // Register destination, memory source (e.g. MOV/ADD r16,[mem]).
       dest_index<=reg_field;
       dest_value<=gpr[reg_field];
       src_value<={mem_rdata,mem_low};
       memory_destination<=1'b0;
      end else begin
       // Memory destination, register source (read-modify-write).
       dest_value<={mem_rdata,mem_low};
       src_value<=gpr[reg_field];
       memory_destination<=1'b1;
      end
      state<=ST_EXEC;
     end
    end

    ST_EXEC: begin
     if (is_segment_mov) begin
      if (decoder_direction) begin
       case(reg_field[1:0])
        2'd0: es<=(mod==2'b11)?src_value:dest_value;
        2'd2: ss<=(mod==2'b11)?src_value:dest_value;
        2'd3: ds<=(mod==2'b11)?src_value:dest_value;
        default: begin illegal_opcode<=1'b1; state<=ST_TRAP; end
       endcase
      end else begin
       gpr[dest_index]<=src_value;
      end
      if (!(decoder_direction && reg_field==1)) begin
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_mov) begin
      if (is_byte_op) gpr[{1'b0,dest_index[1:0]}]<=write_reg_byte(gpr[{1'b0,dest_index[1:0]}],dest_index,src_value[7:0]);
      else gpr[dest_index]<=src_value;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (memory_destination) begin
      writeback_word<=is_byte_op ? {8'h00,alu8_result} : alu_result;
      if (is_cmp) begin
       is_imm_alu<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end else begin
       if (!is_byte_op) data_address<=data_address-20'd1;
       state<=ST_MEM_WLO;
      end
     end else begin
      if (!is_cmp) begin
       if (is_byte_op) gpr[{1'b0,dest_index[1:0]}]<=write_reg_byte(gpr[{1'b0,dest_index[1:0]}],dest_index,alu8_result);
       else gpr[dest_index]<=alu_result;
      end
      seg_override_valid<=1'b0;
      is_imm_alu<=1'b0;
      state<=ST_OPCODE;
     end
    end

    ST_MEM_WLO: if (mem_ready) begin
     if (is_byte_op) begin
      is_imm_alu<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      data_address<=data_address+20'd1;
      state<=ST_MEM_WHI;
     end
    end
    ST_MEM_WHI: if (mem_ready) begin
     is_imm_alu<=1'b0;
     if (is_near_call) begin
      ip<=call_target;
      fetch_ip<=call_target;
      is_near_call<=1'b0;
     end
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end

    ST_JMP_DISP: if (queue_pop) begin
     if (jump_commit) begin
      ip<=jump_target;
      fetch_ip<=jump_target;
     end
     if (is_loop_instruction) gpr[1]<=gpr[1]-16'd1;
     is_loop_instruction<=1'b0;
     is_conditional_jump<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end
    ST_HALT: state<=ST_HALT;
    ST_TRAP: state<=ST_TRAP;
    default: begin
     illegal_opcode<=1'b1;
     state<=ST_TRAP;
    end
   endcase
  end
 end
endmodule
