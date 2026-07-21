# ============================================================
# PHINE VU9P OOC project: CoralNPUChiselSubsystem
# ============================================================
#
# This project is one OOC subtask.  It only collects the generated Chisel
# subsystem RTL:
#   rtl/generated/CoralNPUChiselSubsystem.sv
#
# Output directory:
#   prj/ooc_coralnpu_chisel_subsystem
#
# Usage from phine_vu9p:
#   vivado -mode batch -source scripts/ooc_coralnpu_chisel_subsystem/create_ooc_project.tcl

set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".." ".."]]

set project_dir  [file normalize [file join $project_root "prj" "ooc_coralnpu_chisel_subsystem"]]
set logs_dir     [file join $project_dir "logs"]
set dcp_dir      [file join $project_dir "dcp"]
set stubs_dir    [file join $project_dir "stubs"]

set project_name "ooc_coralnpu_chisel_subsystem"
set xpr_path     [file join $project_dir "${project_name}.xpr"]
set top_name     "CoralNPUChiselSubsystem"
set source_file  [file join $project_root "rtl" "generated" "CoralNPUChiselSubsystem.sv"]

if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

puts "============================================================"
puts "PHINE VU9P CoralNPUChiselSubsystem OOC project setup"
puts "Project root : $project_root"
puts "Project dir  : $project_dir"
puts "Project file : $xpr_path"
puts "Source file  : $source_file"
puts "FPGA part    : $fpga_part"
puts "============================================================"

if {![file exists $source_file]} {
  error "Missing generated subsystem RTL: $source_file\nRun scripts/bazel/linux_generate_chisel_subsystem.sh first."
}

file mkdir $project_dir
file mkdir $logs_dir
file mkdir $dcp_dir
file mkdir $stubs_dir

if {[file exists $xpr_path]} {
  open_project $xpr_path
} else {
  create_project $project_name $project_dir -part $fpga_part
}

set_property target_language Verilog [current_project]
set_property default_lib work [current_project]

if {[llength [get_files -quiet $source_file]] == 0} {
  add_files -norecurse -fileset sources_1 $source_file
  set_property file_type SystemVerilog [get_files $source_file]
}

set_property top $top_name [get_filesets sources_1]
set_property generic {} [get_filesets sources_1]
update_compile_order -fileset sources_1

save_project_as -force $project_name $project_dir

puts "============================================================"
puts "OOC project ready"
puts "Next: vivado -mode batch -source scripts/ooc_coralnpu_chisel_subsystem/run_ooc_synth.tcl"
puts "============================================================"

close_project
exit
