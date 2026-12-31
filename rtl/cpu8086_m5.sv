// Integrated M4 execution core: fetch, bounded decode, register execution,
// relative short branch, segment overrides, and byte-wide memory transactions.
// This is an architectural subset, not a pin-accurate 8086 bus implementation.
module cpu8086_m5 #(
 parameter logic [15:0] RESET_CS = 16'hffff
) (
 input logic clk, reset_n,
 output logic mem_req, mem_we,
 output logic [19:0] mem_addr,
 output logic [1:0] mem_segment,
 output logic [7:0] mem_wdata,
 input logic [7:0] mem_rdata,
 input logic mem_ready,
 output logic io_req, io_we,
 output logic [15:0] io_addr,
 output logic [7:0] io_wdata,
 input logic [7:0] io_rdata,
 input logic io_ready,
 input logic intr, nmi, test_n,
 input logic [7:0] intr_vector,
 // Optional external BIU queue interface. Tie biu_external_enable low for the
 // legacy self-contained fetch path; M7 drives these ports when enabled.
 input logic biu_external_enable,
 input logic [7:0] biu_queue_data,
 input logic biu_queue_empty,
 output logic biu_queue_pop,
 output logic biu_flush,
 output logic [15:0] biu_redirect_ip,
 output logic [15:0] biu_redirect_cs,
  input logic hold,
  output logic hlda,bus_lock,
  output logic inta_n,
 output logic mem_word_access,mem_word_second,
 output logic io_word_access,io_word_second,
 output logic halted, illegal_opcode,
 output logic [15:0] ax,bx,cx,dx,sp,bp,si,di,
 output logic [15:0] ip,cs,ds,ss,es,flags
);
 localparam logic [5:0]
  ST_OPCODE=0, ST_DECODE=1, ST_IMM_LO=2, ST_IMM_HI=3,
  ST_MODRM=4, ST_MODRM_DECODE=5, ST_DISP_LO=6, ST_DISP_HI=7,
  ST_MEM_PREP=8, ST_MEM_RLO=9, ST_MEM_RHI=10, ST_EXEC=11,
  ST_MEM_WLO=12, ST_MEM_WHI=13, ST_JMP_DISP=14,
  ST_HALT=15, ST_TRAP=16, ST_ALU_IMM_LO=17, ST_ALU_IMM_HI=18,
  ST_LEA=19, ST_MOV_IMM_LO=20, ST_MOV_IMM_HI=21,
  ST_MOFFS_LO=22, ST_MOFFS_HI=23,
  ST_STR_RLO=24, ST_STR_RHI=25, ST_STR_WLO=26, ST_STR_WHI=27, ST_STR_FINAL=28,
  ST_FAR_SEG_LO=29, ST_FAR_SEG_HI=30,
  ST_IO_RLO=31, ST_IO_RHI=32, ST_IO_WLO=33, ST_IO_WHI=34,
  ST_INT_GET_OFF_LO=35, ST_INT_GET_OFF_HI=36,
  ST_INT_GET_SEG_LO=37, ST_INT_GET_SEG_HI=38,
  ST_INT_WLO=39, ST_INT_WHI=40,
  ST_IRET_RLO=41, ST_IRET_RHI=42,
  ST_INTA_T1=43, ST_INTA_T2=44, ST_WAIT=45;

 logic [5:0] state;
 logic [15:0] fetch_ip;
 logic [7:0] opcode, imm_lo, disp_lo, modrm_latched;
 logic [1:0] mod;
 logic [2:0] reg_field, rm_field;
 logic direct_address;
 logic [15:0] gpr[0:7];
 logic [15:0] displacement;
  logic [19:0] ea_physical, data_address;
  logic [15:0] data_offset, str_offset;
 logic [15:0] ea_offset;
 logic [1:0] ea_segment_status,override_segment_status,direct_segment_status;
 logic [1:0] data_segment_status,string_segment_status;
 logic ea_uses_stack_segment;
 logic seg_override_valid;
 logic [1:0] seg_override_sel;
 logic [15:0] override_segment;
 logic [2:0] dest_index;
 logic [15:0] dest_value, src_value, writeback_word;
 logic [7:0] mem_low;
 logic [3:0] alu_op, decoded_alu_op;
 logic [15:0] alu_result;
 logic [11:0] alu_flags, flags_write_data, flags_write_mask;
 logic [2:0] instruction_class;
 logic decoder_valid, decoder_uses_modrm;
 logic decoder_direction, decoder_width;
 logic is_mov, is_cmp, memory_destination, is_segment_mov;
 logic is_xchg, is_lea;
 logic is_acc_imm;
 logic is_mov_imm;
 logic is_push_rm, is_pop_rm;
 logic is_not, is_neg;
 logic is_moffs;
 logic is_shift;
 logic is_xlat;
 logic [2:0] shift_op;
 logic [7:0] shift_count;
 logic [15:0] shift16_result;
 logic shift16_cf, shift16_of;
 logic [7:0] shift8_result;
 logic shift8_cf, shift8_of;
 logic [7:0] queue_data, internal_queue_data;
 logic queue_empty, internal_queue_empty, queue_full, queue_push, queue_pop, queue_flush;
 logic external_biu_active;

  function automatic logic [19:0] segment_step(
    input logic [19:0] physical_address,
    input logic [15:0] offset,
    input logic [15:0] next_offset
  );
    segment_step=(physical_address-{4'b0000,offset})+
                 {4'b0000,next_offset};
  endfunction

 logic fetch_active, data_active, string_active, jump_commit, far_jump_commit, flags_we;
 logic [15:0] jump_target;
 logic is_byte_op;
 logic is_stack_pop;
 logic is_segment_stack_pop;
 logic [1:0] segment_stack_index;
 logic is_conditional_jump;
 logic is_loop_instruction;
 logic is_imm_alu;
 logic is_near_call, is_near_ret;
 logic is_near_jmp;
 logic is_ret_imm;
 logic [15:0] ret_imm;
 logic is_lds_les;
 logic lds_phase;
 logic is_muldiv;
 logic [31:0] mul_product;
 logic mul_cf, mul_of;
 logic [31:0] div_quotient, div_remainder;
 logic div_error;
 logic signed [31:0] muldiv_dividend, muldiv_divisor;
 logic signed [31:0] muldiv_quotient_signed, muldiv_remainder_signed;
 logic [7:0] bcd_al;
 logic bcd_cf, bcd_af, bcd_ah_inc, bcd_ah_dec;
 logic is_string_op;
 logic str_is_byte;
 logic str_phase;
 logic str_repeat;
 logic rep_active, rep_z;
 logic [15:0] str_delta;
 logic [7:0] str_low;
 logic [15:0] str_data, str_src_data;
 logic [19:0] str_address;
 logic [15:0] str_cmp_result16;
 logic [7:0] str_cmp_result8;
 logic str_cmp_cf, str_cmp_pf, str_cmp_af, str_cmp_zf, str_cmp_sf, str_cmp_of;
 logic [11:0] str_cmp_flags;
 logic is_aam_aad;
 logic aam_mode;
 logic [7:0] aam_aad_al, aam_aad_ah;
 logic aam_aad_div0;
 logic [11:0] aam_aad_flags;
 logic is_far_jmp, is_far_call, is_far_ret;
 logic far_call_phase, far_ret_phase;
 logic [15:0] far_offset, far_segment;
 logic is_ff_call, is_ff_jmp, is_ff_far_call, is_ff_far_jmp;
 logic ff_far_phase;
 logic [15:0] ff_target, ff_segment;
 logic is_io, io_is_in, io_is_byte;
 logic [15:0] io_addr_reg, io_data;
 logic [7:0] io_low;
 logic io_active, inta_active;
 logic is_int, is_int_imm, is_iret;
 logic is_esc;
 logic [7:0] int_vector;
 logic [1:0] int_push_phase, iret_phase;
 logic [15:0] int_flags, int_ip, int_offset, int_segment;
 logic [7:0] iret_low;
 logic int_commit, iret_commit;
 logic nmi_prev, nmi_pending;
 logic sti_delay, interrupt_inhibit;
 logic tf_pending;
 logic hold_pending;
 logic lock_pending,lock_instruction;
 logic [15:0] prefix_len;
 logic [15:0] rep_restart_ip;
 logic is_popf;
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

 always_comb begin
  mul_product=32'd0; mul_cf=1'b0; mul_of=1'b0;
  div_quotient=32'd0; div_remainder=32'd0; div_error=1'b0;
  muldiv_dividend=32'sd0; muldiv_divisor=32'sd0;
  muldiv_quotient_signed=32'sd0; muldiv_remainder_signed=32'sd0;
  case (reg_field)
   3'd4: begin // MUL (unsigned)
    if (is_byte_op)
     mul_product={24'd0,gpr[0][7:0]}*{24'd0,dest_value[7:0]};
    else
     mul_product={16'd0,gpr[0]}*{16'd0,dest_value};
    mul_cf=is_byte_op ? (mul_product[15:8]!=8'd0) : (mul_product[31:16]!=16'd0);
    mul_of=mul_cf;
   end
   3'd5: begin // IMUL (signed)
    if (is_byte_op)
     mul_product=$unsigned($signed({{24{gpr[0][7]}},gpr[0][7:0]})*$signed({{24{dest_value[7]}},dest_value[7:0]}));
    else
     mul_product=$unsigned($signed({{16{gpr[0][15]}},gpr[0]})*$signed({{16{dest_value[15]}},dest_value}));
    mul_cf=is_byte_op ? (mul_product[15:8]!={8{mul_product[7]}})
                      : (mul_product[31:16]!={16{mul_product[15]}});
    mul_of=mul_cf;
   end
   3'd6: begin // DIV (unsigned)
    if (is_byte_op) begin
     if (dest_value[7:0]==8'd0) div_error=1'b1;
     else begin
      div_quotient={16'b0,gpr[0]}/{24'b0,dest_value[7:0]};
      div_remainder={16'b0,gpr[0]}%{24'b0,dest_value[7:0]};
      if (div_quotient[15:8]!=8'd0) div_error=1'b1;
     end
    end else begin
     if (dest_value==16'd0) div_error=1'b1;
     else begin
      div_quotient={gpr[2],gpr[0]}/{16'b0,dest_value};
      div_remainder={gpr[2],gpr[0]}%{16'b0,dest_value};
      if (div_quotient[31:16]!=16'd0) div_error=1'b1;
     end
    end
   end
   3'd7: begin // IDIV (signed)
    if (is_byte_op) begin
     if (dest_value[7:0]==8'd0) div_error=1'b1;
     else begin
      muldiv_dividend=$signed({{16{gpr[0][15]}},gpr[0]});
      muldiv_divisor=$signed({{24{dest_value[7]}},dest_value[7:0]});
      muldiv_quotient_signed=muldiv_dividend/muldiv_divisor;
      muldiv_remainder_signed=muldiv_dividend%muldiv_divisor;
      div_quotient=$unsigned(muldiv_quotient_signed);
      div_remainder=$unsigned(muldiv_remainder_signed);
      if (muldiv_quotient_signed>32'sd127 || muldiv_quotient_signed<-32'sd128) div_error=1'b1;
     end
    end else begin
     if (dest_value==16'd0) div_error=1'b1;
     else if (dest_value==16'hffff && {gpr[2],gpr[0]}==32'h80000000) div_error=1'b1;
     else begin
      muldiv_dividend=$signed({gpr[2],gpr[0]});
      muldiv_divisor=$signed({{16{dest_value[15]}},dest_value});
      muldiv_quotient_signed=muldiv_dividend/muldiv_divisor;
      muldiv_remainder_signed=muldiv_dividend%muldiv_divisor;
      div_quotient=$unsigned(muldiv_quotient_signed);
      div_remainder=$unsigned(muldiv_remainder_signed);
      if (muldiv_quotient_signed>32'sd32767 || muldiv_quotient_signed<-32'sd32768) div_error=1'b1;
     end
    end
   end
   default: ;
  endcase
 end

 always_comb begin
  logic [7:0] old_al;
  old_al=gpr[0][7:0];
  bcd_al=old_al;
  bcd_cf=1'b0; bcd_af=1'b0; bcd_ah_inc=1'b0; bcd_ah_dec=1'b0;
  case (opcode)
   8'h27: begin // DAA
    if (flags[4] || (bcd_al[3:0]>4'd9)) begin
     bcd_al=bcd_al+8'd6;
     bcd_af=1'b1;
    end
    if (flags[0] || (old_al>8'h99)) begin
     bcd_al=bcd_al+8'h60;
     bcd_cf=1'b1;
    end
   end
   8'h2f: begin // DAS
    if (flags[4] || (bcd_al[3:0]>4'd9)) begin
      bcd_cf=flags[0] || (bcd_al<8'd6);
     bcd_al=bcd_al-8'd6;
     bcd_af=1'b1;
    end
    if (flags[0] || (old_al>8'h99)) begin
     bcd_al=bcd_al-8'h60;
     bcd_cf=1'b1;
    end
   end
   8'h37: begin // AAA
    if (flags[4] || (bcd_al[3:0]>4'd9)) begin
     bcd_al=(bcd_al+8'd6)&8'h0f;
     bcd_cf=1'b1; bcd_af=1'b1; bcd_ah_inc=1'b1;
    end else begin
     bcd_al=bcd_al&8'h0f;
    end
   end
   8'h3f: begin // AAS
    if (flags[4] || (bcd_al[3:0]>4'd9)) begin
     bcd_al=(bcd_al-8'd6)&8'h0f;
     bcd_cf=1'b1; bcd_af=1'b1; bcd_ah_dec=1'b1;
    end else begin
     bcd_al=bcd_al&8'h0f;
    end
   end
   default: ;
  endcase
 end

 always_comb begin
  logic [15:0] lhs, rhs;
  str_delta = str_is_byte ? (flags[10] ? 16'hffff : 16'd1)
                          : (flags[10] ? 16'hfffe : 16'd2);
  lhs=16'd0; rhs=16'd0;
  case (opcode)
   8'ha6,8'ha7: begin lhs=str_src_data; rhs=str_data; end // CMPS
   8'hae,8'haf: begin lhs=gpr[0]; rhs=str_data; end        // SCAS
   default: ;
  endcase
  str_cmp_cf=1'b0; str_cmp_pf=1'b0; str_cmp_af=1'b0;
  str_cmp_zf=1'b0; str_cmp_sf=1'b0; str_cmp_of=1'b0;
  str_cmp_result16=16'd0; str_cmp_result8=8'd0;
  if (str_is_byte) begin
   logic [8:0] wide8;
   wide8={1'b0,lhs[7:0]}-{1'b0,rhs[7:0]};
   str_cmp_result8=wide8[7:0];
   str_cmp_cf=wide8[8];
   str_cmp_zf=(str_cmp_result8==8'd0);
   str_cmp_sf=str_cmp_result8[7];
   str_cmp_pf=~^str_cmp_result8;
   str_cmp_af=({1'b0,lhs[3:0]}<{1'b0,rhs[3:0]});
   str_cmp_of=(lhs[7]!=rhs[7])&&(lhs[7]!=str_cmp_result8[7]);
  end else begin
   logic [16:0] wide16;
   wide16={1'b0,lhs}-{1'b0,rhs};
   str_cmp_result16=wide16[15:0];
   str_cmp_cf=wide16[16];
   str_cmp_zf=(str_cmp_result16==16'd0);
   str_cmp_sf=str_cmp_result16[15];
   str_cmp_pf=~^str_cmp_result16[7:0];
   str_cmp_af=({1'b0,lhs[3:0]}<{1'b0,rhs[3:0]});
   str_cmp_of=(lhs[15]!=rhs[15])&&(lhs[15]!=str_cmp_result16[15]);
  end
  str_cmp_flags=12'd0;
  str_cmp_flags[0]=str_cmp_cf;
  str_cmp_flags[2]=str_cmp_pf;
  str_cmp_flags[4]=str_cmp_af;
  str_cmp_flags[6]=str_cmp_zf;
  str_cmp_flags[7]=str_cmp_sf;
  str_cmp_flags[11]=str_cmp_of;
  str_repeat=1'b0;
  if (rep_active && (gpr[1]!=16'd0)) begin
   case (opcode)
    8'ha4,8'ha5,8'haa,8'hab,8'hac,8'had: str_repeat=1'b1;
    8'ha6,8'ha7,8'hae,8'haf: str_repeat = rep_z ? str_cmp_zf : !str_cmp_zf;
    default: str_repeat=1'b0;
   endcase
  end
 end

 always_comb begin
  aam_aad_al=8'd0; aam_aad_ah=8'd0; aam_aad_div0=1'b0;
  aam_aad_flags=12'd0;
  if (is_aam_aad) begin
   if (aam_mode) begin // AAM: AH=AL/imm, AL=AL%imm
    if (queue_data==8'd0) aam_aad_div0=1'b1;
    else begin
     aam_aad_ah=gpr[0][7:0]/queue_data;
     aam_aad_al=gpr[0][7:0]%queue_data;
    end
   end else begin // AAD: AL=(AH*imm+AL)&FFh, AH=0
    aam_aad_al=(gpr[0][15:8]*queue_data+gpr[0][7:0])&8'hff;
   end
   aam_aad_flags[7]=aam_aad_al[7];
   aam_aad_flags[6]=(aam_aad_al==8'd0);
   aam_aad_flags[2]=~^aam_aad_al;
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
  .is_register(), .is_memory(), .has_displacement(), .displacement_bytes(),
  .direct_address(direct_address)
 );
 effective_address_8086 u_ea(
  .mod(mod), .rm(rm_field), .displacement(displacement),
  .bx(gpr[3]), .bp(gpr[5]), .si(gpr[6]), .di(gpr[7]),
  .ds(ds), .ss(ss), .segment_override_valid(seg_override_valid),
  .segment_override(override_segment), .effective_offset(ea_offset), .selected_segment(),
  .physical_address(ea_physical), .uses_stack_segment(ea_uses_stack_segment)
 );

 always_comb begin
  case(seg_override_sel)
   2'd0: override_segment_status=2'b00; // ES
   2'd1: override_segment_status=2'b10; // CS
   2'd2: override_segment_status=2'b01; // SS
   default: override_segment_status=2'b11; // DS
  endcase
  ea_segment_status=seg_override_valid ? override_segment_status :
                    (ea_uses_stack_segment ? 2'b01 : 2'b11);
  direct_segment_status=seg_override_valid ? override_segment_status : 2'b11;
 end
 instruction_decoder_8086 u_decoder(
  .opcode(opcode), .valid(decoder_valid), .illegal_opcode(),
  .uses_modrm(decoder_uses_modrm), .direction(decoder_direction),
  .width(decoder_width), .alu_operation(decoded_alu_op),
  .reg_write(), .flags_write(), .memory_read(), .memory_write(),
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
 shift_rotate #(.WIDTH(16)) u_shift16(
  .value(dest_value), .op(shift_op), .count(shift_count), .carry_in(flags[0]),
  .result(shift16_result), .carry_out(shift16_cf), .overflow(shift16_of)
 );
 shift_rotate #(.WIDTH(8)) u_shift8(
  .value(dest_value[7:0]), .op(shift_op), .count(shift_count), .carry_in(flags[0]),
  .result(shift8_result), .carry_out(shift8_cf), .overflow(shift8_of)
 );
 flags_register u_flags(
  .clk(clk), .reset_n(reset_n), .write_enable(flags_we),
  .write_data(flags_write_data), .write_mask(flags_write_mask), .flags(flags)
 );

 // Data operands own the memory port while active. Otherwise the fetch engine
 // fills the six-byte queue. A taken branch flushes all stale prefetched bytes.
 always_comb begin
  mem_word_access=1'b0; mem_word_second=1'b0;
  io_word_access=1'b0; io_word_second=1'b0;
  case(state)
   ST_MEM_RLO,ST_MEM_WLO: mem_word_access=!is_byte_op;
   ST_MEM_RHI,ST_MEM_WHI: begin mem_word_access=1'b1; mem_word_second=1'b1; end
   ST_STR_RLO,ST_STR_WLO: mem_word_access=!str_is_byte;
   ST_STR_RHI,ST_STR_WHI: begin mem_word_access=1'b1; mem_word_second=1'b1; end
   ST_INT_GET_OFF_LO,ST_INT_GET_SEG_LO,ST_IRET_RLO,ST_INT_WLO:
    mem_word_access=1'b1;
   ST_INT_GET_OFF_HI,ST_INT_GET_SEG_HI,ST_IRET_RHI,ST_INT_WHI: begin
    mem_word_access=1'b1; mem_word_second=1'b1;
   end
   ST_IO_RLO,ST_IO_WLO: io_word_access=!io_is_byte;
   ST_IO_RHI,ST_IO_WHI: begin io_word_access=1'b1; io_word_second=1'b1; end
   default: ;
  endcase
 end

 always_comb begin
  string_active = (state==ST_STR_RLO || state==ST_STR_RHI ||
                   state==ST_STR_WLO || state==ST_STR_WHI);
  data_active = (state==ST_MEM_RLO || state==ST_MEM_RHI ||
                 state==ST_MEM_WLO || state==ST_MEM_WHI ||
                 state==ST_INT_GET_OFF_LO || state==ST_INT_GET_OFF_HI ||
                 state==ST_INT_GET_SEG_LO || state==ST_INT_GET_SEG_HI ||
                 state==ST_INT_WLO || state==ST_INT_WHI ||
                 state==ST_IRET_RLO || state==ST_IRET_RHI) || string_active;
  io_active = (state==ST_IO_RLO || state==ST_IO_RHI ||
               state==ST_IO_WLO || state==ST_IO_WHI);
  inta_active = (state==ST_INTA_T1 || state==ST_INTA_T2);
  fetch_active = !external_biu_active && !data_active && !io_active && !inta_active && !halted && !illegal_opcode && !queue_full;
  mem_req=1'b0; mem_we=1'b0; mem_addr=20'd0; mem_segment=2'b00; mem_wdata=8'd0;
  io_req=1'b0; io_we=1'b0; io_addr=16'd0; io_wdata=8'd0;
  if (data_active) begin
   mem_req=1'b1;
   mem_addr=string_active ? str_address : data_address;
   mem_segment=string_active ? string_segment_status : data_segment_status;
   if (state==ST_MEM_WLO) begin
    mem_we=1'b1; mem_wdata=writeback_word[7:0];
   end else if (state==ST_MEM_WHI) begin
    mem_we=1'b1; mem_wdata=writeback_word[15:8];
   end else if (state==ST_STR_WLO) begin
    mem_we=1'b1; mem_wdata=str_data[7:0];
   end else if (state==ST_STR_WHI) begin
    mem_we=1'b1; mem_wdata=str_data[15:8];
   end else if (state==ST_INT_WLO) begin
    mem_we=1'b1; mem_wdata=writeback_word[7:0];
   end else if (state==ST_INT_WHI) begin
    mem_we=1'b1; mem_wdata=writeback_word[15:8];
   end
  end else if (fetch_active) begin
   mem_req=1'b1;
   mem_addr={cs,4'b0000}+{4'b0000,fetch_ip};
   mem_segment=2'b10;
  end
  if (io_active) begin
   io_req=1'b1;
   io_addr=io_addr_reg;
   if (state==ST_IO_WLO) begin
    io_we=1'b1;
    io_wdata=io_data[7:0];
   end else if (state==ST_IO_WHI) begin
    io_we=1'b1;
    io_wdata=io_data[15:8];
   end
  end
   // HOLD releases the external memory and I/O buses after the current
   // byte transaction. Prefetched instructions can still drain from the queue,
   // but no new fetch or data transaction is presented on the bus.
   if (hold_pending) begin
    mem_req=1'b0; mem_we=1'b0;
    io_req=1'b0; io_we=1'b0;
   end
 end

 assign external_biu_active = (biu_external_enable === 1'b1);
 assign queue_data = external_biu_active ? biu_queue_data : internal_queue_data;
 assign queue_empty = external_biu_active ? biu_queue_empty : internal_queue_empty;
 assign biu_queue_pop = external_biu_active && queue_pop;
 assign biu_flush = external_biu_active && queue_flush;
 // Redirect metadata is presented in the same cycle as flush, avoiding a
 // stale-address fetch window after control-flow changes.
 always_comb begin
  // In external-BIU mode the legacy prefetch pointer is intentionally frozen.
  // Redirects must therefore start from the EU's architectural next IP.
  biu_redirect_ip = ip;
  biu_redirect_cs = cs;
  if (jump_commit) biu_redirect_ip = jump_target;
  else if (far_jump_commit) begin
   biu_redirect_ip = far_offset;
   biu_redirect_cs = far_segment;
  end else if (call_commit) begin
   if (is_far_call) begin
    biu_redirect_ip = far_offset;
    biu_redirect_cs = far_segment;
   end else biu_redirect_ip = call_target;
  end else if (ret_commit) begin
   if (is_far_ret) begin
    biu_redirect_ip = far_offset;
    biu_redirect_cs = {mem_rdata,mem_low};
   end else biu_redirect_ip = {mem_rdata,mem_low};
  end else if (pop_cs_commit) begin
   // POP CS changes the segment while retaining the already-advanced IP.
   biu_redirect_ip = ip;
   biu_redirect_cs = {mem_rdata,mem_low};
  end else if (int_commit) begin
   biu_redirect_ip = int_offset;
   biu_redirect_cs = int_segment;
  end else if (iret_commit) begin
   // IRET loaded IP and CS in its preceding two stack-read phases.
   biu_redirect_ip = ip;
   biu_redirect_cs = cs;
  end else if ((state==ST_IMM_HI && is_near_jmp && queue_pop))
   biu_redirect_ip = {queue_data,imm_lo};
  else if ((state==ST_MODRM_DECODE && is_ff_jmp && mod==2'b11))
   biu_redirect_ip = (rm_field==3'd0)?gpr[0]:(rm_field==3'd1)?gpr[1]:(rm_field==3'd2)?gpr[2]:(rm_field==3'd3)?gpr[3]:(rm_field==3'd4)?gpr[4]:(rm_field==3'd5)?gpr[5]:(rm_field==3'd6)?gpr[6]:gpr[7];
  else if ((state==ST_MEM_RHI && is_ff_jmp && mem_ready))
   biu_redirect_ip = {mem_rdata,mem_low};
  else if ((state==ST_MEM_RHI && is_ff_far_jmp && ff_far_phase==1'b1 && mem_ready)) begin
   biu_redirect_ip = ff_target;
   biu_redirect_cs = ff_segment;
  end
 end

 prefetch_queue u_prefetch(
  .clk(clk), .reset_n(reset_n), .flush(queue_flush && !external_biu_active),
  .push(queue_push && !external_biu_active), .push_data(mem_rdata),
  .pop(queue_pop && !external_biu_active),
  .pop_data(internal_queue_data), .empty(internal_queue_empty),
  .full(queue_full), .count()
 );

 always_comb begin
  flags_we=1'b0;
  flags_write_data=12'h000;
  flags_write_mask=12'h000;
  if (state==ST_EXEC && !is_mov && !is_not && !is_shift && !is_muldiv) begin
   flags_we=1'b1;
   flags_write_data = is_byte_op ? alu8_flags : alu_flags;
   flags_write_mask=12'h8d5;
   if (alu_op==4'd8 || alu_op==4'd9) flags_write_mask=12'h8d4;
  end
  if (state==ST_EXEC && is_muldiv && (reg_field==3'd4 || reg_field==3'd5)) begin
   flags_we=1'b1;
   flags_write_mask=12'h801;
   flags_write_data=12'h000;
   flags_write_data[0]=mul_cf;
   flags_write_data[11]=mul_of;
  end
  if (state==ST_EXEC && is_shift && shift_count!=8'd0) begin
   flags_we=1'b1;
   flags_write_mask=12'h8d5;
   flags_write_data=12'h000;
   flags_write_data[0]=is_byte_op ? shift8_cf : shift16_cf;
   flags_write_data[2]=is_byte_op ? ~^shift8_result : ~^shift16_result[7:0];
   flags_write_data[6]=is_byte_op ? (shift8_result==8'h00) : (shift16_result==16'h0000);
   flags_write_data[7]=is_byte_op ? shift8_result[7] : shift16_result[15];
   flags_write_data[11]=is_byte_op ? shift8_of : shift16_of;
  end
  if (state==ST_DECODE) begin
   case (opcode)
    8'hf8: begin // CLC
     flags_we=1'b1; flags_write_mask=12'h001; flags_write_data=12'h000;
    end
    8'hf9: begin // STC
     flags_we=1'b1; flags_write_mask=12'h001; flags_write_data=12'h001;
    end
    8'hf5: begin // CMC
     flags_we=1'b1; flags_write_mask=12'h001;
     flags_write_data[0]=~flags[0];
    end
    8'hfc: begin // CLD
     flags_we=1'b1; flags_write_mask=12'h400; flags_write_data=12'h000;
    end
    8'hfd: begin // STD
     flags_we=1'b1; flags_write_mask=12'h400; flags_write_data=12'h400;
    end
    8'hfa: begin // CLI
     flags_we=1'b1; flags_write_mask=12'h200; flags_write_data=12'h000;
    end
    8'hfb: begin // STI
     flags_we=1'b1; flags_write_mask=12'h200; flags_write_data=12'h200;
    end
    8'h9e: begin // SAHF: SF,ZF,AF,PF,CF from AH
     flags_we=1'b1; flags_write_mask=12'h0d5;
     flags_write_data[7]=gpr[0][15];
     flags_write_data[6]=gpr[0][14];
     flags_write_data[4]=gpr[0][12];
     flags_write_data[2]=gpr[0][10];
     flags_write_data[0]=gpr[0][8];
    end
    8'h27,8'h2f: begin // DAA/DAS: adjust AL and update arithmetic flags.
     flags_we=1'b1; flags_write_mask=12'h0d5;
     flags_write_data=12'h000;
     flags_write_data[0]=bcd_cf;
     flags_write_data[4]=bcd_af;
     flags_write_data[6]=(bcd_al==8'd0);
     flags_write_data[7]=bcd_al[7];
     flags_write_data[2]=~^bcd_al;
    end
    8'h37,8'h3f: begin // AAA/AAS: adjust AL/AH and update AF/CF.
     flags_we=1'b1; flags_write_mask=12'h011;
     flags_write_data=12'h000;
     flags_write_data[0]=bcd_cf;
     flags_write_data[4]=bcd_af;
    end
    default: ;
   endcase
  end
  if (state==ST_MEM_RHI && is_popf) begin // POPF
   flags_we=1'b1;
   flags_write_mask=12'hfd5;
   flags_write_data={mem_rdata[3:0],mem_low};
  end
  if (state==ST_STR_FINAL && (opcode==8'ha6 || opcode==8'ha7 ||
                               opcode==8'hae || opcode==8'haf)) begin
   flags_we=1'b1;
   flags_write_mask=12'h8d5;
   flags_write_data=str_cmp_flags;
  end
  if (state==ST_IMM_LO && is_aam_aad && !aam_aad_div0) begin
   flags_we=1'b1;
   flags_write_mask=12'h0c4;
   flags_write_data=aam_aad_flags;
  end
  if (state==ST_INT_WHI && int_push_phase==2'd0 && mem_ready) begin
   flags_we=1'b1;
   flags_write_mask=12'h300;
   flags_write_data=12'h000;
  end
  if (state==ST_IRET_RHI && iret_phase==2'd2 && mem_ready) begin
   flags_we=1'b1;
   flags_write_mask=12'hfd5;
   flags_write_data={mem_rdata[3:0],iret_low};
  end
 end

   assign queue_push=!external_biu_active && !hold_pending && fetch_active && mem_ready;
  assign queue_pop=!queue_empty &&
    (state==ST_OPCODE || state==ST_IMM_LO || state==ST_IMM_HI ||
     state==ST_MODRM || state==ST_DISP_LO || state==ST_DISP_HI ||
     state==ST_JMP_DISP || state==ST_ALU_IMM_LO || state==ST_ALU_IMM_HI ||
     state==ST_MOV_IMM_LO || state==ST_MOV_IMM_HI ||
     state==ST_MOFFS_LO || state==ST_MOFFS_HI ||
     state==ST_FAR_SEG_LO || state==ST_FAR_SEG_HI);
  assign queue_flush=jump_commit || far_jump_commit || call_commit || ret_commit ||
                     pop_cs_commit || int_commit || iret_commit ||
                     (state==ST_IMM_HI && is_near_jmp && queue_pop) ||
                     (state==ST_MODRM_DECODE && is_ff_jmp && mod==2'b11) ||
                     (state==ST_MEM_RHI && is_ff_jmp && mem_ready) ||
                     (state==ST_MEM_RHI && is_ff_far_jmp && ff_far_phase==1'b1 && mem_ready);

assign jump_commit=(state==ST_JMP_DISP) && !queue_empty && branch_taken;
assign call_commit=(state==ST_MEM_WHI) &&
                   (is_near_call || is_ff_call ||
                    (is_far_call && far_call_phase==1'b1)) && mem_ready;
assign ret_commit=(state==ST_MEM_RHI) &&
                  (is_near_ret || (is_far_ret && far_ret_phase==1'b1)) && mem_ready;
assign far_jump_commit=(state==ST_FAR_SEG_HI) && is_far_jmp && queue_pop;
 // POP CS changes the code-segment base; discard bytes prefetched under old CS.
 assign pop_cs_commit=(state==ST_MEM_RHI) && is_segment_stack_pop && (segment_stack_index==2'd1) && mem_ready;
 assign int_commit=(state==ST_INT_WHI) && (int_push_phase==2'd2) && mem_ready;
 assign iret_commit=(state==ST_IRET_RHI) && (iret_phase==2'd2) && mem_ready;
 assign jump_target=ip+16'd1+{{8{queue_data[7]}},queue_data};
 assign hlda=hold_pending;
 assign bus_lock=lock_instruction && !illegal_opcode && !halted;
 assign inta_n=!inta_active;

 always_ff @(posedge clk or negedge reset_n) begin
  if (!reset_n) begin
   state<=ST_OPCODE; fetch_ip<=16'h0000; ip<=16'h0000;
   cs<=RESET_CS; ds<=16'h0000; ss<=16'h0000; es<=16'h0000;
   opcode<=8'h00; imm_lo<=8'h00; disp_lo<=8'h00; displacement<=16'h0000;
   modrm_latched<=8'h00; dest_index<=3'd0;
   dest_value<=16'h0000; src_value<=16'h0000; writeback_word<=16'h0000;
    mem_low<=8'h00; data_address<=20'h00000; data_offset<=16'h0000;
    str_offset<=16'h0000; alu_op<=4'd0;
   data_segment_status<=2'b11; string_segment_status<=2'b11;
   is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0; is_byte_op<=1'b0; is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0; is_acc_imm<=1'b0; is_mov_imm<=1'b0; is_push_rm<=1'b0; is_pop_rm<=1'b0; is_not<=1'b0; is_neg<=1'b0; is_moffs<=1'b0; is_shift<=1'b0; is_xlat<=1'b0; shift_op<=3'd0; shift_count<=8'd0; is_stack_pop<=1'b0; is_segment_stack_pop<=1'b0; segment_stack_index<=2'd0; is_conditional_jump<=1'b0; is_loop_instruction<=1'b0; is_imm_alu<=1'b0; is_near_call<=1'b0; is_near_ret<=1'b0; is_ret_imm<=1'b0; ret_imm<=16'h0000; is_lds_les<=1'b0; lds_phase<=1'b0; is_muldiv<=1'b0; is_string_op<=1'b0; str_is_byte<=1'b0; str_phase<=1'b0; rep_active<=1'b0; rep_z<=1'b0; str_low<=8'h00; str_data<=16'h0000; str_src_data<=16'h0000; str_address<=20'h00000; is_aam_aad<=1'b0; aam_mode<=1'b0; is_far_jmp<=1'b0; is_far_call<=1'b0; is_far_ret<=1'b0; far_call_phase<=1'b0; far_ret_phase<=1'b0; far_offset<=16'h0000; far_segment<=16'h0000; is_popf<=1'b0; call_target<=16'h0000;
   is_io<=1'b0; io_is_in<=1'b0; io_is_byte<=1'b0;
   io_addr_reg<=16'h0000; io_data<=16'h0000; io_low<=8'h00;
   is_int<=1'b0; is_int_imm<=1'b0; is_iret<=1'b0;
   is_esc<=1'b0;
   is_near_jmp<=1'b0;
   is_ff_call<=1'b0; is_ff_jmp<=1'b0; is_ff_far_call<=1'b0; is_ff_far_jmp<=1'b0;
   ff_far_phase<=1'b0; ff_target<=16'h0000; ff_segment<=16'h0000;
   int_vector<=8'h00; int_push_phase<=2'd0; iret_phase<=2'd0;
   int_flags<=16'h0000; int_ip<=16'h0000; int_offset<=16'h0000; int_segment<=16'h0000;
   iret_low<=8'h00;
   nmi_prev<=1'b0; nmi_pending<=1'b0;
   sti_delay<=1'b0; interrupt_inhibit<=1'b0;
   tf_pending<=1'b0;
   hold_pending<=1'b0;
   lock_pending<=1'b0; lock_instruction<=1'b0;
   prefix_len<=16'd0; rep_restart_ip<=16'h0000;
   seg_override_valid<=1'b0; seg_override_sel<=2'd0;
   halted<=1'b0; illegal_opcode<=1'b0;
   for (integer i=0; i<8; i=i+1) gpr[i]<=16'h0000;
  end else begin
   if (queue_push) fetch_ip<=fetch_ip+16'd1;
   if (queue_pop) ip<=ip+16'd1;
   nmi_prev<=nmi;
   if (nmi && !nmi_prev) nmi_pending<=1'b1;
    // Acknowledge HOLD only after the current memory or I/O byte transaction
    // completes. HLDA stays asserted until HOLD is removed.
    if (hold) begin
     if (!hold_pending && !bus_lock &&
         !(mem_word_access && !mem_word_second) &&
         !(mem_req && !mem_ready) && !(io_req && !io_ready) && !inta_active)
      hold_pending<=1'b1;
    end else begin
     hold_pending<=1'b0;
    end
   // POPF and IRET are the only ways this core sets TF. When either restores
   // TF=1, the 8086 defers the single-step trap until after the following
   // instruction; tf_pending implements that one-instruction delay.
   if (state==ST_MEM_RHI && is_popf && mem_ready) tf_pending<=mem_rdata[0];
   if (state==ST_IRET_RHI && iret_phase==2'd2 && mem_ready) tf_pending<=mem_rdata[0];

   case (state)
    ST_OPCODE: begin
     if(lock_instruction) lock_instruction<=1'b0;
     if (!seg_override_valid && !rep_active && !lock_pending &&
          (nmi_pending ||
           (!interrupt_inhibit && intr && flags[9] && !sti_delay))) begin
      if (nmi_pending) begin
       int_vector<=8'h02;
         data_offset<=16'h0008;
       data_address<={10'b0,8'h02,2'b00};
       data_segment_status<=2'b11;
       nmi_pending<=1'b0;
       state<=ST_INT_GET_OFF_LO;
      end else begin
       // INTR: acknowledge with two INTA cycles and latch the
       // controller-supplied vector at the second INTA before reading the
       // interrupt-vector table.
       state<=ST_INTA_T1;
      end
      int_flags<=flags;
      int_ip<=ip;
      int_push_phase<=2'd0;
      is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
      tf_pending<=1'b0;
     end else if (!seg_override_valid && !rep_active && !lock_pending &&
                  !interrupt_inhibit && !sti_delay &&
                  flags[8] && !tf_pending) begin
      // Single-step trap: vector 1 fires at the instruction boundary after
      // the completed instruction. TF is saved on the stack and then cleared
      // with IF by the interrupt-entry sequence.
      int_vector<=8'h01;
      int_flags<=flags;
      int_ip<=ip;
      int_push_phase<=2'd0;
      data_offset<=16'h0004;
      data_address<={10'b0,8'h01,2'b00};
      data_segment_status<=2'b11;
      is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
      tf_pending<=1'b0;
      state<=ST_INT_GET_OFF_LO;
     end else if (queue_pop) begin
      // Consume a deferred single-step trap only once the next instruction is
      // actually fetched; waiting for a prefetch byte must not drop the delay.
      tf_pending<=1'b0;
      opcode<=queue_data;
      state<=ST_DECODE;
     end
    end

    ST_DECODE: begin
     // Decode controls describe the current opcode only. Clear them before
     // selecting a handler so a byte/word or instruction-class choice cannot
     // leak into a later opcode that does not explicitly assign that flag.
     is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0; is_byte_op<=1'b0;
     is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0; is_acc_imm<=1'b0;
     is_mov_imm<=1'b0; is_push_rm<=1'b0; is_pop_rm<=1'b0; is_not<=1'b0;
     is_neg<=1'b0; is_moffs<=1'b0; is_shift<=1'b0; is_xlat<=1'b0;
     is_stack_pop<=1'b0; is_segment_stack_pop<=1'b0;
     is_conditional_jump<=1'b0; is_loop_instruction<=1'b0;
     is_imm_alu<=1'b0; is_near_call<=1'b0; is_near_ret<=1'b0;
     is_near_jmp<=1'b0; is_ret_imm<=1'b0; is_lds_les<=1'b0; lds_phase<=1'b0;
     is_muldiv<=1'b0; is_string_op<=1'b0; str_is_byte<=1'b0; str_phase<=1'b0;
     is_aam_aad<=1'b0; aam_mode<=1'b0;
     is_far_jmp<=1'b0; is_far_call<=1'b0; is_far_ret<=1'b0;
     far_call_phase<=1'b0; far_ret_phase<=1'b0;
     is_ff_call<=1'b0; is_ff_jmp<=1'b0; is_ff_far_call<=1'b0;
     is_ff_far_jmp<=1'b0; ff_far_phase<=1'b0;
     is_io<=1'b0; io_is_in<=1'b0; io_is_byte<=1'b0;
     is_int<=1'b0; is_int_imm<=1'b0; is_iret<=1'b0; is_esc<=1'b0;
     is_popf<=1'b0;
     if (!(opcode==8'hf0 || opcode==8'h26 || opcode==8'h2e ||
           opcode==8'h36 || opcode==8'h3e || opcode==8'hf2 || opcode==8'hf3)) begin
      if(lock_pending) lock_instruction<=1'b1;
      lock_pending<=1'b0;
      prefix_len<=16'd0;
      // STI and MOV SS/POP SS inhibit the next instruction boundary. A
      // repeated string is one instruction, so its inhibit survives the
      // string opcode decode and is cleared only when the repeat finishes.
      if (!(rep_active &&
            ((opcode>=8'ha4 && opcode<=8'ha7) ||
             (opcode>=8'haa && opcode<=8'haf)))) begin
       sti_delay<=1'b0;
       interrupt_inhibit<=1'b0;
      end
     end
     if (opcode!=8'hf2 && opcode!=8'hf3 &&
         !(opcode>=8'ha4 && opcode<=8'ha7) &&
         !(opcode>=8'haa && opcode<=8'haf) &&
         !(opcode==8'h26 || opcode==8'h2e || opcode==8'h36 || opcode==8'h3e) &&
         opcode!=8'hf0)
      rep_active<=1'b0;
     if (opcode==8'h26 || opcode==8'h2e || opcode==8'h36 || opcode==8'h3e) begin
      seg_override_valid<=1'b1;
      prefix_len<=prefix_len+16'd1;
      case (opcode)
       8'h26: seg_override_sel<=2'd0;
       8'h2e: seg_override_sel<=2'd1;
       8'h36: seg_override_sel<=2'd2;
       default: seg_override_sel<=2'd3;
      endcase
      state<=ST_OPCODE;
     end else if (opcode==8'hf0) begin
      // LOCK prefix: consume it; the bus model does not implement atomic lock.
      lock_pending<=1'b1;
      prefix_len<=prefix_len+16'd1;
      state<=ST_OPCODE;
     end else if (opcode==8'hf2 || opcode==8'hf3) begin
      rep_active<=1'b1;
      rep_z<=(opcode==8'hf3);
      prefix_len<=prefix_len+16'd1;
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
      is_mov<=1'b0; is_cmp<=1'b0; is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      is_stack_pop<=1'b0; memory_destination<=1'b0;
      state<=ST_MODRM;
    end else if (opcode==8'h04 || opcode==8'h05 || opcode==8'h0c || opcode==8'h0d ||
                 opcode==8'h14 || opcode==8'h15 || opcode==8'h1c || opcode==8'h1d ||
                 opcode==8'h24 || opcode==8'h25 || opcode==8'h2c || opcode==8'h2d ||
                 opcode==8'h34 || opcode==8'h35 || opcode==8'h3c || opcode==8'h3d ||
                 opcode==8'ha8 || opcode==8'ha9) begin
      // Accumulator immediate ALU: AL,imm8 (even) or AX,imm16 (odd).
      is_acc_imm<=1'b1;
      is_byte_op<=!opcode[0];
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0; is_imm_alu<=1'b0;
      dest_index<=3'd0;
      dest_value<=opcode[0] ? gpr[0] : {8'h00,gpr[0][7:0]};
      case (opcode)
       8'h04,8'h05: alu_op<=4'd0;  // ADD
       8'h0c,8'h0d: alu_op<=4'd5;  // OR
       8'h14,8'h15: alu_op<=4'd1;  // ADC
       8'h1c,8'h1d: alu_op<=4'd3;  // SBB
       8'h24,8'h25: alu_op<=4'd4;  // AND
       8'h2c,8'h2d: alu_op<=4'd2;  // SUB
       8'h34,8'h35: alu_op<=4'd6;  // XOR
       8'h3c,8'h3d: begin alu_op<=4'd10; is_cmp<=1'b1; end // CMP
       default: begin alu_op<=4'd11; is_cmp<=1'b1; end      // TEST
      endcase
      state<=ST_IMM_LO;
    end else if (opcode==8'hc6 || opcode==8'hc7) begin
      // MOV r/m8,imm8 (C6) or MOV r/m16,imm16 (C7).
      is_mov_imm<=1'b1;
      is_byte_op<=!opcode[0];
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      is_acc_imm<=1'b0; is_imm_alu<=1'b0;
      state<=ST_MODRM;
    end else if (opcode==8'hfe || opcode==8'hff) begin
      // FE/FF group: INC/DEC r/m and PUSH r/m16 selected by reg_field.
      is_byte_op<=(opcode==8'hfe);
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      is_acc_imm<=1'b0; is_imm_alu<=1'b0; is_mov_imm<=1'b0;
      is_push_rm<=1'b0; is_pop_rm<=1'b0;
      state<=ST_MODRM;
    end else if (opcode==8'h8f) begin
      // POP r/m16.
      is_byte_op<=1'b0;
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      is_acc_imm<=1'b0; is_imm_alu<=1'b0; is_mov_imm<=1'b0;
      is_push_rm<=1'b0; is_pop_rm<=1'b1;
      state<=ST_MODRM;
    end else if (opcode==8'hf6 || opcode==8'hf7) begin
      // F6/F7 group: NOT/NEG r/m selected by reg_field.
      is_byte_op<=(opcode==8'hf6);
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      is_acc_imm<=1'b0; is_imm_alu<=1'b0; is_mov_imm<=1'b0;
      is_push_rm<=1'b0; is_pop_rm<=1'b0; is_not<=1'b0; is_neg<=1'b0;
     is_muldiv<=1'b0;
      state<=ST_MODRM;
    end else if (opcode>=8'ha0 && opcode<=8'ha3) begin
      // MOV AL/AX,[moffs16] (A0/A1) and MOV [moffs16],AL/AX (A2/A3).
      is_moffs<=1'b1;
      is_byte_op<=!opcode[0];
      memory_destination<=opcode[1];
      is_mov<=1'b0; is_cmp<=1'b0; is_segment_mov<=1'b0;
      is_xchg<=1'b0; is_lea<=1'b0; is_acc_imm<=1'b0; is_imm_alu<=1'b0;
      is_mov_imm<=1'b0; is_push_rm<=1'b0; is_pop_rm<=1'b0;
      is_not<=1'b0; is_neg<=1'b0;
      state<=ST_MOFFS_LO;
    end else if (opcode>=8'hd0 && opcode<=8'hd3) begin
      // D0/D1 shift by one; D2/D3 shift by CL.
      is_shift<=1'b1;
      is_byte_op<=(opcode==8'hd0 || opcode==8'hd2);
      shift_count<=((opcode==8'hd0 || opcode==8'hd1) ? 8'd1 : gpr[1][7:0]);
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0;
      is_segment_mov<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      is_acc_imm<=1'b0; is_imm_alu<=1'b0; is_mov_imm<=1'b0;
      is_push_rm<=1'b0; is_pop_rm<=1'b0; is_not<=1'b0; is_neg<=1'b0;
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
      data_offset<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      data_segment_status<=2'b01;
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
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0; is_segment_stack_pop<=1'b1;
      interrupt_inhibit<=(opcode==8'h17);
      seg_override_valid<=1'b0;
      state<=ST_MEM_RLO;
     end else if (opcode>=8'h50 && opcode<=8'h57) begin
      // 8086 PUSH SP stores the decremented value of SP.
      dest_index<=opcode[2:0];
      writeback_word<=(opcode[2:0]==3'd4) ? (gpr[4]-16'd2) : gpr[opcode[2:0]];
      gpr[4]<=gpr[4]-16'd2;
      data_offset<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      data_segment_status<=2'b01;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_MEM_WLO;
     end else if (opcode>=8'h58 && opcode<=8'h5f) begin
      // POP r16: read SS:SP, then increment SP after the complete word arrives.
      dest_index<=opcode[2:0];
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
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
      is_mov<=1'b0; is_cmp<=1'b0; memory_destination<=1'b0; is_xchg<=1'b0; is_lea<=1'b0;
      state<=ST_EXEC;
     end else if (opcode==8'he9) begin
      // Near relative JMP: fetch rel16 and reload IP without a stack frame.
      is_near_jmp<=1'b1; is_near_call<=1'b0; is_near_ret<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'he8) begin
      // Near relative CALL: fetch rel16, push the post-instruction IP.
      is_near_call<=1'b1; is_near_ret<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'hc2) begin
      // Near RET imm16: pop IP, then add the immediate to SP. Consume the
      // immediate before the stack pop so ret_commit's queue flush is safe.
      is_near_call<=1'b0; is_near_ret<=1'b1; is_ret_imm<=1'b1;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'hc3) begin
      // Near RET: pop IP from SS:SP and flush prefetched fall-through bytes.
      is_near_call<=1'b0; is_near_ret<=1'b1; is_ret_imm<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      state<=ST_MEM_RLO;
    end else if (opcode>=8'h91 && opcode<=8'h97) begin
     // XCHG AX,r16. Opcode 90 is NOP and is handled separately.
     gpr[0]<=gpr[opcode[2:0]];
     gpr[opcode[2:0]]<=gpr[0];
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h98) begin
     // CBW: AX = sign-extended AL.
     gpr[0]<={{8{gpr[0][7]}},gpr[0][7:0]};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h99) begin
     // CWD: DX = sign-extended AX.
     gpr[2]<={16{gpr[0][15]}};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h9b) begin
     // WAIT suspends while TEST# is high and completes when it goes low.
     seg_override_valid<=1'b0;
     if (!test_n) begin
      state<=ST_OPCODE;
     end else state<=ST_WAIT;
    end else if (opcode==8'h9c) begin
     // PUSHF pushes the 16-bit FLAGS word through SS:SP.
     writeback_word<=flags;
     gpr[4]<=gpr[4]-16'd2;
      data_offset<=gpr[4]-16'd2;
     data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
     data_segment_status<=2'b01;
     is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
     memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_MEM_WLO;
    end else if (opcode==8'h9d) begin
     // POPF pops a word into FLAGS and advances SP.
      data_offset<=gpr[4];
     data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
     data_segment_status<=2'b01;
     is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
     memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0; is_segment_stack_pop<=1'b0;
     is_popf<=1'b1;
     seg_override_valid<=1'b0;
     state<=ST_MEM_RLO;
    end else if (opcode==8'h9e) begin
     // SAHF: FLAGS update is generated combinationally above.
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h9f) begin
     // LAHF: AH = FLAGS[7:0].
     gpr[0]<={flags[7:0],gpr[0][7:0]};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h27 || opcode==8'h2f) begin
     // DAA/DAS adjust AL; the adjusted value is generated combinationally.
     gpr[0]<={gpr[0][15:8],bcd_al};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h37) begin
     // AAA increments AH and clears the high nibble of AL when needed.
     gpr[0]<={gpr[0][15:8]+(bcd_ah_inc ? 8'd1 : 8'd0),bcd_al};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'h3f) begin
     // AAS decrements AH and clears the high nibble of AL when needed.
     gpr[0]<={gpr[0][15:8]-(bcd_ah_dec ? 8'd1 : 8'd0),bcd_al};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'hd6) begin
     // SALC: AL <- FFh when CF is set, otherwise 00h; flags are unchanged.
     gpr[0]<={gpr[0][15:8], flags[0] ? 8'hff : 8'h00};
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (opcode==8'hd7) begin
     // XLAT: AL <- DS:(BX+AL), honoring any pending segment override.
     is_xlat<=1'b1;
      data_offset<=gpr[3]+{8'h00,gpr[0][7:0]};
     data_address<={(seg_override_valid ? override_segment : ds),4'b0000}+{4'b0000,(gpr[3]+{8'h00,gpr[0][7:0]})};
     data_segment_status<=direct_segment_status;
     state<=ST_MEM_RLO;
    end else if (opcode==8'hc4 || opcode==8'hc5) begin
     // LES/C5: load a far pointer; the first word goes to the register and
     // the second word goes to ES (C4) or DS (C5).
     is_lds_les<=1'b1;
     lds_phase<=1'b0;
     is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
     memory_destination<=1'b0; is_segment_mov<=1'b0;
     state<=ST_MODRM;
    end else if (opcode==8'hf5 || opcode==8'hf8 || opcode==8'hf9 ||
                  opcode==8'hfa || opcode==8'hfb || opcode==8'hfc || opcode==8'hfd) begin
     // CLC/STC/CMC/CLI/STI/CLD/STD update FLAGS combinationally above.
     if (opcode==8'hfb) sti_delay<=1'b1;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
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
      is_loop_instruction<=(opcode==8'he0 || opcode==8'he1 || opcode==8'he2);
      state<=ST_JMP_DISP;
     end else if (opcode==8'hf4) begin
      halted<=1'b1;
      seg_override_valid<=1'b0;
      state<=ST_HALT;
     end else if (opcode==8'hd4 || opcode==8'hd5) begin
      // AAM (D4) and AAD (D5) adjust the result in AX using an imm8 divisor.
      is_aam_aad<=1'b1;
      aam_mode<=(opcode==8'hd4);
      state<=ST_IMM_LO;
     end else if (opcode==8'hea) begin
      // JMP far: load CS:IP from ptr16:16 and flush prefetch.
      is_far_jmp<=1'b1; is_far_call<=1'b0; is_far_ret<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'h9a) begin
      // CALL far: push CS then IP, then load CS:IP from ptr16:16.
      is_far_call<=1'b1; is_far_jmp<=1'b0; is_far_ret<=1'b0; far_call_phase<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'hcb) begin
      // RET far: pop IP then CS.
      is_far_ret<=1'b1; is_far_call<=1'b0; is_far_jmp<=1'b0;
      far_ret_phase<=1'b0; is_ret_imm<=1'b0;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      state<=ST_MEM_RLO;
     end else if (opcode==8'hca) begin
      // RET far imm16: fetch the immediate before popping IP/CS.
      is_far_ret<=1'b1; is_far_call<=1'b0; is_far_jmp<=1'b0;
      far_ret_phase<=1'b0; is_ret_imm<=1'b1;
      is_byte_op<=1'b0; is_mov<=1'b0; is_cmp<=1'b0;
      memory_destination<=1'b0; is_segment_mov<=1'b0; is_stack_pop<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'hcd) begin
      // INT imm8: vector is consumed in ST_IMM_LO before the push sequence.
      is_int_imm<=1'b1; is_int<=1'b0; is_iret<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_IMM_LO;
     end else if (opcode==8'hcc) begin
      // INT3 is a one-byte software interrupt using vector 3.
      is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
      seg_override_valid<=1'b0;
      int_vector<=8'h03;
      int_flags<=flags;
      int_ip<=ip;
      int_push_phase<=2'd0;
      data_offset<=16'h000c;
      data_address<={10'b0,8'h03,2'b00};
      data_segment_status<=2'b11;
      state<=ST_INT_GET_OFF_LO;
     end else if (opcode==8'hce) begin
      // INTO traps to vector 4 when OF is set; otherwise it is a NOP.
      if (flags[11]) begin
       is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
       seg_override_valid<=1'b0;
       int_vector<=8'h04;
       int_flags<=flags;
       int_ip<=ip;
       int_push_phase<=2'd0;
        data_offset<=16'h0010;
       data_address<={10'b0,8'h04,2'b00};
       data_segment_status<=2'b11;
       state<=ST_INT_GET_OFF_LO;
      end else begin
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (opcode==8'hcf) begin
      // IRET restores IP, CS and FLAGS from the stack in that order.
      is_iret<=1'b1; is_int<=1'b0; is_int_imm<=1'b0;
      iret_phase<=2'd0;
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      state<=ST_IRET_RLO;
     end else if ((opcode>=8'he4 && opcode<=8'he7) ||
                   (opcode>=8'hec && opcode<=8'hef)) begin
      // I/O transfers: E4/E5 IN AL/AX,imm8; E6/E7 OUT imm8,AL/AX;
      // EC/ED IN AL/AX,DX; EE/EF OUT DX,AL/AX. opcode[0] selects byte/word,
      // opcode[1] selects IN/OUT.
      is_io<=1'b1;
      io_is_in<=!opcode[1];
      io_is_byte<=!opcode[0];
      if (!opcode[1]) begin
       if (opcode>=8'hec) begin
       io_addr_reg<=gpr[2];
        state<=ST_IO_RLO;
       end else state<=ST_IMM_LO;
      end else begin
       io_data<= io_is_byte ? {8'h00,gpr[0][7:0]} : gpr[0];
       if (opcode>=8'hec) begin
       io_addr_reg<=gpr[2];
        state<=ST_IO_WLO;
       end else state<=ST_IMM_LO;
      end
     end else if (opcode>=8'hd8 && opcode<=8'hdf) begin
      // ESC is a coprocessor escape. This core has no coprocessor, so it
      // consumes ModR/M and performs a word read for a memory operand so an
      // external coprocessor can monitor the bus, without changing CPU state.
      is_esc<=1'b1;
      is_byte_op<=1'b0;
      state<=ST_MODRM;
     end else if ((opcode>=8'ha4 && opcode<=8'ha7) || (opcode>=8'haa && opcode<=8'haf)) begin
      is_string_op<=1'b1;
      rep_restart_ip<=ip-16'd1-prefix_len;
      str_is_byte<=!opcode[0];
      str_phase<=1'b0;
      case (opcode)
       8'ha4,8'ha5,8'ha6,8'ha7,8'hac,8'had: begin
        str_offset<=gpr[6];
        str_address<={(seg_override_valid ? override_segment : ds),4'b0000}+{4'b0000,gpr[6]};
        string_segment_status<=direct_segment_status;
       end
       8'haa,8'hab: begin
        str_offset<=gpr[7];
        str_address<={es,4'b0000}+{4'b0000,gpr[7]};
        str_data<=(!opcode[0]) ? {8'h00,gpr[0][7:0]} : gpr[0];
        string_segment_status<=2'b00;
       end
       default: begin
        str_offset<=gpr[7];
        str_address<={es,4'b0000}+{4'b0000,gpr[7]}; // SCAS
        string_segment_status<=2'b00;
       end
      endcase
      if (rep_active && (gpr[1]==16'd0)) begin
       is_string_op<=1'b0;
       rep_active<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end else begin
       if (rep_active) gpr[1]<=gpr[1]-16'd1;
       if (opcode==8'haa || opcode==8'hab) state<=ST_STR_WLO;
       else state<=ST_STR_RLO;
      end
     end else if (decoder_valid && decoder_uses_modrm) begin
      is_byte_op<=!decoder_width;
      is_segment_mov<=(opcode==8'h8c || opcode==8'h8e);
      is_mov<=(instruction_class==3'd1);
      is_cmp<=(decoded_alu_op==4'd10 || decoded_alu_op==4'd11);
      is_lea<=(instruction_class==3'd6);
      is_xchg<=(instruction_class==3'd7);
      alu_op<=decoded_alu_op;
      memory_destination<=1'b0;
      state<=ST_MODRM;
     end else begin
      illegal_opcode<=1'b1;
      state<=ST_TRAP;
     end
    end

    ST_IMM_LO: if (queue_pop) begin
     if (is_aam_aad) begin
      if (aam_aad_div0) begin
       // AAM with a zero divisor raises divide error through vector 0,
       // exactly like DIV/IDIV overflow; it is not an illegal opcode.
       int_vector<=8'h00;
       int_flags<=flags;
       int_ip<=ip+16'd1;
       int_push_phase<=2'd0;
        data_offset<=16'h0000;
       data_address<=20'h00000;
       data_segment_status<=2'b11;
       is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
       is_aam_aad<=1'b0;
       state<=ST_INT_GET_OFF_LO;
      end else begin
       gpr[0]<={aam_aad_ah,aam_aad_al};
       is_aam_aad<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_int_imm) begin
      int_vector<=queue_data;
      int_flags<=flags;
      int_ip<=ip+16'd1;
      int_push_phase<=2'd0;
      data_offset<={6'b0,queue_data,2'b00};
      data_address<={10'b0,queue_data,2'b00};
      data_segment_status<=2'b11;
      is_int<=1'b1;
      is_int_imm<=1'b0;
      state<=ST_INT_GET_OFF_LO;
     end else if (is_io) begin
      io_addr_reg<={8'h00,queue_data};
      if (io_is_in) state<=ST_IO_RLO;
      else state<=ST_IO_WLO;
     end else if (is_acc_imm) begin
      if (is_byte_op) begin
       src_value<={8'h00,queue_data};
       state<=ST_EXEC;
      end else begin
       imm_lo<=queue_data;
       state<=ST_IMM_HI;
      end
     end else if (is_byte_op) begin
      gpr[{1'b0,dest_index[1:0]}]<=write_reg_byte(gpr[{1'b0,dest_index[1:0]}],dest_index,queue_data);
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      imm_lo<=queue_data;
      state<=ST_IMM_HI;
     end
    end
    ST_IMM_HI: if (queue_pop) begin
     if (is_acc_imm) begin
      src_value<={queue_data,imm_lo};
      state<=ST_EXEC;
     end else if (is_near_jmp) begin
      ip<=ip+16'd1+{queue_data,imm_lo};
      fetch_ip<=ip+16'd1+{queue_data,imm_lo};
      is_near_jmp<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_near_call) begin
      call_target<=ip+16'd1+{queue_data,imm_lo};
      writeback_word<=ip+16'd1;
      gpr[4]<=gpr[4]-16'd2;
      data_offset<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
     data_segment_status<=2'b01;
      state<=ST_MEM_WLO;
     end else if (is_far_jmp || is_far_call) begin
      far_offset<={queue_data,imm_lo};
      state<=ST_FAR_SEG_LO;
     end else if (is_ret_imm) begin
      ret_imm<={queue_data,imm_lo};
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      state<=ST_MEM_RLO;
     end else begin
      gpr[dest_index]<={queue_data,imm_lo};
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end
    end

    ST_MODRM: if (queue_pop) begin
     modrm_latched<=queue_data;
     is_not<=1'b0;
     is_neg<=1'b0;
     is_muldiv<=1'b0;
     state<=ST_MODRM_DECODE;
    end
    ST_MODRM_DECODE: begin
     if (is_esc) begin
      if (mod==2'b11) begin
       is_esc<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end else if (mod==2'b01 || mod==2'b10 || direct_address) state<=ST_DISP_LO;
      else state<=ST_MEM_PREP;
     end else begin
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
    end else if (is_lea) begin
     if (mod==2'b11) begin
      illegal_opcode<=1'b1;
      state<=ST_TRAP;
     end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
      state<=ST_DISP_LO;
     end else begin
      state<=ST_LEA;
     end
    end else if (is_mov_imm) begin
     if (reg_field!=3'd0) begin
      illegal_opcode<=1'b1;
      state<=ST_TRAP;
     end else if (is_lds_les) begin
      if (mod==2'b11) begin
       illegal_opcode<=1'b1;
       state<=ST_TRAP;
      end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
       state<=ST_DISP_LO;
      end else begin
       state<=ST_MEM_PREP;
      end
     end else if (mod==2'b11) begin
      dest_index<=rm_field;
      state<=ST_MOV_IMM_LO;
     end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
      state<=ST_DISP_LO;
     end else begin
      state<=ST_MOV_IMM_LO;
     end
    end else if (opcode==8'hfe || opcode==8'hff) begin
     case (reg_field)
      3'd0,3'd1: begin
       alu_op<=(reg_field==3'd0) ? 4'd8 : 4'd9;
       is_cmp<=1'b0;
       if (mod==2'b11) begin
        dest_index<=rm_field;
        dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
        src_value<=16'h0000;
        memory_destination<=1'b0;
        state<=ST_EXEC;
       end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
        state<=ST_DISP_LO;
       end else begin
        state<=ST_MEM_PREP;
       end
      end
      3'd6: begin
       if (opcode==8'hfe) begin
        illegal_opcode<=1'b1; state<=ST_TRAP;
       end else begin
        is_push_rm<=1'b1;
        is_byte_op<=1'b0;
        if (mod==2'b11) begin
         // The original 8086 decrements SP before capturing it, so both
         // PUSH SP encodings (54h and FF /6 with r/m=SP) store SP-2.
         writeback_word<=(rm_field==3'd4) ? (gpr[4]-16'd2) : gpr[rm_field];
         gpr[4]<=gpr[4]-16'd2;
         data_offset<=gpr[4]-16'd2;
         data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
         data_segment_status<=2'b01;
         is_push_rm<=1'b0;
         state<=ST_MEM_WLO;
        end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
         state<=ST_DISP_LO;
        end else begin
         state<=ST_MEM_PREP;
        end
       end
      end
      3'd2: begin // CALL r/m16 near
       if (opcode==8'hfe) begin
        illegal_opcode<=1'b1; state<=ST_TRAP;
       end else begin
        is_ff_call<=1'b1; is_ff_jmp<=1'b0;
        is_ff_far_call<=1'b0; is_ff_far_jmp<=1'b0;
        if (mod==2'b11) begin
         call_target<=gpr[rm_field];
         writeback_word<=ip;
         gpr[4]<=gpr[4]-16'd2;
         data_offset<=gpr[4]-16'd2;
         data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
         data_segment_status<=2'b01;
         state<=ST_MEM_WLO;
        end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
         state<=ST_DISP_LO;
        end else begin
         state<=ST_MEM_PREP;
        end
       end
      end
      3'd4: begin // JMP r/m16 near
       if (opcode==8'hfe) begin
        illegal_opcode<=1'b1; state<=ST_TRAP;
       end else begin
        is_ff_call<=1'b0; is_ff_jmp<=1'b1;
        is_ff_far_call<=1'b0; is_ff_far_jmp<=1'b0;
        if (mod==2'b11) begin
         ip<=gpr[rm_field];
         fetch_ip<=gpr[rm_field];
         is_ff_jmp<=1'b0;
         seg_override_valid<=1'b0;
         state<=ST_OPCODE;
        end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
         state<=ST_DISP_LO;
        end else begin
         state<=ST_MEM_PREP;
        end
       end
      end
      3'd3: begin // CALL far m16:16
       if (opcode==8'hfe || mod==2'b11) begin
        illegal_opcode<=1'b1; state<=ST_TRAP;
       end else begin
        is_ff_call<=1'b0; is_ff_jmp<=1'b0;
        is_ff_far_call<=1'b1; is_ff_far_jmp<=1'b0;
        ff_far_phase<=1'b0;
        if (mod==2'b01 || mod==2'b10 || direct_address) state<=ST_DISP_LO;
        else state<=ST_MEM_PREP;
       end
      end
      3'd5: begin // JMP far m16:16
       if (opcode==8'hfe || mod==2'b11) begin
        illegal_opcode<=1'b1; state<=ST_TRAP;
       end else begin
        is_ff_call<=1'b0; is_ff_jmp<=1'b0;
        is_ff_far_call<=1'b0; is_ff_far_jmp<=1'b1;
        ff_far_phase<=1'b0;
        if (mod==2'b01 || mod==2'b10 || direct_address) state<=ST_DISP_LO;
        else state<=ST_MEM_PREP;
       end
      end
      default: begin illegal_opcode<=1'b1; state<=ST_TRAP; end
     endcase
    end else if (opcode==8'h8f) begin
     if (reg_field!=3'd0) begin
      illegal_opcode<=1'b1;
      state<=ST_TRAP;
     end else if (mod==2'b11) begin
      dest_index<=rm_field;
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      is_pop_rm<=1'b0;
      is_stack_pop<=1'b1;
      state<=ST_MEM_RLO;
     end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
      state<=ST_DISP_LO;
     end else begin
      memory_destination<=1'b1;
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      state<=ST_MEM_RLO;
     end
    end else if (opcode==8'hf6 || opcode==8'hf7) begin
     case (reg_field)
      3'd0: begin // TEST r/m, imm8/16
       is_imm_alu<=1'b1;
       alu_op<=4'd11;
       is_cmp<=1'b1;
       if (mod==2'b11) begin
        dest_index<=rm_field;
        dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
        memory_destination<=1'b0;
        state<=ST_ALU_IMM_LO;
       end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
        state<=ST_DISP_LO;
       end else begin
        state<=ST_ALU_IMM_LO;
       end
      end
      3'd2: begin // NOT
       is_not<=1'b1;
       alu_op<=4'd7;
       if (mod==2'b11) begin
        dest_index<=rm_field;
        dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
        src_value<=16'h0000;
        memory_destination<=1'b0;
        state<=ST_EXEC;
       end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
        state<=ST_DISP_LO;
       end else begin
        state<=ST_MEM_PREP;
       end
      end
      3'd3: begin // NEG
       is_neg<=1'b1;
       alu_op<=4'd2;
       if (mod==2'b11) begin
        dest_index<=rm_field;
        dest_value<=16'h0000;
        src_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
        memory_destination<=1'b0;
        state<=ST_EXEC;
       end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
        state<=ST_DISP_LO;
       end else begin
        state<=ST_MEM_PREP;
       end
      end
      3'd4,3'd5,3'd6,3'd7: begin // MUL/IMUL/DIV/IDIV
       is_muldiv<=1'b1;
       if (mod==2'b11) begin
        dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
        memory_destination<=1'b0;
        state<=ST_EXEC;
       end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
        state<=ST_DISP_LO;
       end else begin
        state<=ST_MEM_PREP;
       end
      end
      default: begin illegal_opcode<=1'b1; state<=ST_TRAP; end
     endcase
    end else if (is_shift) begin
     begin
      shift_op<=(reg_field==3'd6) ? 3'd4 : reg_field;
      if (mod==2'b11) begin
       dest_index<=rm_field;
       dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
       src_value<=16'h0000;
       memory_destination<=1'b0;
       state<=ST_EXEC;
      end else if (mod==2'b01 || mod==2'b10 || direct_address) begin
       state<=ST_DISP_LO;
      end else begin
       state<=ST_MEM_PREP;
      end
     end
     end else if (mod==2'b11) begin
      if (is_imm_alu) begin
       dest_index<=rm_field;
       dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
       memory_destination<=1'b0;
       state<=ST_ALU_IMM_LO;
      end else if (is_segment_mov) begin
       if (decoder_direction) begin
        dest_index<=reg_field;
        src_value<=gpr[rm_field];
        dest_value<=gpr[rm_field];
       end else begin
        dest_index<=rm_field;
        src_value<= (reg_field==0)?es:(reg_field==1)?cs:(reg_field==2)?ss:ds;
       end
      end else if (is_xchg) begin
       dest_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)} : gpr[reg_field];
       src_value<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)} : gpr[rm_field];
      end else if (decoder_direction) begin
       dest_index<=reg_field;
       dest_value<=decoder_width ? gpr[reg_field] : {8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)};
       src_value<=decoder_width ? gpr[rm_field] : {8'h00,read_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field)};
      end else begin
       dest_index<=rm_field;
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
    end

    ST_DISP_LO: if (queue_pop) begin
     disp_lo<=queue_data;
     if (is_esc) begin
      if (mod==2'b01) state<=ST_MEM_PREP;
      else state<=ST_DISP_HI;
     end else if (mod==2'b01) begin
      displacement<={{8{queue_data[7]}},queue_data};
      if (is_imm_alu) state<=ST_ALU_IMM_LO;
      else if (is_lea) state<=ST_LEA;
      else if (is_mov_imm) state<=ST_MOV_IMM_LO;
      else if (is_pop_rm) begin
       data_offset<=gpr[4];
       data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
       data_segment_status<=2'b01;
       state<=ST_MEM_RLO;
      end else state<=ST_MEM_PREP;
     end else state<=ST_DISP_HI;
    end
    ST_DISP_HI: if (queue_pop) begin
     displacement<={queue_data,disp_lo};
     if (is_esc) begin
      state<=ST_MEM_PREP;
     end else if (is_imm_alu) state<=ST_ALU_IMM_LO;
     else if (is_lea) state<=ST_LEA;
     else if (is_mov_imm) state<=ST_MOV_IMM_LO;
     else if (is_pop_rm) begin
      data_offset<=gpr[4];
      data_address<={ss,4'b0000}+{4'b0000,gpr[4]};
      data_segment_status<=2'b01;
      state<=ST_MEM_RLO;
     end else state<=ST_MEM_PREP;
    end

    ST_LEA: begin
     gpr[reg_field]<=ea_offset;
     is_lea<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end

    ST_MOV_IMM_LO: if (queue_pop) begin
     if (mod==2'b11) begin
      if (is_byte_op) begin
       gpr[{1'b0,dest_index[1:0]}]<=write_reg_byte(gpr[{1'b0,dest_index[1:0]}],dest_index,queue_data);
       is_mov_imm<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end else begin
       imm_lo<=queue_data;
       state<=ST_MOV_IMM_HI;
      end
     end else if (is_byte_op) begin
      writeback_word<={8'h00,queue_data};
       data_offset<=ea_offset;
      data_address<=ea_physical;
      data_segment_status<=ea_segment_status;
      state<=ST_MEM_WLO;
     end else begin
      imm_lo<=queue_data;
      state<=ST_MOV_IMM_HI;
     end
    end
    ST_MOV_IMM_HI: if (queue_pop) begin
     if (mod==2'b11) begin
      gpr[dest_index]<={queue_data,imm_lo};
      is_mov_imm<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      writeback_word<={queue_data,imm_lo};
       data_offset<=ea_offset;
      data_address<=ea_physical;
      data_segment_status<=ea_segment_status;
      state<=ST_MEM_WLO;
     end
    end

    ST_MOFFS_LO: if (queue_pop) begin
     imm_lo<=queue_data;
     state<=ST_MOFFS_HI;
    end
    ST_MOFFS_HI: if (queue_pop) begin
      data_offset<={queue_data,imm_lo};
     data_address<={(seg_override_valid ? override_segment : ds),4'b0000}+{4'b0000,{queue_data,imm_lo}};
     data_segment_status<=direct_segment_status;
     if (memory_destination) begin
      writeback_word<=is_byte_op ? {8'h00,gpr[0][7:0]} : gpr[0];
      state<=ST_MEM_WLO;
     end else begin
      state<=ST_MEM_RLO;
     end
    end

    ST_FAR_SEG_LO: if (queue_pop) begin
     imm_lo<=queue_data;
     state<=ST_FAR_SEG_HI;
    end
    ST_FAR_SEG_HI: if (queue_pop) begin
     far_segment<={queue_data,imm_lo};
     if (is_far_jmp) begin
      ip<=far_offset;
      fetch_ip<=far_offset;
      cs<={queue_data,imm_lo};
      is_far_jmp<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      writeback_word<=cs;
      gpr[4]<=gpr[4]-16'd2;
      data_offset<=gpr[4]-16'd2;
      data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      data_segment_status<=2'b01;
      far_call_phase<=1'b0;
      state<=ST_MEM_WLO;
     end
    end

    ST_IO_RLO: if (io_ready) begin
     if (io_is_byte) begin
      gpr[0]<=write_reg_byte(gpr[0],3'd0,io_rdata);
      is_io<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      io_low<=io_rdata;
      io_addr_reg<=io_addr_reg+16'd1;
      state<=ST_IO_RHI;
     end
    end
    ST_IO_RHI: if (io_ready) begin
     gpr[0]<={io_rdata,io_low};
     is_io<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end
    ST_IO_WLO: if (io_ready) begin
     if (io_is_byte) begin
      is_io<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      io_addr_reg<=io_addr_reg+16'd1;
      state<=ST_IO_WHI;
     end
    end
    ST_IO_WHI: if (io_ready) begin
     is_io<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end

    ST_INTA_T1: if (io_ready) state<=ST_INTA_T2;
    ST_INTA_T2: if (io_ready) begin
     int_vector<=intr_vector;
      data_offset<={6'b0,intr_vector,2'b00};
     data_address<={10'b0,intr_vector,2'b00};
     data_segment_status<=2'b11;
     state<=ST_INT_GET_OFF_LO;
    end

    ST_INT_GET_OFF_LO: if (mem_ready) begin
     int_offset[7:0]<=mem_rdata;
     data_offset<=data_offset+16'd1;
     data_address<=segment_step(data_address,data_offset,
                                data_offset+16'd1);
     state<=ST_INT_GET_OFF_HI;
    end
    ST_INT_GET_OFF_HI: if (mem_ready) begin
     int_offset[15:8]<=mem_rdata;
     data_offset<=data_offset+16'd1;
     data_address<=segment_step(data_address,data_offset,
                                data_offset+16'd1);
     state<=ST_INT_GET_SEG_LO;
    end
    ST_INT_GET_SEG_LO: if (mem_ready) begin
     int_segment[7:0]<=mem_rdata;
     data_offset<=data_offset+16'd1;
     data_address<=segment_step(data_address,data_offset,
                                data_offset+16'd1);
     state<=ST_INT_GET_SEG_HI;
    end
    ST_INT_GET_SEG_HI: if (mem_ready) begin
     int_segment[15:8]<=mem_rdata;
     writeback_word<=int_flags;
     gpr[4]<=gpr[4]-16'd2;
      data_offset<=gpr[4]-16'd2;
     data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
     data_segment_status<=2'b01;
     int_push_phase<=2'd0;
     state<=ST_INT_WLO;
    end
    ST_INT_WLO: if (mem_ready) begin
     data_offset<=data_offset+16'd1;
     data_address<=segment_step(data_address,data_offset,
                                data_offset+16'd1);
     state<=ST_INT_WHI;
    end
    ST_INT_WHI: if (mem_ready) begin
     case (int_push_phase)
      2'd0: begin
       writeback_word<=cs;
       gpr[4]<=gpr[4]-16'd2;
       data_offset<=gpr[4]-16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
       data_segment_status<=2'b01;
       int_push_phase<=2'd1;
       state<=ST_INT_WLO;
      end
      2'd1: begin
       writeback_word<=int_ip;
       gpr[4]<=gpr[4]-16'd2;
       data_offset<=gpr[4]-16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
       data_segment_status<=2'b01;
       int_push_phase<=2'd2;
       state<=ST_INT_WLO;
      end
      default: begin
       ip<=int_offset;
       fetch_ip<=int_offset;
       cs<=int_segment;
       is_int<=1'b0;
       int_push_phase<=2'd0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     endcase
    end

    ST_IRET_RLO: if (mem_ready) begin
     iret_low<=mem_rdata;
     data_offset<=data_offset+16'd1;
     data_address<=segment_step(data_address,data_offset,
                                data_offset+16'd1);
     state<=ST_IRET_RHI;
    end
    ST_IRET_RHI: if (mem_ready) begin
     case (iret_phase)
      2'd0: begin
       ip<={mem_rdata,iret_low};
       fetch_ip<={mem_rdata,iret_low};
       gpr[4]<=gpr[4]+16'd2;
       data_offset<=gpr[4]+16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]+16'd2)};
       data_segment_status<=2'b01;
       iret_phase<=2'd1;
       state<=ST_IRET_RLO;
      end
      2'd1: begin
       cs<={mem_rdata,iret_low};
       gpr[4]<=gpr[4]+16'd2;
       data_offset<=gpr[4]+16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]+16'd2)};
       data_segment_status<=2'b01;
       iret_phase<=2'd2;
       state<=ST_IRET_RLO;
      end
      default: begin
       gpr[4]<=gpr[4]+16'd2;
       is_iret<=1'b0;
       iret_phase<=2'd0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     endcase
    end

    ST_STR_RLO: if (mem_ready) begin
     if (str_is_byte) begin
      str_data<={8'h00,mem_rdata};
      if (opcode==8'ha4 || opcode==8'ha5) begin
       str_offset<=gpr[7];
       str_address<={es,4'b0000}+{4'b0000,gpr[7]};
       string_segment_status<=2'b00;
       state<=ST_STR_WLO;
      end else if (opcode==8'ha6 || opcode==8'ha7) begin
       if (str_phase==1'b0) begin
        str_src_data<={8'h00,mem_rdata};
        str_phase<=1'b1;
        str_offset<=gpr[7];
        str_address<={es,4'b0000}+{4'b0000,gpr[7]};
        string_segment_status<=2'b00;
        state<=ST_STR_RLO;
       end else begin
        str_data<={8'h00,mem_rdata};
        state<=ST_STR_FINAL;
       end
      end else begin
       state<=ST_STR_FINAL;
      end
     end else begin
      str_low<=mem_rdata;
      str_offset<=str_offset+16'd1;
      str_address<=segment_step(str_address,str_offset,
                                str_offset+16'd1);
      state<=ST_STR_RHI;
     end
    end
    ST_STR_RHI: if (mem_ready) begin
     str_data<={mem_rdata,str_low};
     if (opcode==8'ha4 || opcode==8'ha5) begin
      str_offset<=gpr[7];
      str_address<={es,4'b0000}+{4'b0000,gpr[7]};
      string_segment_status<=2'b00;
      state<=ST_STR_WLO;
     end else if (opcode==8'ha6 || opcode==8'ha7) begin
      if (str_phase==1'b0) begin
       str_src_data<={mem_rdata,str_low};
       str_phase<=1'b1;
       str_offset<=gpr[7];
       str_address<={es,4'b0000}+{4'b0000,gpr[7]};
       string_segment_status<=2'b00;
       state<=ST_STR_RLO;
      end else begin
       str_data<={mem_rdata,str_low};
       state<=ST_STR_FINAL;
      end
     end else begin
      state<=ST_STR_FINAL;
     end
    end
    ST_STR_WLO: if (mem_ready) begin
     if (str_is_byte) state<=ST_STR_FINAL;
     else begin
      str_offset<=str_offset+16'd1;
      str_address<=segment_step(str_address,str_offset,
                                str_offset+16'd1);
      state<=ST_STR_WHI;
     end
    end
    ST_STR_WHI: if (mem_ready) begin
     state<=ST_STR_FINAL;
    end
    ST_STR_FINAL: begin
     case (opcode)
      8'ha4,8'ha5,8'ha6,8'ha7: begin
       gpr[6]<=gpr[6]+str_delta;
       gpr[7]<=gpr[7]+str_delta;
      end
      8'haa,8'hab: gpr[7]<=gpr[7]+str_delta;             // STOS
      8'hac,8'had: gpr[6]<=gpr[6]+str_delta;             // LODS
      default: gpr[7]<=gpr[7]+str_delta;                 // SCAS
     endcase
     if (opcode==8'hac || opcode==8'had) begin
      if (str_is_byte) gpr[0]<={gpr[0][15:8],str_data[7:0]};
      else gpr[0]<=str_data;
     end
      if (rep_active && str_repeat &&
          (nmi_pending || (intr && flags[9] && !sti_delay && !interrupt_inhibit))) begin
       // Interrupts are sampled between REP iterations. The return address is
       // the REP prefix, so IRET re-fetches and resumes with the remaining CX.
       int_flags<=flags;
       int_ip<=rep_restart_ip;
       int_push_phase<=2'd0;
       is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
       is_string_op<=1'b0;
       rep_active<=1'b0;
       seg_override_valid<=1'b0;
       sti_delay<=1'b0;
       interrupt_inhibit<=1'b0;
       if (nmi_pending) begin
        int_vector<=8'h02;
         data_offset<=16'h0008;
        data_address<={10'b0,8'h02,2'b00};
        data_segment_status<=2'b11;
        nmi_pending<=1'b0;
        state<=ST_INT_GET_OFF_LO;
       end else begin
        state<=ST_INTA_T1;
       end
      end else if (rep_active && str_repeat) begin
      gpr[1]<=gpr[1]-16'd1;
      str_phase<=1'b0;
      case (opcode)
       8'ha4,8'ha5,8'ha6,8'ha7,8'hac,8'had: begin
        str_offset<=gpr[6]+str_delta;
        str_address<={(seg_override_valid ? override_segment : ds),4'b0000}+{4'b0000,(gpr[6]+str_delta)};
        string_segment_status<=direct_segment_status;
       end
       8'haa,8'hab,8'hae,8'haf: begin
        str_offset<=gpr[7]+str_delta;
        str_address<={es,4'b0000}+{4'b0000,(gpr[7]+str_delta)};
        string_segment_status<=2'b00;
       end
       default: ;
      endcase
      if (opcode==8'haa || opcode==8'hab) state<=ST_STR_WLO;
      else state<=ST_STR_RLO;
     end else begin
      is_string_op<=1'b0;
      rep_active<=1'b0;
      seg_override_valid<=1'b0;
       sti_delay<=1'b0;
       interrupt_inhibit<=1'b0;
      state<=ST_OPCODE;
     end
    end

    ST_ALU_IMM_LO: if (queue_pop) begin
     if (opcode==8'h81 || opcode==8'hf7) begin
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
     data_offset<=ea_offset;
     data_address<=ea_physical;
     data_segment_status<=ea_segment_status;
     if (is_mov && !decoder_direction) begin
      if (is_segment_mov)
       writeback_word<=(reg_field==0)?es:(reg_field==1)?cs:(reg_field==2)?ss:ds;
      else
       writeback_word<=is_byte_op ? {8'h00,read_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field)} : gpr[reg_field];
      state<=ST_MEM_WLO;
     end else state<=ST_MEM_RLO;
    end
    ST_MEM_RLO: if (mem_ready) begin
     if (is_xlat) begin
      gpr[0]<=write_reg_byte(gpr[0],3'd0,mem_rdata);
      is_xlat<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_moffs && is_byte_op) begin
      gpr[0]<=write_reg_byte(gpr[0],3'd0,mem_rdata);
      is_moffs<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_imm_alu && is_byte_op) begin
      dest_value<={8'h00,mem_rdata};
      memory_destination<=1'b1;
      state<=ST_EXEC;
     end else if (is_muldiv && is_byte_op) begin
      dest_value<={8'h00,mem_rdata};
      memory_destination<=1'b0;
      state<=ST_EXEC;
     end else if (is_byte_op) begin
      if (is_neg) begin
       dest_value<=16'h0000;
       src_value<={8'h00,mem_rdata};
       memory_destination<=1'b1;
      end else if (decoder_direction) begin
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
       data_offset<=data_offset+16'd1;
       data_address<=segment_step(data_address,data_offset,
                                  data_offset+16'd1);
      state<=ST_MEM_RHI;
     end
    end
    ST_MEM_RHI: if (mem_ready) begin
     if (is_esc) begin
      is_esc<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_near_ret) begin
      ip<={mem_rdata,mem_low};
      fetch_ip<={mem_rdata,mem_low};
      gpr[4]<=gpr[4]+16'd2+(is_ret_imm ? ret_imm : 16'd0);
      is_near_ret<=1'b0;
      is_ret_imm<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else if (is_far_ret) begin
      if (far_ret_phase==1'b0) begin
       far_offset<={mem_rdata,mem_low};
       gpr[4]<=gpr[4]+16'd2;
       data_offset<=gpr[4]+16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]+16'd2)};
       data_segment_status<=2'b01;
       far_ret_phase<=1'b1;
       state<=ST_MEM_RLO;
      end else begin
       far_segment<={mem_rdata,mem_low};
       ip<=far_offset;
       fetch_ip<=far_offset;
       cs<={mem_rdata,mem_low};
       gpr[4]<=gpr[4]+16'd2+(is_ret_imm ? ret_imm : 16'd0);
       is_far_ret<=1'b0;
       far_ret_phase<=1'b0;
       is_ret_imm<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_ff_call || is_ff_jmp) begin
      call_target<={mem_rdata,mem_low};
      if (is_ff_call) begin
       writeback_word<=ip;
       gpr[4]<=gpr[4]-16'd2;
       data_offset<=gpr[4]-16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
       data_segment_status<=2'b01;
       state<=ST_MEM_WLO;
      end else begin
       ip<=call_target;
       fetch_ip<=call_target;
       is_ff_jmp<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_ff_far_call || is_ff_far_jmp) begin
      if (ff_far_phase==1'b0) begin
       ff_target<={mem_rdata,mem_low};
       data_offset<=data_offset+16'd1;
       data_address<=segment_step(data_address,data_offset,
                                  data_offset+16'd1);
       ff_far_phase<=1'b1;
       state<=ST_MEM_RLO;
      end else begin
       ff_segment<={mem_rdata,mem_low};
       if (is_ff_far_jmp) begin
        ip<=ff_target;
        fetch_ip<=ff_target;
        cs<=ff_segment;
        is_ff_far_jmp<=1'b0;
        ff_far_phase<=1'b0;
        seg_override_valid<=1'b0;
        state<=ST_OPCODE;
       end else begin
        is_far_call<=1'b1; far_call_phase<=1'b0;
        far_offset<=ff_target; far_segment<=ff_segment;
        writeback_word<=cs;
        gpr[4]<=gpr[4]-16'd2;
        data_offset<=gpr[4]-16'd2;
        data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
        data_segment_status<=2'b01;
        is_ff_far_call<=1'b0;
        state<=ST_MEM_WLO;
       end
      end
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
    end else if (is_popf) begin
     // FLAGS update is generated combinationally from mem_rdata/mem_low.
     gpr[4]<=gpr[4]+16'd2;
     is_popf<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (is_push_rm) begin
     writeback_word<={mem_rdata,mem_low};
     gpr[4]<=gpr[4]-16'd2;
     data_offset<=gpr[4]-16'd2;
     data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
     data_segment_status<=2'b01;
     is_push_rm<=1'b0;
     state<=ST_MEM_WLO;
    end else if (is_pop_rm) begin
     writeback_word<={mem_rdata,mem_low};
     gpr[4]<=gpr[4]+16'd2;
     data_offset<=ea_offset;
     data_address<=ea_physical;
     data_segment_status<=ea_segment_status;
     is_pop_rm<=1'b0;
     state<=ST_MEM_WLO;
    end else if (is_moffs) begin
     gpr[0]<={mem_rdata,mem_low};
     is_moffs<=1'b0;
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
      end else if (is_lds_les) begin
       if (lds_phase==1'b0) begin
        gpr[reg_field]<={mem_rdata,mem_low};
        lds_phase<=1'b1;
        data_offset<=data_offset+16'd1;
        data_address<=segment_step(data_address,data_offset,
                                   data_offset+16'd1);
        state<=ST_MEM_RLO;
       end else begin
        if (opcode==8'hc4) es<={mem_rdata,mem_low};
        else ds<={mem_rdata,mem_low};
        is_lds_les<=1'b0;
        lds_phase<=1'b0;
        seg_override_valid<=1'b0;
        state<=ST_OPCODE;
       end
      end else if (is_muldiv) begin
       dest_value<={mem_rdata,mem_low};
       memory_destination<=1'b0;
       state<=ST_EXEC;
     end else begin
      if (is_neg) begin
       dest_value<=16'h0000;
       src_value<={mem_rdata,mem_low};
       memory_destination<=1'b1;
      end else if (is_imm_alu) begin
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
     is_acc_imm<=1'b0;
     is_not<=1'b0;
     is_neg<=1'b0;
     is_shift<=1'b0;
     is_muldiv<=1'b0;
     if (is_xchg) begin
      if (memory_destination) begin
       if (is_byte_op) begin
        writeback_word<={8'h00,src_value[7:0]};
        gpr[{1'b0,reg_field[1:0]}]<=write_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field,dest_value[7:0]);
       end else begin
        writeback_word<=src_value;
        gpr[reg_field]<=dest_value;
       end
        if (!is_byte_op) begin
         data_offset<=data_offset-16'd1;
         data_address<=segment_step(data_address,data_offset,
                                    data_offset-16'd1);
        end
       state<=ST_MEM_WLO;
      end else begin
       if (is_byte_op) begin
        gpr[{1'b0,reg_field[1:0]}]<=write_reg_byte(gpr[{1'b0,reg_field[1:0]}],reg_field,src_value[7:0]);
        gpr[{1'b0,rm_field[1:0]}]<=write_reg_byte(gpr[{1'b0,rm_field[1:0]}],rm_field,dest_value[7:0]);
       end else begin
        gpr[reg_field]<=src_value;
        gpr[rm_field]<=dest_value;
       end
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_shift) begin
      if (memory_destination) begin
       writeback_word<=is_byte_op ? {8'h00,shift8_result} : shift16_result;
       if (!is_byte_op) begin
        data_offset<=data_offset-16'd1;
        data_address<=segment_step(data_address,data_offset,
                                   data_offset-16'd1);
       end
       state<=ST_MEM_WLO;
      end else begin
       if (is_byte_op) gpr[{1'b0,dest_index[1:0]}]<=write_reg_byte(gpr[{1'b0,dest_index[1:0]}],dest_index,shift8_result);
       else gpr[dest_index]<=shift16_result;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_muldiv) begin
      if (div_error) begin
      is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
      seg_override_valid<=1'b0;
      int_vector<=8'h00;
      int_flags<=flags;
      int_ip<=ip;
      int_push_phase<=2'd0;
      data_offset<=16'h0000;
      data_address<=20'h00000;
      data_segment_status<=2'b11;
      state<=ST_INT_GET_OFF_LO;
      end else if (reg_field==3'd4 || reg_field==3'd5) begin
       if (is_byte_op) begin
        gpr[0]<=mul_product[15:0];
       end else begin
        gpr[0]<=mul_product[15:0];
        gpr[2]<=mul_product[31:16];
       end
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end else begin
       if (is_byte_op) gpr[0]<={div_remainder[7:0],div_quotient[7:0]};
       else begin
        gpr[0]<=div_quotient[15:0];
        gpr[2]<=div_remainder[15:0];
       end
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else if (is_segment_mov) begin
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
      interrupt_inhibit<=(decoder_direction && reg_field[1:0]==2'd2);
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
       if (!is_byte_op) begin
        data_offset<=data_offset-16'd1;
        data_address<=segment_step(data_address,data_offset,
                                   data_offset-16'd1);
       end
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
      is_mov_imm<=1'b0;
      is_moffs<=1'b0;
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end else begin
      data_offset<=data_offset+16'd1;
      data_address<=segment_step(data_address,data_offset,
                                 data_offset+16'd1);
      state<=ST_MEM_WHI;
     end
    end
    ST_MEM_WHI: if (mem_ready) begin
     if (is_far_call) begin
      if (far_call_phase==1'b0) begin
       writeback_word<=ip;
       gpr[4]<=gpr[4]-16'd2;
       data_offset<=gpr[4]-16'd2;
       data_address<={ss,4'b0000}+{4'b0000,(gpr[4]-16'd2)};
      data_segment_status<=2'b01;
       far_call_phase<=1'b1;
       state<=ST_MEM_WLO;
      end else begin
       ip<=far_offset;
       fetch_ip<=far_offset;
       cs<=far_segment;
       is_far_call<=1'b0;
       far_call_phase<=1'b0;
       seg_override_valid<=1'b0;
       state<=ST_OPCODE;
      end
     end else begin
      is_imm_alu<=1'b0;
      is_mov_imm<=1'b0;
      is_moffs<=1'b0;
      if (is_near_call || is_ff_call) begin
       ip<=call_target;
       fetch_ip<=call_target;
       is_near_call<=1'b0;
       is_ff_call<=1'b0;
      end
      seg_override_valid<=1'b0;
      state<=ST_OPCODE;
     end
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
    ST_WAIT: if (!test_n) begin
     seg_override_valid<=1'b0;
     state<=ST_OPCODE;
    end else if (nmi_pending || (intr && flags[9])) begin
     // A suspended WAIT can be interrupted. The return address points back
     // at WAIT so IRET re-fetches and re-checks TEST#.
     ip<=ip-16'd1;
     fetch_ip<=ip-16'd1;
     int_flags<=flags;
     int_ip<=ip-16'd1;
     int_push_phase<=2'd0;
     is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
     if (nmi_pending) begin
      int_vector<=8'h02;
      data_offset<=16'h0008;
      data_address<={10'b0,8'h02,2'b00};
      data_segment_status<=2'b11;
      nmi_pending<=1'b0;
      state<=ST_INT_GET_OFF_LO;
     end else state<=ST_INTA_T1;
    end else state<=ST_WAIT;
    ST_HALT: if (nmi_pending || (intr && flags[9])) begin
     halted<=1'b0;
     int_flags<=flags;
     int_ip<=ip;
     int_push_phase<=2'd0;
     is_int<=1'b1; is_int_imm<=1'b0; is_iret<=1'b0;
      if (nmi_pending) begin
       int_vector<=8'h02;
       data_offset<=16'h0008;
       data_address<={10'b0,8'h02,2'b00};
       data_segment_status<=2'b11;
       nmi_pending<=1'b0;
       state<=ST_INT_GET_OFF_LO;
      end else begin
       state<=ST_INTA_T1;
      end
    end else state<=ST_HALT;
    ST_TRAP: state<=ST_TRAP;
    default: begin
     illegal_opcode<=1'b1;
     state<=ST_TRAP;
    end
   endcase
  end
 end
endmodule
