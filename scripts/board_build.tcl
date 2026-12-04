set mode 0
set hex  launcher.hex
set tag  ""
if {$argc > 0} { set mode [lindex $argv 0] }
if {$argc > 1} { set hex  [lindex $argv 1] }
if {$argc > 2} { set tag  [lindex $argv 2] }
set pred 5
if {$argc > 3} { set pred [lindex $argv 3] }
set pol 5   ;# PLRU with the 8 KB D$
set ways 4
set wb 1
if {$argc > 4} { set pol  [lindex $argv 4] }
if {$argc > 5} { set ways [lindex $argv 5] }
if {$argc > 6} { set wb   [lindex $argv 6] }
set sweep 4
if {$argc > 7} { set sweep [lindex $argv 7] }
# pf: the D$ stream buffer (soc_top PREFETCH): 0 none, 1, 2 (default)
set pf 2
if {$argc > 8} { set pf [lindex $argv 8] }
set hunt 0
if {$argc > 9} { set hunt [lindex $argv 9] }
# ikb: I$ capacity in KB, direct-mapped (pynq_top ICACHE_KB; default 16)
set ikb 16
if {$argc > 10} { set ikb [lindex $argv 10] }
# btb: BTB entries (pynq_top BTB_ENTRIES; default 256)
set btb 256
if {$argc > 11} { set btb [lindex $argv 11] }
# dkb: D$ capacity in KB (pynq_top DCACHE_KB; default 4 = every board build)
set dkb 8   ;# 2026-10-14: 8 KB D$ (4 = every board before)
if {$argc > 12} { set dkb [lindex $argv 12] }

#   BOARD_FPU
set fpu 2
if {[info exists ::env(BOARD_FPU)] && $::env(BOARD_FPU) ne ""} { set fpu $::env(BOARD_FPU) }

set repo [file normalize [file join [file dirname [info script]] ..]]
cd $repo
set board_proj [expr {$tag eq "" ? "$repo/vivado_board" : "$repo/vivado_board_$tag"}]
set rtag       [expr {$tag eq "" ? "board" : "board_$tag"}]
puts "BOARD: repo $repo  project $board_proj"
source $repo/scripts/create_board_project.tcl

set_property generic "BRINGUP_MODE=$mode DEMO_HEX=\"$hex\" PREDICTOR=$pred CACHE_POLICY=$pol DCACHE_WAYS=$ways DCACHE_WB=$wb PREFETCH=$pf ICACHE_KB=$ikb BTB_ENTRIES=$btb DCACHE_KB=$dkb FPU=$fpu" [current_fileset]
puts "BOARD: BRINGUP_MODE=$mode DEMO_HEX=$hex PREDICTOR=$pred CACHE_POLICY=$pol DCACHE_WAYS=$ways DCACHE_WB=$wb PREFETCH=$pf ICACHE_KB=$ikb BTB_ENTRIES=$btb DCACHE_KB=$dkb FPU=$fpu"
puts "BOARD: sweep $sweep hunt $hunt"

set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE ExtraNetDelay_high [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE AggressiveExplore  [get_runs impl_1]

set sdir PerformanceOptimized
if {[info exists ::env(BOARD_SYNTH_DIRECTIVE)] && $::env(BOARD_SYNTH_DIRECTIVE) ne ""} {
    set sdir $::env(BOARD_SYNTH_DIRECTIVE)
}
if {$sdir ne "Default"} {
    set_property STEPS.SYNTH_DESIGN.ARGS.DIRECTIVE $sdir [get_runs synth_1]
}
set sret 1
if {[info exists ::env(BOARD_RETIMING)] && $::env(BOARD_RETIMING) ne ""} {
    set sret $::env(BOARD_RETIMING)
}
if {$sret eq "1"} {
    set_property STEPS.SYNTH_DESIGN.ARGS.RETIMING true [get_runs synth_1]
}
puts "BOARD: synth directive $sdir, retiming $sret"

if {[info exists ::env(BOARD_EXTRA_XDC)] && $::env(BOARD_EXTRA_XDC) ne ""} {
    set xf [file normalize $::env(BOARD_EXTRA_XDC)]
    add_files -fileset constrs_1 $xf
    set_property USED_IN_SYNTHESIS false [get_files $xf]
    puts "BOARD: extra constraints $xf"
}

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    puts "BOARD: SYNTH FAILED"
    exit 1
}

