module tb_flags_register;
    logic clk=0, reset_n=0, we;
    logic [11:0] wd,wm;
    logic [15:0] flags;
    always #5 clk=~clk;
    flags_register dut(.clk(clk),.reset_n(reset_n),.write_enable(we),
                       .write_data(wd),.write_mask(wm),.flags(flags));
    initial begin
        we=0; wd=0; wm=0;
        repeat(2) @(posedge clk); reset_n=1;
        @(negedge clk); #1;
        if (flags!==16'hf002) $fatal(1,"8086 FLAGS reset value: %h",flags);
        @(negedge clk); we=1; wd=12'hfd5; wm=12'hfff;
        @(negedge clk); we=0; #1;
        if (flags!==16'hffd7) $fatal(1,"FLAGS writable mask/reserved bits: %h",flags);
        @(negedge clk); we=1; wd=0; wm=12'h001;
        @(negedge clk); we=0; #1;
        if (flags[0]!==1'b0 || flags[1]!==1'b1 || flags[15:12]!==4'hf)
            $fatal(1,"FLAGS masked update failed: %h",flags);
        $display("PASS: tb_flags_register"); $finish;
    end
endmodule
