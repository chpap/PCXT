#!/usr/bin/env bash
#
# Run the IBM BIOS on the Nexys A7 top level and show how far it gets.
#
#   bash run_bios_tb.sh                      BIOS 5700051 (04/24/81)
#   bash run_bios_tb.sh 5700671.u33          another BIOS from roms/
#   bash run_bios_tb.sh 5700051.u33 +ms=100  stop after 100 ms of PC time
#   bash run_bios_tb.sh 5700051.u33 +sw=0FC3  set the slide switches (see bios_tb.sv)
#   bash run_bios_tb.sh 5700051.u33 '+type=print 355/113'  type this in BASIC
#
# Simulating one second of PC time takes a minute or more, and BASIC starts after 10 to
# 15 seconds. The last picture on the VGA pins is left in vga.ppm in the build directory.
#
# Needs Verilator 5 and the ROMs: run scripts/download_roms.sh first.
#
set -euo pipefail

BUILD_DIR=${TB_BUILD:-$HOME/.cache/pcxt-boards-tb}/bios
BIOS=${1:-}
cd "$(dirname "$0")/../.."
KF=rtl/KFPC-XT/HDL
mkdir -p "$BUILD_DIR"

# The simulation reads the ROMs and the 8088's microcode from its own directory
bash scripts/rom_to_mem.sh > /dev/null
cp roms/*.mem rtl/8088/mcl86_ucode.mem "$BUILD_DIR/"

verilator --binary --timing -O3 -CFLAGS -O2 -j 0 -Wno-fatal -Wno-lint -Wno-style \
    ${BIOS:+-GXU33_FILE="\"$BIOS.mem\""} \
    --top-module bios_tb --Mdir "$BUILD_DIR/obj" -I"$KF/KF8259/HDL" -I"$KF/KF8237/HDL" -I"$KF/KF8253/HDL" -I"$KF/KF8255/HDL" \
    boards/TESTBENCH/bios_tb.sv boards/TESTBENCH/xilinx_stubs.sv \
    boards/nexys_a7_top.sv boards/sb{3,4,5,6,7,8,9,10,11,12}.sv boards/mda.v boards/mda_vga.sv boards/ps2_xt_keyboard.sv boards/post_card.sv boards/diskette_adapter.sv boards/sd_diskette.sv \
    rtl/misc/{i8284,ls74,ls112,ls138,ls139,ls153,ls155,ls157,ls158,ls166,ls174,ls175}.sv \
    rtl/misc/{ls240,ls244,ls245,ls273,ls280,ls322,ls373,ls374,ls393,ls670}.sv \
    rtl/misc/{rom8kx8,dram16kx1,sram2114}.sv rtl/misc/crtc6845.v rtl/misc/upd765.sv \
    rtl/8088/{wrappers/i8088,mcl86_biu_max,mcl86_eu_core,mcl86_ucode,mcl86_adder}.sv \
    "$KF/KF8288/HDL/KF8288.sv" "$KF/KFPS2KB/HDL/KFPS2KB_Shift_Register.sv" "$KF"/{KF8259,KF8237}/HDL/*.sv \
    "$KF"/KF8253/HDL/KF8253{,_Control_Logic,_Counter}.sv \
    "$KF"/KF8255/HDL/KF8255{,_Control_Logic,_Group,_Port,_Port_C}.sv \
    > "$BUILD_DIR/build.log" 2>&1 || { cat "$BUILD_DIR/build.log"; exit 1; }

cd "$BUILD_DIR"
exec obj/Vbios_tb "${@:2}"
