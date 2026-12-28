#
# Build the PC for the Digilent Nexys A7 with free tools: Yosys, nextpnr-himbaechel and
# Project X-Ray. scripts/build_vivado.sh does the same with Vivado.
#
#   make tools        install the tools, once (see scripts/install_yosys_nextpnr.sh)
#   make              build for the A7-100T, in about 3 minutes
#   make program      load the build into the board, over USB
#   make clean        delete the build. The tools and the ROMs stay
#
# Settings go after make, for example "make BOARD=50t":
#
#   BOARD=100t        100t or 50t
#   SEED=8            another number gives another placement, faster or slower
#   FPGA_TOOLS=DIR    where "make tools" put the tools
#
# The result is build/yosys-100t/nexys_a7_top.bit, or yosys-50t. The ROMs are downloaded
# first if they are missing. The board forgets the design when it is switched off.
#
# Timing: nextpnr gets the 8088 core to about 80 MHz of its 100, and the build ends with
# a warning. Of the seeds 1 to 9, 8 was the best (84 MHz) when this was written. nextpnr
# assumes the slowest chip, so the board may well work, but it is not certain. Do not slow
# core_clock down to 50 MHz to get rid of the warning: the 8088 is then too slow for the
# BIOS, which stops with an error at its timer test.
#

BOARD       ?= 100t
SEED        ?= 8
FPGA_TOOLS  ?= $(HOME)/.local/share/pcxt-fpga

ifeq ($(filter $(BOARD),100t 50t),)
$(error BOARD must be 100t or 50t)
endif

PART    := xc7a$(BOARD)csg324-1
TOP     := nexys_a7_top
OUT     := build/yosys-$(BOARD)
KF      := rtl/KFPC-XT/HDL

YOSYS   := $(FPGA_TOOLS)/oss-cad-suite/bin/yosys
LOADER  := $(FPGA_TOOLS)/oss-cad-suite/bin/openFPGALoader
NEXTPNR := $(FPGA_TOOLS)/bin/nextpnr-himbaechel
PYTHON  := $(FPGA_TOOLS)/venv/bin/python
XRAY    := $(FPGA_TOOLS)/prjxray
XRAY_DB := $(FPGA_TOOLS)/prjxray-db/artix7

# The files that nexys_a7_top.sv uses by default
ROMS := $(addprefix roms/,$(addsuffix .mem,5700019.u29 5700027.u30 5700035.u31 \
            5700043.u32 5700051.u33 5788005.mda.u33))

