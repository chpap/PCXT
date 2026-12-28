#!/usr/bin/env bash
#
# Build and run nexys_a7_top_tb. Needs Verilator 5 (Icarus hangs in the KF8259
# at the first interrupt acknowledge). -O0 keeps Verilator from folding away the
# idle signal that the bench forces.
#
set -euo pipefail

BUILD_DIR=${TB_BUILD:-$HOME/.cache/pcxt-boards-tb}
RTL=$(cd "$(dirname "$0")/../../rtl" && pwd)
BOARDS=$RTL/../boards
KF=$RTL/KFPC-XT/HDL
mkdir -p "$BUILD_DIR"

verilator --binary --timing -O0 -Wno-fatal -Wno-lint -Wno-style \
    --top-module nexys_a7_top_tb --Mdir "$BUILD_DIR" -I"$KF/KF8259/HDL" -I"$KF/KF8237/HDL" -I"$KF/KF8253/HDL" -I"$KF/KF8255/HDL" \
    "$BOARDS/TESTBENCH/nexys_a7_top_tb.sv" "$BOARDS/TESTBENCH/xilinx_stubs.sv" \
    "$BOARDS/nexys_a7_top.sv" "$BOARDS"/sb{3,4,5,6,7,8,9,10,11,12}.sv "$BOARDS/mda.v" "$BOARDS/mda_vga.sv" "$BOARDS/ps2_xt_keyboard.sv" "$BOARDS/post_card.sv" "$BOARDS/diskette_adapter.sv" "$BOARDS/sd_diskette.sv" \
    "$RTL"/misc/{i8284,ls74,ls112,ls138,ls139,ls153,ls155,ls157,ls158,ls166,ls174,ls175}.sv \
    "$RTL"/misc/{ls240,ls244,ls245,ls273,ls280,ls322,ls373,ls374,ls393,ls670}.sv \
    "$RTL"/misc/{rom8kx8,dram16kx1,sram2114}.sv "$RTL"/misc/crtc6845.v "$RTL"/misc/upd765.sv \
    "$RTL"/8088/{wrappers/i8088,mcl86_biu_max,mcl86_eu_core,mcl86_ucode,mcl86_adder}.sv \
    "$KF/KF8288/HDL/KF8288.sv" "$KF/KFPS2KB/HDL/KFPS2KB_Shift_Register.sv" "$KF"/{KF8259,KF8237}/HDL/*.sv \
    "$KF"/KF8253/HDL/KF8253{,_Control_Logic,_Counter}.sv \
    "$KF"/KF8255/HDL/KF8255{,_Control_Logic,_Group,_Port,_Port_C}.sv \
    > "$BUILD_DIR/build.log" 2>&1 || { cat "$BUILD_DIR/build.log"; exit 1; }

# The 8088 core reads mcl86_ucode.mem from the current directory
cd "$RTL/8088"
"$BUILD_DIR/Vnexys_a7_top_tb"
