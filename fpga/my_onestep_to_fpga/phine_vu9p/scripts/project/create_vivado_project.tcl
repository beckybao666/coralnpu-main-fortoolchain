# ============================================================
# PHINE PD-VU9P-LSI SOLO CoralNPU Vivado project entry script
# ============================================================
#
# Purpose:
#   Create or reopen the PHINE VU9P top-level Vivado project, then delegate
#   RTL/XDC collection to add_vivado_sources.tcl.
#
# Directory convention:
#   This script lives in:
#     phine_vu9p/scripts/project/create_vivado_project.tcl
#   The Vivado project is created under:
#     phine_vu9p/prj/phine_vu9p_coralnpu
#
# Usage from phine_vu9p:
#   vivado -mode batch -source scripts/project/create_vivado_project.tcl
#
# Optional environment override:
#   FPGA_PART=xcvu9p-flga2104-2L-e

set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".." ".."]]
set project_dir  [file normalize [file join $project_root "prj" "phine_vu9p_coralnpu"]]

set project_name "phine_vu9p_coralnpu"
set xpr_path     [file join $project_dir "${project_name}.xpr"]

set rtl_dir            [file join $project_root "rtl"]
set constraints_dir    [file join $project_root "constraints"]
set add_sources_script [file join $script_dir "add_vivado_sources.tcl"]

if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

puts "============================================================"
puts "PHINE PD-VU9P-LSI SOLO CoralNPU Vivado project setup"
puts "Script directory : $script_dir"
puts "Project root     : $project_root"
puts "Project output   : $project_dir"
puts "RTL directory    : $rtl_dir"
puts "XDC directory    : $constraints_dir"
puts "Source script    : $add_sources_script"
puts "Project name     : $project_name"
puts "FPGA part        : $fpga_part"
puts "============================================================"

if {![file isdirectory $rtl_dir]} {
  error "Missing RTL directory: $rtl_dir"
}

if {![file isdirectory $constraints_dir]} {
  error "Missing constraints directory: $constraints_dir"
}

if {![file exists $add_sources_script]} {
  error "Missing source collection script: $add_sources_script"
}

file mkdir $project_dir

if {[file exists $xpr_path]} {
  puts "Opening existing Vivado project: $xpr_path"
  open_project $xpr_path
} else {
  puts "Creating new Vivado project under: $project_dir"
  create_project $project_name $project_dir -part $fpga_part
}

set_property target_language Verilog [current_project]
set_property default_lib work [current_project]

puts "Running source collection script: $add_sources_script"
source $add_sources_script

puts "============================================================"
puts "Vivado project setup completed"
puts "Project file: $xpr_path"
puts "============================================================"
