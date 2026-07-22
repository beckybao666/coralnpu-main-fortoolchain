# ============================================================
# PHINE VU9P OOC synthesis: CoralNPUChiselSubsystem
# ============================================================
#
# Usage from phine_vu9p:
#   vivado -mode batch -source scripts/ooc_coralnpu_chisel_subsystem/run_ooc_synth.tcl
#
# Outputs:
#   prj/ooc_coralnpu_chisel_subsystem/dcp/coralnpu_chisel_subsystem.dcp
#   prj/ooc_coralnpu_chisel_subsystem/stubs/CoralNPUChiselSubsystem_stub.v
#   prj/ooc_coralnpu_chisel_subsystem/logs/*.rpt

set_param general.maxThreads 1

set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".." ".."]]

set project_dir  [file normalize [file join $project_root "prj" "ooc_coralnpu_chisel_subsystem"]]
set logs_dir     [file join $project_dir "logs"]
set dcp_dir      [file join $project_dir "dcp"]
set stubs_dir    [file join $project_dir "stubs"]

set project_name "ooc_coralnpu_chisel_subsystem"
set xpr_path     [file join $project_dir "${project_name}.xpr"]
set top_name     "CoralNPUChiselSubsystem"

set dcp_path      [file join $dcp_dir "coralnpu_chisel_subsystem.dcp"]
set stub_path     [file join $stubs_dir "CoralNPUChiselSubsystem_stub.v"]
set util_rpt      [file join $logs_dir "utilization.rpt"]
set util_hier_rpt [file join $logs_dir "utilization_hierarchical.rpt"]
set synth_rpt     [file join $logs_dir "synth.rpt"]

if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

if {![file exists $xpr_path]} {
  error "Missing OOC project: $xpr_path\nRun scripts/ooc_coralnpu_chisel_subsystem/create_ooc_project.tcl first."
}

file mkdir $logs_dir
file mkdir $dcp_dir
file mkdir $stubs_dir

puts "============================================================"
puts "PHINE VU9P CoralNPUChiselSubsystem OOC synthesis"
puts "Project file : $xpr_path"
puts "DCP          : $dcp_path"
puts "Stub         : $stub_path"
puts "FPGA part    : $fpga_part"
puts "============================================================"

open_project $xpr_path
update_compile_order -fileset sources_1

synth_design \
  -top $top_name \
  -part $fpga_part \
  -mode out_of_context \
  -flatten_hierarchy none \
  -directive RuntimeOptimized \
  -no_lc

report_utilization -file $util_rpt
report_utilization -hierarchical -file $util_hier_rpt
report_synth -file $synth_rpt
write_checkpoint -force $dcp_path
write_verilog -force -mode synth_stub $stub_path

puts "============================================================"
puts "OOC synthesis completed"
puts "DCP              : $dcp_path"
puts "Stub             : $stub_path"
puts "Util report      : $util_rpt"
puts "Hier util report : $util_hier_rpt"
puts "Synth report     : $synth_rpt"
puts "============================================================"

close_project
exit
