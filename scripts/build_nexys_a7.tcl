#
# Build the PC for the Digilent Nexys A7 with Vivado, and load it into the board.
#
# scripts/build_vivado.sh runs this, and gets the ROMs first. To run it without that:
#
#   vivado -mode batch -source scripts/build_nexys_a7.tcl -tclargs 100t|50t|program
#
# With GLaBIOS in place of IBM's BIOS: -tclargs 100t|50t glabios
#
# The project goes into build/nexys_a7, which every build makes anew. It can be opened in
# the Vivado window too: build/nexys_a7/nexys_a7.xpr. The result is
# build/nexys_a7/nexys_a7_top.bit. The board forgets it when it is switched off.
#

set repo  [file normalize [file join [file dirname [info script]] ..]]
set build $repo/build/nexys_a7
set bit   $build/nexys_a7_top.bit
set mode  [expr {$argc > 0 ? [lindex $argv 0] : "100t"}]
set bios  [expr {$argc > 1 ? [lindex $argv 1] : "ibm"}]

if {$mode eq "program"} {
    if {![file exists $bit]} { error "$bit does not exist: build it first" }
    open_hw_manager
    connect_hw_server
    open_hw_target
    set device [lindex [get_hw_devices xc7a*] 0]
    current_hw_device $device
    set_property PROGRAM.FILE $bit $device
    program_hw_devices $device
    puts "Loaded $bit"
    return
}

switch $mode {
    100t    { set part xc7a100tcsg324-1 }
    50t     { set part xc7a50tcsg324-1 }
    default { error "the argument must be 100t, 50t or program, not $mode" }
}

switch $bios {
    ibm     { set bios_rom 5700051.u33 }
    glabios { set bios_rom glabios.u33 }
    default { error "the BIOS must be ibm or glabios, not $bios" }
}

# The files that nexys_a7_top.sv uses
set roms {}
foreach rom [list 5700019.u29 5700027.u30 5700035.u31 5700043.u32 $bios_rom 5788005.mda.u33] {
    set file $repo/roms/$rom.mem
    if {![file exists $file]} {
        error "$file is missing: run scripts/download_roms.sh and scripts/rom_to_mem.sh, or scripts/build_glabios.sh for GLaBIOS"
    }
    lappend roms $file
}

set kf $repo/rtl/KFPC-XT/HDL
set sources [concat \
    [glob $repo/boards/*.sv $repo/boards/*.v $repo/rtl/misc/*.sv $repo/rtl/misc/*.v] \
    $repo/rtl/8088/wrappers/i8088.sv \
    $repo/rtl/8088/mcl86_biu_max.sv \
    $repo/rtl/8088/mcl86_eu_core.sv \
    $repo/rtl/8088/mcl86_ucode.sv \
    $repo/rtl/8088/mcl86_adder.sv \
    $kf/KF8288/HDL/KF8288.sv \
    $kf/KFPS2KB/HDL/KFPS2KB_Shift_Register.sv \
    [glob $kf/KF8259/HDL/*.sv $kf/KF8237/HDL/*.sv $kf/KF8253/HDL/*.sv $kf/KF8255/HDL/*.sv]]

# Example instances that belong to the vendored cores
set sources [lsearch -all -inline -not $sources *_inst.sv]

create_project -force nexys_a7 $build -part $part
add_files -norecurse $sources
add_files -norecurse [concat $roms $repo/rtl/8088/mcl86_ucode.mem]
add_files -fileset constrs_1 -norecurse $repo/boards/nexys_a7.xdc
set_property include_dirs [list $kf/KF8259/HDL $kf/KF8237/HDL $kf/KF8253/HDL $kf/KF8255/HDL] \
    [current_fileset]
set_property top nexys_a7_top [current_fileset]
if {$bios eq "glabios"} { set_property verilog_define GLABIOS [current_fileset] }

launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    error "synthesis failed: see $build/nexys_a7.runs/synth_1/runme.log"
}

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "implementation failed: see $build/nexys_a7.runs/impl_1/runme.log"
}
file copy -force $build/nexys_a7.runs/impl_1/nexys_a7_top.bit $bit

# A negative slack means that the design is too slow for its clocks and may not work
set setup [get_property STATS.WNS [get_runs impl_1]]
set hold  [get_property STATS.WHS [get_runs impl_1]]
puts "Built $bit"
puts "Worst setup slack: $setup ns, worst hold slack: $hold ns"
if {$setup < 0 || $hold < 0} {
    puts "WARNING: timing is not met, so the PC may not work reliably"
}