launch_runs impl_1 -to_step route_design -jobs 8
wait_on_run impl_1

if {![file exists $board_proj/riscv_cpu_board.runs/impl_1/pynq_top_routed.dcp]} {
    puts "BOARD: IMPL FAILED"
    exit 1
}

open_checkpoint $board_proj/riscv_cpu_board.runs/impl_1/pynq_top_routed.dcp

proc wns {} { return [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]] }

proc ladder {tag} {
    phys_opt_design -directive AggressiveExplore
    puts "BOARD: $tag phys_opt/AggressiveExplore WNS = [wns]"
    foreach po {AlternateFlowWithRetiming AggressiveFanoutOpt AlternateReplication} {
        if {!$::hunt && [wns] >= 0} { break }
        phys_opt_design -directive $po
        puts "BOARD: $tag phys_opt/$po WNS = [wns]"
    }
}
puts "BOARD: routed WNS = [wns]"
ladder std

set best_dcp $board_proj/impl_pynq_top_m$mode.dcp
write_checkpoint -force $best_dcp
set best [wns]

set alt_place {ExtraPostPlacementOpt ExtraTimingOpt AltSpreadLogic_high Explore}
set tries 0
foreach pd $alt_place {
   
    if {(!$hunt && $best >= 0) || $tries >= $sweep} { break }
    incr tries
    close_design
    open_checkpoint $board_proj/riscv_cpu_board.runs/synth_1/pynq_top.dcp

    read_xdc $repo/constraints/pins.xdc
    if {[llength [get_clocks]] < 3} { puts "BOARD: SWEEP ABORT - clocks missing"; break }
    opt_design -directive Explore
    place_design -directive $pd
    phys_opt_design -directive AggressiveExplore
    route_design -directive AggressiveExplore
    puts "BOARD: sweep $pd routed WNS = [wns]"
    ladder $pd
    set w [wns]
    puts "BOARD: sweep $pd FINAL WNS = $w (best so far $best)"
    if {$w > $best} {
        set best $w
        write_checkpoint -force $best_dcp
        puts "BOARD: sweep $pd is the best so far (checkpointed)"
    }
}

if {[info exists ::env(BOARD_OVERC)]} {
    set overc $::env(BOARD_OVERC)
} else {
    set overc {AltSpreadLogic_high 0.25}
}
foreach {pd unc} $overc {
    if {!$hunt && $best >= 0} { break }
    incr tries
    close_design
    open_checkpoint $board_proj/riscv_cpu_board.runs/synth_1/pynq_top.dcp
    read_xdc $repo/constraints/pins.xdc
    if {[llength [get_clocks]] < 3} { puts "BOARD: OVERC ABORT - clocks missing"; break }
    set cpu [get_clocks out_cpu]
    if {[llength $cpu] != 1} { puts "BOARD: OVERC ABORT - clock out_cpu not found"; break }
    set_clock_uncertainty -setup $unc $cpu
    opt_design -directive Explore
    place_design -directive $pd
    phys_opt_design -directive AggressiveExplore
    set_clock_uncertainty -setup 0 $cpu
    route_design -directive AggressiveExplore
    puts "BOARD: overc $pd +$unc routed WNS = [wns]"
    ladder "overc_$pd"
    set w [wns]
    puts "BOARD: overc $pd +$unc FINAL WNS = $w (best so far $best)"
    if {$w > $best} {
        set best $w
        write_checkpoint -force $best_dcp
        puts "BOARD: overc $pd +$unc is the best so far (checkpointed)"
    }
}
if {$tries > 0} {
    close_design
    open_checkpoint $best_dcp
}
file mkdir $repo/reports
report_utilization -hierarchical -file $repo/reports/util_${rtag}.rpt
report_timing_summary -max_paths 20 -file $repo/reports/timing_${rtag}.rpt
report_timing -max_paths 10 -nworst 1 -input_pins -file $repo/reports/paths_${rtag}.rpt

set w [wns]
if {$w >= 0} {
    set bit $board_proj/pynq_top.bit
} else {
    set bit $board_proj/pynq_top_TIMING_FAIL.bit
}
write_bitstream -force $bit
puts "BOARD: WNS = $w"
puts "BOARD: bitstream $bit"
puts "BOARD: DONE"
