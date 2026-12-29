module tb_register_file_8086;
    logic clk=0, reset_n=0;
    logic [2:0] ra,rb,wa,ba;
    logic [15:0] qa,qb,wd;
    logic we,wh,wl;
    logic [7:0] bq;
    logic [1:0] sa,swa;
    logic [15:0] sq,swd;
    logic swe;
    always #5 clk=~clk;

    register_file_8086 dut(
        .clk(clk),.reset_n(reset_n),
        .read_addr_a(ra),.read_addr_b(rb),.read_data_a(qa),.read_data_b(qb),
        .write_enable(we),.write_addr(wa),.write_data(wd),
        .write_high_byte(wh),.write_low_byte(wl),
        .byte_read_addr(ba),.byte_read_data(bq),
        .segment_read_addr(sa),.segment_read_data(sq),
        .segment_write_enable(swe),.segment_write_addr(swa),
        .segment_write_data(swd)
    );

    initial begin
        ra=0; rb=3; wa=0; ba=0; wd=0; we=0; wh=0; wl=0;
        sa=0; swa=0; swd=0; swe=0;
        repeat(2) @(posedge clk); reset_n=1;
        @(negedge clk); we=1; wa=0; wd=16'h1234; wh=1; wl=1;
        @(negedge clk); we=0; ba=0; #1;
        if (qa!==16'h1234 || bq!==8'h34) $fatal(1,"AX/AL write failed");
        ba=4; #1; if (bq!==8'h12) $fatal(1,"AH alias failed");
        @(negedge clk); we=1; wd=16'h00aa; wh=0; wl=1;
        @(negedge clk); we=0; ba=0; #1;
        if (qa!==16'h12aa || bq!==8'haa) $fatal(1,"byte lane preservation failed");
        @(negedge clk); swe=1; swa=1; swd=16'hf000;
        @(negedge clk); swe=0; sa=1; #1;
        if (sq!==16'hf000) $fatal(1,"segment register write failed");
        $display("PASS: tb_register_file_8086"); $finish;
    end
endmodule
