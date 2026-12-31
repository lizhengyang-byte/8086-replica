IVERILOG ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator
BUILD := build
RTL := rtl/eu/alu8.sv rtl/eu/alu16.sv rtl/eu/shift_rotate.sv rtl/eu/register_file_8086.sv rtl/eu/flags_register.sv \
       rtl/eu/eu_execution_unit.sv rtl/biu/segmented_address.sv \
       rtl/biu/prefetch_queue.sv rtl/biu/prefetch_queue_6.sv rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/biu_instruction_frontend_8086.sv rtl/biu/biu_bus_arbiter_8086.sv rtl/biu/biu_m7_subsystem_8086.sv rtl/biu/biu_m7_pin_adapter_8086.sv rtl/biu/biu_m7_physical_8086.sv rtl/biu/biu_m7_legacy_data_bridge_8086.sv rtl/biu/biu_bus_controller.sv rtl/biu/pin_bus_8086.sv \
       rtl/biu/inta_cycle_8086.sv rtl/biu/biu_bus_interface_8086.sv \
       rtl/decode/modrm_decoder.sv rtl/decode/effective_address_8086.sv \
       rtl/decode/instruction_decoder_8086.sv rtl/cpu8086_m4.sv rtl/cpu8086_m5.sv \
       rtl/cpu8086_pin.sv rtl/cpu8086_m7_pin.sv

.PHONY: all test test-alu8 test-alu test-address test-queue test-regfile test-flags \
        test-modrm test-ea test-decoder test-biu test-eu test-m4 test-m5 test-differential \
        test-pin-bus test-inta test-pin test-m6-bus test-reset test-random test-opcode-audit test-prefetch-scheduler test-prefetch-queue-6 test-prefetch-path test-instruction-frontend test-biu-arbiter test-m7-subsystem test-m7-pin-adapter test-m7-physical test-m7-core-integration test-m7-data-bridge test-m7-cpu-pin test-m7-inta lint clean

all: test

$(BUILD):
	mkdir -p $(BUILD)

test: test-prefetch-scheduler test-prefetch-queue-6 test-prefetch-path test-instruction-frontend test-biu-arbiter test-m7-subsystem test-m7-pin-adapter test-m7-physical test-m7-core-integration test-m7-data-bridge test-m7-cpu-pin test-m7-inta test-alu8 test-alu test-address test-queue test-regfile test-flags test-modrm test-ea test-decoder test-biu test-eu test-m4 test-m5 test-pin-bus test-inta test-pin test-m6-bus test-reset test-differential test-random test-opcode-audit

test-alu8: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_alu8 -o $(BUILD)/tb_alu8 $(RTL) tb/tb_alu8.sv
	$(VVP) $(BUILD)/tb_alu8

test-alu: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_alu16 -o $(BUILD)/tb_alu16 $(RTL) tb/tb_alu16.sv
	$(VVP) $(BUILD)/tb_alu16

test-address: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_segmented_address -o $(BUILD)/tb_address $(RTL) tb/tb_segmented_address.sv
	$(VVP) $(BUILD)/tb_address

test-m7-physical: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_m7_physical_8086 -o $(BUILD)/tb_m7_physical rtl/biu/prefetch_queue_6.sv rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/biu_instruction_frontend_8086.sv rtl/biu/biu_bus_arbiter_8086.sv rtl/biu/biu_m7_subsystem_8086.sv rtl/biu/pin_bus_8086.sv rtl/biu/biu_m7_pin_adapter_8086.sv rtl/biu/biu_m7_physical_8086.sv tb/tb_biu_m7_physical_8086.sv
	$(VVP) $(BUILD)/tb_m7_physical

test-m7-core-integration: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_m7_external_queue -o $(BUILD)/tb_m7_core $(RTL) tb/tb_cpu8086_m7_external_queue.sv
	$(VVP) $(BUILD)/tb_m7_core




