#!/usr/bin/env bash
#
# Run the system board testbenches.
#
#   bash run_tests.sh              every bench
#   bash run_tests.sh sb3          benches whose name matches "sb3"
#
# Needs Verilator 5, GNU as and objcopy. The benches under rtl/ use Icarus
# Verilog, but it cannot run these: it hangs at the first interrupt
# acknowledge, where two always_comb blocks in KF8259 keep re-triggering each
# other.
#
# A bench NAME_tb.sv that runs the 8088 has a program NAME_test.S, built here into the ROM image
# NAME_test.bin. It is also split into the 8 KB chips on sheet 7, in the files
# NAME_test.0.mem to NAME_test.7.mem.
#
set -uo pipefail

BUILD_DIR=${TB_BUILD:-$HOME/.cache/pcxt-boards-tb}
FILTER=${1:-}

cd "$(dirname "$0")/../.." || exit 1

PIC=rtl/KFPC-XT/HDL/KF8259/HDL
DMA=rtl/KFPC-XT/HDL/KF8237/HDL
PIT=rtl/KFPC-XT/HDL/KF8253/HDL
PPI=rtl/KFPC-XT/HDL/KF8255/HDL
KBD=rtl/KFPC-XT/HDL/KFPS2KB/HDL

# Sheet 3 has the CPU, so every bench that runs a program needs it
SB3="boards/sb3.sv
     rtl/misc/i8284.sv rtl/misc/ls245.sv rtl/misc/ls373.sv
     rtl/8088/wrappers/i8088.sv rtl/8088/mcl86_eu_core.sv
     rtl/8088/mcl86_ucode.sv rtl/8088/mcl86_biu_max.sv
     rtl/8088/mcl86_adder.sv
     rtl/KFPC-XT/HDL/KF8288/HDL/KF8288.sv
     $PIC/KF8259.sv $PIC/KF8259_Bus_Control_Logic.sv
     $PIC/KF8259_Control_Logic.sv $PIC/KF8259_In_Service.sv
     $PIC/KF8259_Interrupt_Request.sv $PIC/KF8259_Priority_Resolver.sv"

SB6="$SB3 boards/sb4.sv boards/sb6.sv
     rtl/misc/ls74.sv rtl/misc/ls175.sv rtl/misc/ls244.sv rtl/misc/ls670.sv
     $DMA/KF8237.sv $DMA/KF8237_Address_And_Count_Registers.sv
     $DMA/KF8237_Bus_Control_Logic.sv $DMA/KF8237_Priority_Encoder.sv
     $DMA/KF8237_Timing_And_Control.sv"

SB7="$SB6 boards/sb5.sv boards/sb7.sv rtl/misc/ls138.sv rtl/misc/rom8kx8.sv"

declare -A SOURCES=(
    [kf8259]="$PIC/KF8259.sv $PIC/KF8259_Bus_Control_Logic.sv
     $PIC/KF8259_Control_Logic.sv $PIC/KF8259_In_Service.sv
     $PIC/KF8259_Interrupt_Request.sv $PIC/KF8259_Priority_Resolver.sv"
    [sb3]="$SB3"
    [sb5]="$SB3 boards/sb5.sv rtl/misc/ls138.sv"
    [sb6]="$SB6"
    [sb7]="$SB7"
    [sb8_sb9]="$SB7 boards/sb8.sv boards/sb9.sv
               rtl/misc/ls158.sv rtl/misc/ls280.sv rtl/misc/dram16kx1.sv"
    [sb10]="$SB3 boards/sb5.sv boards/sb10.sv
     rtl/misc/ls74.sv rtl/misc/ls138.sv rtl/misc/ls175.sv
     $PIT/KF8253.sv $PIT/KF8253_Control_Logic.sv $PIT/KF8253_Counter.sv"
    [sb11]="$SB3 boards/sb5.sv boards/sb11.sv
     rtl/misc/ls74.sv rtl/misc/ls138.sv rtl/misc/ls175.sv
     rtl/misc/ls244.sv rtl/misc/ls322.sv
     $PPI/KF8255.sv $PPI/KF8255_Control_Logic.sv $PPI/KF8255_Group.sv
     $PPI/KF8255_Port.sv $PPI/KF8255_Port_C.sv"
    [sb12]="$SB7 boards/sb8.sv boards/sb9.sv boards/sb12.sv
            rtl/misc/ls158.sv rtl/misc/ls280.sv rtl/misc/dram16kx1.sv"
    [diskette_adapter]="boards/diskette_adapter.sv boards/sd_diskette.sv
     rtl/misc/upd765.sv rtl/misc/ls175.sv rtl/misc/ls240.sv rtl/misc/ls245.sv
     rtl/misc/ls273.sv"
    [post_card]="boards/post_card.sv"
    [ps2_xt_keyboard]="boards/ps2_xt_keyboard.sv boards/sb11.sv
     $KBD/KFPS2KB_Shift_Register.sv
     rtl/misc/ls74.sv rtl/misc/ls175.sv rtl/misc/ls244.sv rtl/misc/ls322.sv
     $PPI/KF8255.sv $PPI/KF8255_Control_Logic.sv $PPI/KF8255_Group.sv
     $PPI/KF8255_Port.sv $PPI/KF8255_Port_C.sv"
)

# The 8088's program as a ROM image
build_program() {
    [ -f "boards/TESTBENCH/$1_test.S" ] || return 0
    as --32 -o "$2/$1_test.o" "boards/TESTBENCH/$1_test.S" \
        && objcopy -O binary -j .text "$2/$1_test.o" "$2/$1_test.bin" \
        && split -b 8192 -d -a 1 "$2/$1_test.bin" "$2/$1_test." \
        && bash scripts/rom_to_mem.sh "$2/$1_test."[0-7]
}

pass=0; fail=0

for name in $(printf '%s\n' "${!SOURCES[@]}" | sort); do
    if [ -n "$FILTER" ] && [[ "$name" != *"$FILTER"* ]]; then continue; fi

    dir=$BUILD_DIR/$name
    log=$dir/run.log
    mkdir -p "$dir"
    cp rtl/8088/mcl86_ucode.mem "$dir/"

    # -Wno-fatal: the vendored cores have lint warnings
    if ! { build_program "$name" "$dir" \
        && verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style \
               -I"$PIC" -I"$DMA" -I"$PIT" -I"$PPI" --Mdir "$dir/obj" --top-module "${name}_tb" -o "${name}_tb" \
               "boards/TESTBENCH/${name}_tb.sv" ${SOURCES[$name]}; } > "$log" 2>&1; then
        printf '  %-16s BUILD FAIL  %s\n' "$name" "$log"
        fail=$((fail+1))
        continue
    fi

    (cd "$dir" && timeout 120 "obj/${name}_tb") > "$log" 2>&1
    if grep -q '^RESULT: PASS' "$log"; then
        printf '  %-16s pass\n' "$name"
        pass=$((pass+1))
    else
        printf '  %-16s FAIL        %s\n' "$name" "$log"
        grep '^FAIL' "$log" | head -10 | sed 's/^/      /'
        fail=$((fail+1))
    fi
done

echo
echo "boards: $pass passed, $fail failed"
[ $fail -eq 0 ] && [ $pass -gt 0 ]
