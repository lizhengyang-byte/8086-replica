module tb_segmented_address;
 logic [15:0] segment,offset; logic [19:0] physical_address;
 segmented_address dut(.*);
 initial begin
  segment=16'h1000;offset=16'h0100;#1;if(physical_address!==20'h10100)$fatal(1,"case 1");
  segment=16'hffff;offset=16'hffff;#1;if(physical_address!==20'h0ffef)$fatal(1,"wrap");
  segment=0;offset=16'hffff;#1;if(physical_address!==20'h0ffff)$fatal(1,"case 3");
  $display("PASS: tb_segmented_address");$finish;
 end
endmodule
