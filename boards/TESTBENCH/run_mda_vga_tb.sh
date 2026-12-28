#!/usr/bin/env bash
#
# Build and run mda_vga_tb: the monochrome display adapter with the VGA converter.
# Needs Verilator 5.
#
#   bash run_mda_vga_tb.sh             with a made-up font, so no ROM is needed
#   bash run_mda_vga_tb.sh FONT.mem    with this character ROM, such as
#                                      roms/5788005.mda.u33.mem
#
# A picture of the VGA screen is left in mda_vga.ppm in the build directory.
#
set -euo pipefail

BUILD_DIR=${TB_BUILD:-$HOME/.cache/pcxt-boards-tb}/mda_vga
FONT=${1:+$(realpath "$1")}
cd "$(dirname "$0")/../.."
mkdir -p "$BUILD_DIR"

# In the made-up font no two bytes near each other are the same
if [ -n "$FONT" ]; then
    cp "$FONT" "$BUILD_DIR/mda_font.mem"
else
    awk 'BEGIN { for (i = 0; i < 8192; i++) printf "%02x\n", (i * 167 + int(i / 256) * 59) % 256 }' \
        > "$BUILD_DIR/mda_font.mem"
fi

# -Wno-fatal: crtc6845 has lint warnings
verilator --binary --timing -O3 -MAKEFLAGS OPT_FAST=-O2 -j 2 -Wno-fatal -Wno-lint -Wno-style \
    --Mdir "$BUILD_DIR/obj" --top-module mda_vga_tb -o mda_vga_tb \
    boards/TESTBENCH/mda_vga_tb.sv boards/mda_vga.sv boards/mda.v rtl/misc/crtc6845.v \
    rtl/misc/{ls74,ls112,ls138,ls139,ls153,ls155,ls157,ls166}.sv \
    rtl/misc/{ls174,ls175,ls240,ls244,ls245,ls273,ls374,ls393}.sv \
    rtl/misc/{rom8kx8,sram2114}.sv \
    > "$BUILD_DIR/build.log" 2>&1 || { cat "$BUILD_DIR/build.log"; exit 1; }

cd "$BUILD_DIR"
timeout 900 obj/mda_vga_tb +frame=mda_vga.ppm > run.log 2>&1 || true

cat run.log
grep -q '^RESULT: PASS' run.log