test-m7-inta: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_m7_inta -o $(BUILD)/tb_m7_inta $(RTL) tb/tb_cpu8086_m7_inta.sv
	$(VVP) $(BUILD)/tb_m7_inta

test-m7-cpu-pin: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_m7_pin -o $(BUILD)/tb_m7_cpu_pin $(RTL) tb/tb_cpu8086_m7_pin.sv
	$(VVP) $(BUILD)/tb_m7_cpu_pin

test-m7-data-bridge: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_m7_legacy_data_bridge_8086 -o $(BUILD)/tb_m7_data_bridge rtl/biu/biu_m7_legacy_data_bridge_8086.sv tb/tb_biu_m7_legacy_data_bridge_8086.sv
	$(VVP) $(BUILD)/tb_m7_data_bridge

test-m7-pin-adapter: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_m7_pin_adapter_8086 -o $(BUILD)/tb_m7_pin_adapter rtl/biu/pin_bus_8086.sv rtl/biu/biu_m7_pin_adapter_8086.sv tb/tb_biu_m7_pin_adapter_8086.sv
	$(VVP) $(BUILD)/tb_m7_pin_adapter

test-m7-subsystem: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_m7_subsystem_8086 -o $(BUILD)/tb_m7_subsystem rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/prefetch_queue_6.sv rtl/biu/biu_instruction_frontend_8086.sv rtl/biu/biu_bus_arbiter_8086.sv rtl/biu/biu_m7_subsystem_8086.sv tb/tb_biu_m7_subsystem_8086.sv
	$(VVP) $(BUILD)/tb_m7_subsystem

test-biu-arbiter: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_bus_arbiter_8086 -o $(BUILD)/tb_biu_bus_arbiter rtl/biu/biu_bus_arbiter_8086.sv tb/tb_biu_bus_arbiter_8086.sv
	$(VVP) $(BUILD)/tb_biu_bus_arbiter

test-instruction-frontend: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_instruction_frontend_8086 -o $(BUILD)/tb_instruction_frontend rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/prefetch_queue_6.sv rtl/biu/biu_instruction_frontend_8086.sv tb/tb_biu_instruction_frontend_8086.sv
	$(VVP) $(BUILD)/tb_instruction_frontend

test-prefetch-path: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_prefetch_path_8086 -o $(BUILD)/tb_prefetch_path rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/prefetch_queue_6.sv tb/tb_biu_prefetch_path_8086.sv
	$(VVP) $(BUILD)/tb_prefetch_path

test-prefetch-queue-6: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_prefetch_queue_6 -o $(BUILD)/tb_prefetch_queue_6 rtl/biu/prefetch_queue_6.sv tb/tb_prefetch_queue_6.sv
	$(VVP) $(BUILD)/tb_prefetch_queue_6

test-prefetch-scheduler: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_prefetch_scheduler_8086 -o $(BUILD)/tb_prefetch_scheduler rtl/biu/biu_prefetch_scheduler_8086.sv tb/tb_biu_prefetch_scheduler_8086.sv
	$(VVP) $(BUILD)/tb_prefetch_scheduler

test-queue: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_prefetch_queue -o $(BUILD)/tb_queue $(RTL) tb/tb_prefetch_queue.sv
	$(VVP) $(BUILD)/tb_queue

test-regfile: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_register_file_8086 -o $(BUILD)/tb_regfile $(RTL) tb/tb_register_file_8086.sv
	$(VVP) $(BUILD)/tb_regfile

test-flags: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_flags_register -o $(BUILD)/tb_flags $(RTL) tb/tb_flags_register.sv
	$(VVP) $(BUILD)/tb_flags

test-modrm: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_modrm_decoder -o $(BUILD)/tb_modrm $(RTL) tb/tb_modrm_decoder.sv
	$(VVP) $(BUILD)/tb_modrm

test-ea: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_effective_address_8086 -o $(BUILD)/tb_ea $(RTL) tb/tb_effective_address.sv
	$(VVP) $(BUILD)/tb_ea

