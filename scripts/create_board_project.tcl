
set repo [file normalize [file join [file dirname [info script]] ..]]

if {![info exists board_proj]} { set board_proj $repo/vivado_board }
create_project riscv_cpu_board $board_proj -part xc7z020clg400-1 -force

set rtl_files [glob $repo/rtl/*.sv]
add_files -fileset sources_1 $rtl_files
add_files -fileset sources_1 [glob $repo/rtl/video/*.sv]
add_files -fileset sources_1 [glob $repo/rtl/board/*.sv]

add_files -fileset sources_1 [glob $repo/rtl/fpu/*.sv]

set hex_files [lsearch -all -inline -not [glob $repo/sw/demo/*.hex] *_sim.hex]
foreach h {launcher paint demo_irq hello charset} {
    if {[lsearch $hex_files $repo/sw/demo/$h.hex] < 0} {
        error "sw/demo/$h.hex missing - build it first: make -C sw/demo PROG=$h"
    }
}
set mem_files [concat $hex_files [list $repo/rtl/video/font8x16.mem]]
add_files -fileset sources_1 $mem_files
set_property file_type {Memory Initialization Files} [get_files $mem_files]

add_files -fileset constrs_1 $repo/constraints/pins.xdc

set_property top pynq_top [get_filesets sources_1]

set_property strategy Performance_Explore [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]

update_compile_order -fileset sources_1

puts "----------------------------------------------------------"
puts "Board project created in $board_proj  (top: pynq_top)"
puts "Step zero of every Tcl session: cd C:/HDL/riscv-cpu"
puts "launch_runs synth_1 -jobs 4; wait_on_run synth_1"
puts "then: utilization FIRST, timing, impl, write_bitstream"
puts "----------------------------------------------------------"
