# ============================================================
# PHINE PD-VU9P-LSI SOLO OOC module registry
# ============================================================
#
# This file is the single place that records which design blocks are handled
# through out-of-context synthesis and DCP linking.
#
# Status values:
#   enabled
#     The OOC block has scripts, a DCP output, a synthesis stub, and a known
#     cell path in the top-level netlist. run_vivado_impl.tcl will require it
#     and link it with read_checkpoint -cell.
#
#   planned
#     The block is a candidate for a future OOC split, but is not yet linked
#     by the implementation flow. It is recorded here so the partition plan is
#     explicit and can be extended without changing the naming convention.
#
#   top_rtl
#     The block intentionally remains in the top-level RTL synthesis task.

proc phine_vu9p_ooc_modules {project_root} {
  set prj_dir [file join $project_root "prj"]

  set modules [list]

  lappend modules [dict create \
    name        "coralnpu_chisel_subsystem" \
    status      "enabled" \
    top         "CoralNPUChiselSubsystem" \
    source      [file join $project_root "rtl" "generated" "CoralNPUChiselSubsystem.sv"] \
    script_dir  [file join $project_root "scripts" "ooc_coralnpu_chisel_subsystem"] \
    project_dir [file join $prj_dir "ooc_coralnpu_chisel_subsystem"] \
    dcp         [file join $prj_dir "ooc_coralnpu_chisel_subsystem" "dcp" "coralnpu_chisel_subsystem.dcp"] \
    stub        [file join $prj_dir "ooc_coralnpu_chisel_subsystem" "stubs" "CoralNPUChiselSubsystem_stub.v"] \
    cell        "i_coralnpu_soc/i_chisel_subsystem" \
    purpose     "Large generated CoralNPU subsystem containing RVV, matrix core, scalar core, and generated interconnect logic." \
  ]

  lappend modules [dict create \
    name        "isp_subsystem" \
    status      "enabled" \
    top         "isp_wrapper" \
    source      [file join $project_root "rtl" "ip" "ispyocto_wrapper" "isp_wrapper.sv"] \
    script_dir  [file join $project_root "scripts" "ooc_isp_subsystem"] \
    project_dir [file join $prj_dir "ooc_isp_subsystem"] \
    dcp         [file join $prj_dir "ooc_isp_subsystem" "dcp" "isp_subsystem.dcp"] \
    stub        [file join $prj_dir "ooc_isp_subsystem" "stubs" "isp_wrapper_stub.v"] \
    cell        "i_coralnpu_soc/u_isp" \
    purpose     "ISP wrapper and ISPYocto RTL synthesized as a standalone DCP, then linked into the SoC cell u_isp." \
  ]

  lappend modules [dict create \
    name        "board_soc_shell" \
    status      "top_rtl" \
    top         "chip_phine_vu9p" \
    source      [file join $project_root "rtl" "board" "chip_phine_vu9p.sv"] \
    script_dir  [file join $project_root "scripts" "project"] \
    project_dir [file join $prj_dir "phine_vu9p_coralnpu"] \
    dcp         "" \
    stub        "" \
    cell        "" \
    purpose     "Board wrapper, clocks, reset, ROM wiring, UART sideband, and SoC shell remain in top-level RTL synthesis." \
  ]

  return $modules
}

proc phine_vu9p_enabled_ooc_modules {project_root} {
  set enabled [list]
  foreach module [phine_vu9p_ooc_modules $project_root] {
    if {[dict get $module status] eq "enabled"} {
      lappend enabled $module
    }
  }
  return $enabled
}

proc phine_vu9p_print_ooc_modules {project_root} {
  puts "PHINE OOC module registry:"
  foreach module [phine_vu9p_ooc_modules $project_root] {
    puts "  [dict get $module name]"
    puts "    status : [dict get $module status]"
    puts "    top    : [dict get $module top]"
    puts "    cell   : [dict get $module cell]"
    puts "    purpose: [dict get $module purpose]"
  }
}