test-decoder: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_instruction_decoder -o $(BUILD)/tb_decoder $(RTL) tb/tb_instruction_decoder.sv
	$(VVP) $(BUILD)/tb_decoder

test-biu: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_bus_controller -o $(BUILD)/tb_biu $(RTL) tb/tb_biu_bus_controller.sv
	$(VVP) $(BUILD)/tb_biu

test-eu: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_eu_execution_unit -o $(BUILD)/tb_eu $(RTL) tb/tb_eu_execution_unit.sv
	$(VVP) $(BUILD)/tb_eu

test-m4: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_m4 -o $(BUILD)/tb_m4 $(RTL) tb/tb_cpu8086_m4.sv
	$(VVP) $(BUILD)/tb_m4

test-m5: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_m5 -o $(BUILD)/tb_m5 $(RTL) tb/tb_cpu8086_m5.sv
	$(VVP) $(BUILD)/tb_m5

test-pin-bus: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_pin_bus_8086 -o $(BUILD)/tb_pin_bus rtl/biu/pin_bus_8086.sv tb/tb_pin_bus_8086.sv
	$(VVP) $(BUILD)/tb_pin_bus

test-inta: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_inta_cycle_8086 -o $(BUILD)/tb_inta rtl/biu/inta_cycle_8086.sv tb/tb_inta_cycle_8086.sv
	$(VVP) $(BUILD)/tb_inta

test-pin: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_pin -o $(BUILD)/tb_pin $(RTL) tb/tb_cpu8086_pin.sv
	$(VVP) $(BUILD)/tb_pin

test-m6-bus: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_biu_bus_interface_8086 -o $(BUILD)/tb_m6_bus $(RTL) tb/tb_biu_bus_interface_8086.sv
	$(VVP) $(BUILD)/tb_m6_bus


test-reset: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_cpu8086_reset -o $(BUILD)/tb_reset $(RTL) tb/tb_cpu8086_reset.sv
	$(VVP) $(BUILD)/tb_reset

test-differential: test-m5
	python3 tests/reference_model.py

test-random:
	python3 tests/random_differential.py 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20

test-opcode-audit:
	python3 tests/opcode_audit.py

# Only intentional unused intermediate bits and explicitly open output pins are suppressed.
lint:
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module prefetch_queue_6 rtl/biu/prefetch_queue_6.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_m7_legacy_data_bridge_8086 rtl/biu/biu_m7_legacy_data_bridge_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_m7_physical_8086 rtl/biu/prefetch_queue_6.sv rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/biu_instruction_frontend_8086.sv rtl/biu/biu_bus_arbiter_8086.sv rtl/biu/biu_m7_subsystem_8086.sv rtl/biu/pin_bus_8086.sv rtl/biu/biu_m7_pin_adapter_8086.sv rtl/biu/biu_m7_physical_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_m7_pin_adapter_8086 rtl/biu/pin_bus_8086.sv rtl/biu/biu_m7_pin_adapter_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_m7_subsystem_8086 rtl/biu/prefetch_queue_6.sv rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/biu_instruction_frontend_8086.sv rtl/biu/biu_bus_arbiter_8086.sv rtl/biu/biu_m7_subsystem_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_bus_arbiter_8086 rtl/biu/biu_bus_arbiter_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_instruction_frontend_8086 rtl/biu/prefetch_queue_6.sv rtl/biu/biu_prefetch_scheduler_8086.sv rtl/biu/biu_instruction_frontend_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_prefetch_scheduler_8086 rtl/biu/biu_prefetch_scheduler_8086.sv
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module cpu8086_m5 $(RTL)
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module cpu8086_m4 $(RTL)
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module cpu8086_pin $(RTL)
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module cpu8086_m7_pin $(RTL)
	$(VERILATOR) --lint-only --Wall -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY --top-module biu_bus_interface_8086 $(RTL)

clean:
	rm -rf $(BUILD)