# The same files as scripts/build_nexys_a7.tcl, without the example instances of the
# vendored cores
SOURCES := $(filter-out %_inst.sv,\
    $(wildcard boards/*.sv boards/*.v rtl/misc/*.sv rtl/misc/*.v) \
    rtl/8088/wrappers/i8088.sv \
    $(addprefix rtl/8088/,mcl86_biu_max.sv mcl86_eu_core.sv mcl86_ucode.sv mcl86_adder.sv) \
    $(KF)/KF8288/HDL/KF8288.sv \
    $(KF)/KFPS2KB/HDL/KFPS2KB_Shift_Register.sv \
    $(wildcard $(KF)/KF8253/HDL/*.sv $(KF)/KF8255/HDL/*.sv))

# These two are built from a copy, because Yosys needs their functions to be automatic
PATCHED := KF8259 KF8237
PATCHED_FILES := $(wildcard $(PATCHED:%=$(KF)/%/HDL/*.sv*))
PATCHED_SOURCES := $(foreach core,$(PATCHED),\
    $(patsubst $(KF)/$(core)/HDL/%,kf/$(core)/%,$(wildcard $(KF)/$(core)/HDL/*.sv)))

.PHONY: all tools program clean FORCE
.DELETE_ON_ERROR:

all: $(OUT)/$(TOP).bit
	@python3 scripts/check_timing.py $(OUT)/timing.json
	@echo "Built $<"

tools:
	FPGA_TOOLS="$(FPGA_TOOLS)" bash scripts/install_yosys_nextpnr.sh

program:
	@test -f $(OUT)/$(TOP).bit || { echo "$(OUT)/$(TOP).bit does not exist: run make first" >&2; exit 1; }
	$(LOADER) -b nexys_a7_$(BOARD:t=) $(OUT)/$(TOP).bit

clean:
	rm -rf build/yosys-*

$(YOSYS) $(NEXTPNR) $(PYTHON):
	@echo "$@ is missing: run make tools first" >&2; exit 1

# One run of the scripts makes all of them
$(ROMS) &:
	bash scripts/download_roms.sh
	bash scripts/rom_to_mem.sh

# Synthesis. Yosys looks for the .mem files in the directory it runs in.
# abc9.W tells ABC that a wire costs 500 ps instead of 300, which is closer to what
# nextpnr finds.
$(OUT)/$(TOP).json: $(SOURCES) $(PATCHED_FILES) $(ROMS) rtl/8088/mcl86_ucode.mem \
                    scripts/yosys_mmcm.sv Makefile | $(YOSYS)
	rm -rf $(OUT)/kf
	mkdir -p $(OUT)/kf
	for core in $(PATCHED); do cp -r $(KF)/$$core/HDL $(OUT)/kf/$$core; done
	sed -i 's/function logic/function automatic logic/' $(PATCHED:%=$(OUT)/kf/%/*.svh)
	cp $(ROMS) rtl/8088/mcl86_ucode.mem $(OUT)/
	cd $(OUT) && $(YOSYS) -q -l yosys.log -p "\
	    read_slang -Wno-duplicate-definition --top $(TOP) \
	        $(PATCHED:%=-I kf/%) -I $(CURDIR)/$(KF)/KF8253/HDL -I $(CURDIR)/$(KF)/KF8255/HDL \
	        $(CURDIR)/scripts/yosys_mmcm.sv $(addprefix $(CURDIR)/,$(SOURCES)) \
	        $(PATCHED_SOURCES); \
	    scratchpad -set synth_xilinx.abc9.W 500; \
	    synth_xilinx -family xc7 -flatten -abc9 -top $(TOP); \
	    check -assert; \
	    write_json $(TOP).json"

# Constraints. nextpnr reads only simple ones, so this keeps the pins of nexys_a7.xdc and
# writes the clocks again. nextpnr's name for PULLUP true is PULLTYPE PULLUP.
$(OUT)/$(TOP).xdc: boards/nexys_a7.xdc Makefile
	mkdir -p $(OUT)
	sed -nE -e 's/[[:space:]]*#.*//; s/;[[:space:]]*$$//; s/PULLUP true/PULLTYPE PULLUP/' \
	    -e '/^set_property -dict/ { s/\{ *([A-Za-z0-9_]+(\[[0-9]+\])?) *\} *\]/\1]/; p }' $< > $@
	echo 'create_clock -period 10.000 [get_ports CLK100MHZ]' >> $@
	echo 'create_clock -period 20.000 [get_nets clock]' >> $@
	echo 'create_clock -period 10.000 [get_nets core_clock]' >> $@
	echo 'create_clock -period 35.250 [get_nets vga_clock]' >> $@

# Changes only when SEED does, so that a new SEED places and routes again
$(OUT)/seed: FORCE
	@mkdir -p $(OUT)
	@echo $(SEED) | cmp -s - $@ || echo $(SEED) > $@

# Place and route
$(OUT)/$(TOP).fasm: $(OUT)/$(TOP).json $(OUT)/$(TOP).xdc $(OUT)/seed | $(NEXTPNR)
	$(NEXTPNR) --device $(PART) --json $< -o xdc=$(OUT)/$(TOP).xdc -o fasm=$@ \
	    --report $(OUT)/timing.json --timing-allow-fail --seed $(SEED) \
	    --quiet --log $(OUT)/nextpnr.log

# Bitstream
$(OUT)/$(TOP).bit: $(OUT)/$(TOP).fasm | $(PYTHON)
	PYTHONPATH=$(XRAY) $(PYTHON) -W ignore $(XRAY)/utils/fasm2frames.py --part $(PART) \
	    --db-root $(XRAY_DB) $< $(OUT)/$(TOP).frames
	$(XRAY)/build/tools/xc7frames2bit --part_file $(XRAY_DB)/$(PART)/part.yaml \
	    --part_name $(PART) --frm_file $(OUT)/$(TOP).frames --output_file $@
