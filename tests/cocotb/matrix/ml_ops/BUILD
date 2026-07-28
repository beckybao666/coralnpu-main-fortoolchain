# Copyright 2026

# 复用原工程裸机程序构建规则。这个规则会选中 Coral NPU 的 RISC-V
# toolchain/platform，把 C++ 源码链接成能被 Fixture.load_elf_and_lookup_symbols()
# 加载的 ELF。
load("//rules:coralnpu_v2.bzl", "coralnpu_v2_binary")

coralnpu_v2_binary(
    name = "matrix_instr_step",
    srcs = [
        "matrix_instr_encoding.h",
        "matrix_instr_step_runner.cc",
        "matrix_instr_steps.cc",
    ],
    # runner.cc 使用 cycle_counter_reset()/mcycle_read()，这些 helper 来自 sw/utils。
    hdrs = [
        "matrix_instr_asm.h",
        "//sw/utils:utils.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_instr_accum",
    srcs = [
        "matrix_instr_accum_encoding.h",
        "matrix_instr_accum_runner.cc",
        "matrix_instr_accum_steps.cc",
    ],
    hdrs = [
        "matrix_instr_asm.h",
        "//sw/utils:utils.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_instr_sequence",
    srcs = [
        "matrix_instr_sequence_encoding.h",
        "matrix_instr_sequence_runner.cc",
        "matrix_instr_sequence_steps.cc",
    ],
    hdrs = [
        "matrix_instr_asm.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_frontdoor_data_path",
    srcs = [
        "matrix_frontdoor_data_path.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
    linker_script = "matrix_frontdoor_data_path.ld",
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_zrf_dtc",
    srcs = [
        "matrix_lsu_load_zrf_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_za_ld1w_dtc",
    srcs = [
        "matrix_lsu_load_za_ld1w_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_za_sequence_dtc",
    srcs = [
        "matrix_lsu_load_za_sequence_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_store_za_sequence_dtc",
    srcs = [
        "matrix_lsu_store_za_sequence_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_store_zrf_prf_sequence_dtc",
    srcs = [
        "matrix_lsu_store_zrf_prf_sequence_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_za_backpressure_dtc",
    srcs = [
        "matrix_lsu_load_za_backpressure_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_zrf_sequence_dtc",
    srcs = [
        "matrix_lsu_load_zrf_sequence_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_zld1_sequence_dtc",
    srcs = [
        "matrix_lsu_load_zld1_sequence_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_prf_sequence_dtc",
    srcs = [
        "matrix_lsu_load_prf_sequence_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_mixed_load_hazard_dtc",
    srcs = [
        "matrix_lsu_mixed_load_hazard_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_lsu_load_zrf_protocol_fault_dtc",
    srcs = [
        "matrix_lsu_load_zrf_protocol_fault_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_gemm_fmopa_dtc",
    srcs = [
        "matrix_gemm_fmopa_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

filegroup(
    name = "matrix_mlop_tests",
    srcs = [
        # tests/cocotb/BUILD 会把这个 filegroup 放进 data，
        # Python testbench 再通过 Bazel runfiles 定位这个 ELF。
        ":matrix_instr_step.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_frontdoor_tests",
    srcs = [
        ":matrix_frontdoor_data_path.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_zrf_dtc_tests",
    srcs = [
        ":matrix_lsu_load_zrf_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_za_ld1w_dtc_tests",
    srcs = [
        ":matrix_lsu_load_za_ld1w_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_za_sequence_dtc_tests",
    srcs = [
        ":matrix_lsu_load_za_sequence_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_store_za_sequence_dtc_tests",
    srcs = [
        ":matrix_lsu_store_za_sequence_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_store_zrf_prf_sequence_dtc_tests",
    srcs = [
        ":matrix_lsu_store_zrf_prf_sequence_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_za_backpressure_dtc_tests",
    srcs = [
        ":matrix_lsu_load_za_backpressure_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_zrf_sequence_dtc_tests",
    srcs = [
        ":matrix_lsu_load_zrf_sequence_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_zld1_sequence_dtc_tests",
    srcs = [
        ":matrix_lsu_load_zld1_sequence_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_prf_sequence_dtc_tests",
    srcs = [
        ":matrix_lsu_load_prf_sequence_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_mixed_load_hazard_dtc_tests",
    srcs = [
        ":matrix_lsu_mixed_load_hazard_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_lsu_load_zrf_protocol_fault_dtc_tests",
    srcs = [
        ":matrix_lsu_load_zrf_protocol_fault_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_gemm_fmopa_dtc_tests",
    srcs = [
        ":matrix_gemm_fmopa_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_mlop_accum_tests",
    srcs = [
        ":matrix_instr_accum.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_mlop_sequence_tests",
    srcs = [
        ":matrix_instr_sequence.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

coralnpu_v2_binary(
    name = "matrix_compute_lsu_stage1_trace_dtc",
    srcs = [
        "matrix_compute_lsu_stage1_trace_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

filegroup(
    name = "matrix_compute_lsu_stage1_trace_dtc_tests",
    srcs = [
        ":matrix_compute_lsu_stage1_trace_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

coralnpu_v2_binary(
    name = "matrix_compute_lsu_stage2_raw_dtc",
    srcs = [
        "matrix_compute_lsu_stage2_raw_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

filegroup(
    name = "matrix_compute_lsu_stage2_raw_dtc_tests",
    srcs = [
        ":matrix_compute_lsu_stage2_raw_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

coralnpu_v2_binary(
    name = "matrix_compute_lsu_stage3_waw_war_dtc",
    srcs = [
        "matrix_compute_lsu_stage3_waw_war_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

filegroup(
    name = "matrix_compute_lsu_stage3_waw_war_dtc_tests",
    srcs = [
        ":matrix_compute_lsu_stage3_waw_war_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

coralnpu_v2_binary(
    name = "matrix_compute_lsu_stage6_mixed_dtc",
    srcs = [
        "matrix_compute_lsu_stage6_mixed_dtc.cc",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

coralnpu_v2_binary(
    name = "matrix_compute_lsu_instruction_coverage_dtc",
    srcs = [
        "matrix_compute_lsu_instruction_coverage_dtc.cc",
        "matrix_instr_encoding.h",
    ],
    hdrs = [
        "matrix_frontdoor_encoding.h",
    ],
)

filegroup(
    name = "matrix_compute_lsu_stage6_mixed_dtc_tests",
    srcs = [
        ":matrix_compute_lsu_stage6_mixed_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)

filegroup(
    name = "matrix_compute_lsu_instruction_coverage_dtc_tests",
    srcs = [
        ":matrix_compute_lsu_instruction_coverage_dtc.elf",
    ],
    visibility = ["//tests/cocotb:__pkg__"],
)
