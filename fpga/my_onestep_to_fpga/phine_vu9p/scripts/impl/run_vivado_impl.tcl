# ============================================================
# PHINE PD-VU9P-LSI SOLO CoralNPU OOC/DCP top implementation
# ============================================================
#
# This is the PHINE project-mode strategy:
#   1. synthesize heavy submodules as OOC DCPs;
#   2. synthesize the board/SOC top with stubs;
#   3. read OOC DCPs into the matching cells;
#   4. run opt/place/route on the linked design;
#   5. optionally write bitstream after real PHINE pin constraints are ready.
#
# Required enabled OOC submodules:
#   scripts/ooc_coralnpu_chisel_subsystem/create_ooc_project.tcl
#   scripts/ooc_coralnpu_chisel_subsystem/run_ooc_synth.tcl
#   scripts/ooc_isp_subsystem/create_ooc_project.tcl
#   scripts/ooc_isp_subsystem/run_ooc_synth.tcl
#
# OOC module registry:
#   scripts/ooc_flow/ooc_modules.tcl
#
# Usage from phine_vu9p:
#   vivado -mode batch -source scripts/impl/run_vivado_impl.tcl
#
# Environment overrides:
#   FPGA_PART       Default: xcvu9p-flga2104-2L-e
#   VIVADO_THREADS  Default: 1
#   WRITE_BITSTREAM Default: 0
#   MEM_INIT_FILE   Optional ROM VMEM override

set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".." ".."]]

set project_name "phine_vu9p_coralnpu"
set project_dir  [file normalize [file join $project_root "prj" $project_name]]
set xpr_path     [file join $project_dir "${project_name}.xpr"]

set logs_dir        [file join $project_dir "logs"]
set reports_dir     [file join $project_dir "reports"]
set checkpoints_dir [file join $project_dir "checkpoints"]
set bitstream_dir   [file join $project_dir "bitstream"]

set top_name "chip_phine_vu9p"
set create_project_script [file join $project_root "scripts" "project" "create_vivado_project.tcl"]
set ooc_manifest_script   [file join $project_root "scripts" "ooc_flow" "ooc_modules.tcl"]

proc phine_vu9p_fail {message} {
  error "PHINE_VU9P_IMPL_ERROR: $message"
}

proc phine_vu9p_get_env_or_default {name default_value} {
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default_value
}

proc phine_vu9p_require_file {path purpose} {
  set normalized [file normalize $path]
  if {![file exists $normalized]} {
    phine_vu9p_fail "Missing file: $normalized\nPurpose: $purpose"
  }
  return $normalized
}

proc phine_vu9p_mkdir {path} {
  file mkdir $path
  return [file normalize $path]
}

if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

set vivado_threads [phine_vu9p_get_env_or_default "VIVADO_THREADS" "1"]
set write_bitstream [phine_vu9p_get_env_or_default "WRITE_BITSTREAM" "0"]

set create_project_script [phine_vu9p_require_file $create_project_script "PHINE Vivado project creation script"]
set ooc_manifest_script [phine_vu9p_require_file $ooc_manifest_script "PHINE OOC module registry"]

source $ooc_manifest_script
set enabled_ooc_modules [list]
foreach module [phine_vu9p_enabled_ooc_modules $project_root] {
  set name [dict get $module name]
  set dcp  [phine_vu9p_require_file [dict get $module dcp] "OOC DCP for $name"]
  set stub [phine_vu9p_require_file [dict get $module stub] "synthesis stub for $name"]
  dict set module dcp $dcp
  dict set module stub $stub
  lappend enabled_ooc_modules $module
}

if {[llength $enabled_ooc_modules] == 0} {
  phine_vu9p_fail "No enabled OOC module is listed in $ooc_manifest_script"
}

phine_vu9p_mkdir $logs_dir
phine_vu9p_mkdir $reports_dir
phine_vu9p_mkdir $checkpoints_dir
phine_vu9p_mkdir $bitstream_dir

set_param general.maxThreads $vivado_threads

