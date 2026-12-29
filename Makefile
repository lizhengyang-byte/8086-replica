IVERILOG ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator
BUILD := build
RTL := rtl/eu/alu16.sv rtl/eu/register_file_8086.sv rtl/eu/flags_register.sv \
       rtl/biu/segmented_address.sv rtl/biu/prefetch_queue.sv

.PHONY: all test test-alu test-address test-queue test-regfile test-flags lint clean
all: test
$(BUILD):
	mkdir -p $(BUILD)
test: test-alu test-address test-queue test-regfile test-flags

test-alu: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_alu16 -o $(BUILD)/tb_alu16 $(RTL) tb/tb_alu16.sv
	$(VVP) $(BUILD)/tb_alu16

test-address: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_segmented_address -o $(BUILD)/tb_address $(RTL) tb/tb_segmented_address.sv
	$(VVP) $(BUILD)/tb_address

test-queue: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_prefetch_queue -o $(BUILD)/tb_queue $(RTL) tb/tb_prefetch_queue.sv
	$(VVP) $(BUILD)/tb_queue

test-regfile: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_register_file_8086 -o $(BUILD)/tb_regfile $(RTL) tb/tb_register_file_8086.sv
	$(VVP) $(BUILD)/tb_regfile

test-flags: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_flags_register -o $(BUILD)/tb_flags $(RTL) tb/tb_flags_register.sv
	$(VVP) $(BUILD)/tb_flags

lint:
	$(VERILATOR) --lint-only --Wall -Wno-fatal $(RTL)

clean:
	rm -rf $(BUILD)
