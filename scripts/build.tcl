# Builds the Atari XL/XE + VBXE core for the ZX Spectrum Next Issue 5 (Vivado batch, no project).
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   vivado -mode batch -source scripts/build.tcl [-tclargs NAME=value ...]
#
# NAME=value sets a generic of the top level, for example G_X0=162.
# Results: build/core.bit, build/reports/*, build/sd/machines/AtariXE_VBXE2/* (copy to the SD card).

set part      xc7a35tcsg324-2
set top       atari_next_top_issue5
set core_name AtariXE_VBXE2   ;# folder and name in the .bit header: the Next tells cores apart by its first 16 characters
set slot_size 2228224   ;# size of a core slot in the flash of the Next
set lut_limit 97.0      ;# percent; above this the design is synthesised again for area

# Relative paths (also the .mem files read by the VHDL) start at the project root.
cd [file normalize [file join [file dirname [info script]] ..]]
set rpt build/reports
file mkdir $rpt

proc say {text} { puts "== $text" }

# All files below dir that match one of the patterns, sorted.
proc find_files {dir args} {
  set found [glob -nocomplain -types f -directory $dir {*}$args]
  foreach sub [glob -nocomplain -types d -directory $dir *] {
    lappend found {*}[find_files $sub {*}$args]
  }
  return [lsort $found]
}

# Vivado sets variables for its own Python, which break other installations.
foreach v {PYTHONHOME PYTHONPATH} { catch {unset ::env($v)} }

proc find_python {} {
  foreach cmd {{python} {python3} {py -3}} {
    if {![catch {exec {*}$cmd -c "import sys; print(sys.version_info\[0\])"} out] && [string trim $out] eq "3"} {
      return $cmd
    }
  }
  error "No Python 3 found (tried python, python3 and py -3)"
}

# Runs a Python tool and stops the build if it fails.
proc run_tool {args} {
  global python
  set failed [catch {exec {*}$python {*}$args 2>@1} out]
  puts $out
  if {$failed} { error "failed: [join $args]" }
}

proc lut_percent {} {
  foreach line [split [report_utilization -return_string] \n] {
    if {[regexp {^\|\s*Slice LUTs\*?\s*\|} $line]} {
      return [string map {< {}} [string trim [lindex [split $line |] end-1]]]
    }
  }
  error "LUT utilisation not found in the report"
}

proc worst_slack {type} {
  set paths [get_timing_paths -delay_type $type -max_paths 1 -nworst 1]
  if {[llength $paths] == 0} { error "no constrained $type path" }
  return [get_property SLACK [lindex $paths 0]]
}

proc synthesise {directive} {
  global top part generics rpt
  say "Synthesis ($directive)"
  set opts [list -top $top -part $part -directive $directive]
  foreach g $generics { lappend opts -generic $g }
  synth_design {*}$opts
  write_checkpoint -force build/synth.dcp
  report_utilization -file $rpt/synth_utilization.rpt
  opt_design
}

proc build {} {
  global python generics argv top core_name slot_size lut_limit rpt

  set generics {}
  foreach a $argv {
    if {![regexp {^\w+=.+$} $a]} { error "argument '$a' is not NAME=value" }
    lappend generics $a
  }

  set python [find_python]
  say "Firmware"
  run_tool tools/osd/build_fw.py

  read_vhdl -vhdl2008 [find_files rtl *.vhd *.vhdl]
  read_xdc constraints/atari_next_issue5.xdc
  read_xdc constraints/atari_next_timing.xdc

  synthesise Default
  set luts [lut_percent]
  if {$luts > $lut_limit} {
    say "$luts % of the LUTs: too full, trying again for area"
    close_design
    synthesise AreaOptimized_high
    set luts [lut_percent]
  }
  say "LUTs after opt_design: $luts %"
  if {$luts > 100.0} { error "the design does not fit: $luts % of the LUTs" }

  say "Placement"
  place_design
  phys_opt_design
  write_checkpoint -force build/placed.dcp
  say "Routing"
  route_design
  if {[worst_slack max] < 0} {
    say "Setup slack negative, optimising the routed design"
    phys_opt_design
  }
  write_checkpoint -force build/routed.dcp

  report_utilization -file $rpt/utilization.rpt
  report_utilization -hierarchical -file $rpt/utilization_hier.rpt
  report_timing_summary -max_paths 10 -file $rpt/timing.rpt
  report_exceptions -file $rpt/timing_exceptions.rpt
  report_cdc -file $rpt/cdc.rpt
  report_io -file $rpt/io.rpt
  report_drc -file $rpt/drc.rpt
  report_route_status -file $rpt/route_status.rpt

  set wns [worst_slack max]
  set whs [worst_slack min]
  say "WNS $wns ns, WHS $whs ns"
  if {$wns < 0 || $whs < 0} { error "timing not met, see $rpt/timing.rpt" }

  write_bitstream -force build/core.bit
  set size [file size build/core.bit]
  if {$size > $slot_size} { error "bitstream has $size bytes, a slot has $slot_size" }

  say "SD card files"
  set out build/sd/machines/$core_name
  file delete -force $out
  file mkdir $out
  foreach f [glob sdcard/machines/$core_name/*] { file copy -force $f $out }
  file mkdir $out/doc
  foreach f {MANUAL.md COPYRIGHT_NOTICE LICENSE LICENSES} { file copy -force $f $out/doc }
  run_tool tools/bit/bitfix.py build/core.bit $out/core3.bit $core_name
  run_tool tools/bit/bitcheck.py $out/core3.bit
  set size [file size $out/core3.bit]
  if {$size > $slot_size} { error "$out/core3.bit has $size bytes, a slot has $slot_size" }

  say "Done: $out/core3.bit, $size bytes, WNS $wns ns, WHS $whs ns, LUTs $luts %"
}

if {[catch build message]} {
  puts "ERROR: build failed: $message"
  puts $::errorInfo
  exit 1
}
exit 0