puts "============================================================"
puts "PHINE PD-VU9P-LSI SOLO CoralNPU OOC/DCP implementation"
puts "Project root     : $project_root"
puts "Project file     : $xpr_path"
puts "Top              : $top_name"
puts "FPGA part        : $fpga_part"
puts "Vivado threads   : $vivado_threads"
puts "WRITE_BITSTREAM  : $write_bitstream"
puts "OOC manifest     : $ooc_manifest_script"
phine_vu9p_print_ooc_modules $project_root
puts "============================================================"

# The source script uses this variable to add OOC stubs instead of the full
# Chisel subsystem RTL and full ISPYocto RTL.
set ::env(PHINE_OOC_LINK) "1"

source $create_project_script

if {[get_property top [get_filesets sources_1]] ne $top_name} {
  phine_vu9p_fail "Unexpected top module: [get_property top [get_filesets sources_1]]"
}

set_msg_config -id {[Synth 8-4445]} -new_severity ERROR
update_compile_order -fileset sources_1

puts "============================================================"
puts "Top synthesis with OOC stubs"
puts "============================================================"

synth_design \
  -top $top_name \
  -part $fpga_part \
  -flatten_hierarchy none \
  -directive RuntimeOptimized \
  -no_lc

set post_synth_stub_dcp [file join $checkpoints_dir "post_synth_with_stubs.dcp"]
set post_link_dcp       [file join $checkpoints_dir "post_link_ooc_dcp.dcp"]
set post_opt_dcp        [file join $checkpoints_dir "post_opt.dcp"]
set post_place_dcp      [file join $checkpoints_dir "post_place.dcp"]
set post_route_dcp      [file join $checkpoints_dir "post_route.dcp"]

report_utilization -hierarchical -file [file join $reports_dir "post_synth_stub_utilization.rpt"]
write_checkpoint -force $post_synth_stub_dcp

puts "============================================================"
puts "Link OOC DCP into top netlist"
puts "============================================================"
foreach module $enabled_ooc_modules {
  set name [dict get $module name]
  set cell [dict get $module cell]
  set dcp  [dict get $module dcp]
  puts "Link OOC module: $name"
  puts "  cell: $cell"
  puts "  dcp : $dcp"
  read_checkpoint -cell $cell $dcp
}
report_utilization -hierarchical -file [file join $reports_dir "post_link_utilization.rpt"]
write_checkpoint -force $post_link_dcp

puts "============================================================"
puts "opt_design"
puts "============================================================"
opt_design -directive RuntimeOptimized
report_drc -file [file join $reports_dir "post_opt_drc.rpt"]
report_utilization -hierarchical -file [file join $reports_dir "post_opt_utilization.rpt"]
write_checkpoint -force $post_opt_dcp

puts "============================================================"
puts "place_design"
puts "============================================================"
place_design -directive Quick
report_utilization -hierarchical -file [file join $reports_dir "post_place_utilization.rpt"]
report_timing_summary -file [file join $reports_dir "post_place_timing_summary.rpt"]
write_checkpoint -force $post_place_dcp

puts "============================================================"
puts "route_design"
puts "============================================================"
route_design -directive Quick
report_route_status -file [file join $reports_dir "post_route_status.rpt"]
report_utilization -hierarchical -file [file join $reports_dir "post_route_utilization.rpt"]
report_timing_summary -file [file join $reports_dir "post_route_timing_summary.rpt"]
report_drc -file [file join $reports_dir "post_route_drc.rpt"]
write_checkpoint -force $post_route_dcp

if {$write_bitstream eq "1"} {
  set bit_file [file join $bitstream_dir "${top_name}.bit"]
  puts "============================================================"
  puts "write_bitstream"
  puts "============================================================"
  write_bitstream -force $bit_file
  puts "Bitstream: $bit_file"
} else {
  puts "WRITE_BITSTREAM=0: skip write_bitstream."
  puts "Reason: bitstream generation is opt-in. Minimal PHINE clock/reset/UART/LED pins are constrained."
}

save_project

puts "============================================================"
puts "PHINE OOC/DCP implementation flow completed"
puts "Reports     : $reports_dir"
puts "Checkpoints : $checkpoints_dir"
puts "Bitstream   : $bitstream_dir"
puts "============================================================"

close_project
exit
