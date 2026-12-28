#!/usr/bin/env bash
#
# Build and run sb4_tb: sheets 3 and 4 together. Needs Verilator 5, GNU as and
# objcopy. Icarus Verilog hangs in the KF8259 on sheet 3 at the first interrupt
# acknowledge.
#
set -euo pipefail

BUILD_DIR=${TB_BUILD:-$HOME/.cache/pcxt-boards-tb}/sb4
cd "$(dirname "$0")/../.."
KF=rtl/KFPC-XT/HDL
mkdir -p "$BUILD_DIR"

# The 8088 core reads its microcode from the current directory
cp rtl/8088/mcl86_ucode.mem "$BUILD_DIR/"
as --32 -o "$BUILD_DIR/sb4_test.o" boards/TESTBENCH/sb4_test.S
objcopy -O binary -j .text "$BUILD_DIR/sb4_test.o" "$BUILD_DIR/sb4_test.bin"

# -Wno-fatal: the vendored cores have lint warnings
verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style \
    -I"$KF/KF8259/HDL" --Mdir "$BUILD_DIR/obj" --top-module sb4_tb -o sb4_tb \
    boards/TESTBENCH/sb4_tb.sv boards/sb3.sv boards/sb4.sv \
    rtl/misc/{i8284,ls74,ls175,ls245,ls373}.sv \
    rtl/8088/{wrappers/i8088,mcl86_biu_max,mcl86_eu_core,mcl86_ucode,mcl86_adder}.sv \
    "$KF/KF8288/HDL/KF8288.sv" "$KF"/KF8259/HDL/*.sv \
    > "$BUILD_DIR/build.log" 2>&1 || { cat "$BUILD_DIR/build.log"; exit 1; }

cd "$BUILD_DIR"
timeout 300 obj/sb4_tb | tee run.log
grep -q '^RESULT: PASS' run.log
