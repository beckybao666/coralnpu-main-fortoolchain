# PHINE VU9P Scripts

`scripts/` is organized by flow stage. Keep new scripts inside the matching
subdirectory instead of adding more top-level script files.

## Directory Map

- `bazel/`
  - Chisel/Bazel generation and offline repository input handling.
  - Main entry: `bazel/linux_generate_chisel_subsystem.sh`

- `software/`
  - Minimal bare-metal software image generation.
  - Main entry: `software/build_uart_smoke.sh`

- `project/`
  - Vivado project creation and source collection.
  - Main entries: `project/create_vivado_project.tcl`,
    `project/add_vivado_sources.tcl`

- `ooc_flow/`
  - OOC module registry shared by implementation scripts.
  - Main entry: `ooc_flow/ooc_modules.tcl`

- `ooc_coralnpu_chisel_subsystem/`
  - Enabled OOC task for `CoralNPUChiselSubsystem`.
  - Main entries: `create_ooc_project.tcl`, `run_ooc_synth.tcl`

- `ooc_isp_subsystem/`
  - Enabled OOC task for `isp_wrapper` and the ISPYocto RTL below it.
  - Main entries: `create_ooc_project.tcl`, `run_ooc_synth.tcl`

- `impl/`
  - Top-level DCP link, opt, place, route, reports, and optional bitstream.
  - Main entry: `impl/run_vivado_impl.tcl`

- `program/`
  - Hardware Manager programming.
  - Main entry: `program/program_phine_vu9p.tcl`

## Current OOC Policy

The current executable OOC flow has two enabled subtasks:

```text
CoralNPUChiselSubsystem
isp_wrapper
```

They are synthesized by their own `run_ooc_synth.tcl` scripts, then linked
into the top-level netlist by `impl/run_vivado_impl.tcl` through the cell paths
recorded in `ooc_flow/ooc_modules.tcl`.

Candidate future OOC splits must first be added to `ooc_flow/ooc_modules.tcl`
with `status = planned`. They should be promoted to `enabled` only after the
standalone source closure, generated stub, DCP output, and top-level cell path
have all been verified.
