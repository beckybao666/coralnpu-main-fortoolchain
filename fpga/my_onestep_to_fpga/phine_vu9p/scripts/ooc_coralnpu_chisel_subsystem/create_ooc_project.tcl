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

set chisel_dir         [file join $project_root "chisel_gen"]
set chisel_verilog_dir [file join $chisel_dir "hdl" "verilog"]
set rvv_dir            [file join $chisel_verilog_dir "rvv"]
set rvv_inc_dir        [file join $rvv_dir "inc"]
set rvv_common_dir     [file join $rvv_dir "common"]
set rvv_design_dir     [file join $rvv_dir "design"]
set matrix_dir         [file join $chisel_verilog_dir "matrix"]
set matrix_design_dir  [file join $matrix_dir "design"]
set matrix_design_pe_dir [file join $matrix_design_dir "PE"]
set matrix_pe_dir      [file join $matrix_dir "pe"]

if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

proc phine_ooc_add_include_dirs {dir_list} {
  set existing [get_property include_dirs [get_filesets sources_1]]
  foreach dir $dir_list {
    set normalized [file normalize $dir]
    if {[file isdirectory $normalized] && [lsearch -exact $existing $normalized] < 0} {
      lappend existing $normalized
    }
  }
  set_property include_dirs $existing [get_filesets sources_1]
}

proc phine_ooc_add_defines {define_list} {
  set existing [get_property verilog_define [get_filesets sources_1]]
  foreach define $define_list {
    if {[lsearch -exact $existing $define] < 0} {
      lappend existing $define
    }
  }
  set_property verilog_define $existing [get_filesets sources_1]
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

phine_ooc_add_include_dirs [list \
  $chisel_dir \
  $chisel_verilog_dir \
  $rvv_inc_dir \
  $rvv_common_dir \
  $rvv_design_dir \
  $matrix_design_dir \
  $matrix_design_pe_dir \
  $matrix_pe_dir \
]

phine_ooc_add_defines [list \
  USE_GENERIC \
  FPGA \
  FPGA_XILINX \
  TB_SUPPORT \
  VLEN_128 \
  ZVE32F_ON \
  SYNTHESIS \
]

set_property top $top_name [get_filesets sources_1]
set_property generic {} [get_filesets sources_1]
update_compile_order -fileset sources_1

puts "============================================================"
puts "OOC project ready"
puts "Next: vivado -mode batch -source scripts/ooc_coralnpu_chisel_subsystem/run_ooc_synth.tcl"
puts "============================================================"

close_project
exit

