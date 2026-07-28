# Copyright 2025 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

load("@coralnpu_hw//third_party/python:requirements.bzl", "requirement")
load("@rules_pkg//:pkg.bzl", "pkg_zip")
load("@rules_python//python:defs.bzl", "py_library")
load("//rules:coco_tb.bzl", "cocotb_test_suite", "verilator_cocotb_model")
load("//rules:coralnpu_v2.bzl", "coralnpu_v2_binary")
load("//rules:utils.bzl", "template_rule")
load(
    "//tests/cocotb:build_defs.bzl",
    "VCS_BUILD_ARGS",
    "VCS_DEFINES",
    "VCS_TEST_ARGS",
    "VERILATOR_BUILD_ARGS",
)
load("//tests/cocotb:wfi_targets.bzl", "get_wfi_slot_targets")

package(default_visibility = ["//visibility:public"])

COCOTB_TEST_BINARY_TARGETS = glob(["**/*.elf"]) + glob(["**/*.o"]) + [
    ":align_test.elf",
    ":frm_test.elf",
    ":float_csr_interlock_test.elf",
    ":finish_txn_before_halt.elf",
    ":math.elf",
    ":stress_test.elf",
    ":unreachable_prefetch_fault.elf",
    ":vector_store_fault.elf",
    ":wfi_slot_0.elf",
    ":wfi_slot_1.elf",
    ":wfi_slot_2.elf",
    ":wfi_slot_3.elf",
    ":zfbfmin_test.elf",
    "//tests/cocotb/coralnpu_isa:coralnpu_isa_tests",
    "//tests/cocotb/exceptions:elf_files",
    "//third_party/riscv-tests:all_files",
]

VCS_COMMON_DATA = [
    ":coverage_exclude.cfg",
    ":xprop.cfg",
    "//hdl/verilog:dpi_files",
]

verilator_cocotb_model(
    name = "core_mini_axi_model",
    cflags = VERILATOR_BUILD_ARGS,
    hdl_toplevel = "CoreMiniAxi",
    trace = False,
    verilog_source = "//hdl/chisel/src/coralnpu:CoreMiniAxi.sv",
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

verilator_cocotb_model(
    name = "rvv_core_mini_axi_model",
    cflags = VERILATOR_BUILD_ARGS,
    hdl_toplevel = "RvvCoreMiniAxi",
    trace = False,
    verilog_source = "//hdl/chisel/src/coralnpu:RvvCoreMiniAxi.sv",
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

verilator_cocotb_model(
    name = "matrix_rvv_core_mini_axi_model",
    cflags = VERILATOR_BUILD_ARGS + [
        "-Wno-TIMESCALEMOD",
        "-Wno-PINMISSING",
    ],
    hdl_toplevel = "MatrixRvvCoreMiniAxi",
    vlt_tpl = ":matrix_public.vlt.tpl",
    # trace=True keeps waveform capability in the matrix bring-up model.
    # This is the main matrix smoke path, not a failure-only fallback.
    trace = False,
    verilog_source = "//hdl/chisel/src/coralnpu:MatrixRvvCoreMiniAxi.sv",
    verilog_sources = [
        "//hdl/verilog/matrix/design:PE/Macro_Definition.v",
    ],
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

verilator_cocotb_model(
    name = "matrix_rvv_core_mini_axi_waves_model",
    cflags = VERILATOR_BUILD_ARGS + [
        "-Wno-TIMESCALEMOD",
        "-Wno-PINMISSING",
    ],
    hdl_toplevel = "MatrixRvvCoreMiniAxi",
    vlt_tpl = ":matrix_public.vlt.tpl",
    trace = True,
    verilog_source = "//hdl/chisel/src/coralnpu:MatrixRvvCoreMiniAxi.sv",
    verilog_sources = [
        "//hdl/verilog/matrix/design:PE/Macro_Definition.v",
    ],
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

verilator_cocotb_model(
    name = "matrix_rvv_core_mini_highmem_axi_model",
    cflags = VERILATOR_BUILD_ARGS + [
        "-Wno-TIMESCALEMOD",
        "-Wno-PINMISSING",
    ],
    hdl_toplevel = "MatrixRvvCoreMiniHighmemAxi",
    vlt_tpl = ":matrix_public.vlt.tpl",
    trace = False,
    verilog_source = "//hdl/chisel/src/coralnpu:MatrixRvvCoreMiniHighmemAxi.sv",
    verilog_sources = [
        "//hdl/verilog/matrix/design:PE/Macro_Definition.v",
    ],
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

verilator_cocotb_model(
    name = "rvv_core_mini_highmem_axi_model",
    cflags = VERILATOR_BUILD_ARGS,
    hdl_toplevel = "RvvCoreMiniHighmemAxi",
    trace = False,
    verilog_source = "//hdl/chisel/src/coralnpu:RvvCoreMiniHighmemAxi.sv",
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

verilator_cocotb_model(
    name = "rvv_core_mini_itcm512kb_dtcm512kb_axi_model",
    cflags = VERILATOR_BUILD_ARGS,
    hdl_toplevel = "RvvCoreMini_ITCM512KB_DTCM512KBAxi",
    trace = False,
    verilog_source = "//hdl/chisel/src/coralnpu:RvvCoreMini_ITCM512KB_DTCM512KBAxi.sv",
    deps = [
        "//hdl/verilog:sram_backdoor",
    ],
)

# BEGIN_TESTCASES_FOR_core_mini_axi_sim_cocotb
CORE_MINI_AXI_SIM_TESTCASES = [
    ("core_mini_axi_basic_write_read_memory", "large"),
    "core_mini_axi_run_wfi_in_all_slots",
    "core_mini_axi_slow_bready",
    "core_mini_axi_write_read_memory_stress_test",
    "core_mini_axi_master_write_alignment",
    "core_mini_axi_finish_txn_before_halt_test",
    "core_mini_axi_riscv_tests",
    "core_mini_axi_riscv_dv",
    "core_mini_axi_csr_test",
    "core_mini_axi_exceptions_test",
    "core_mini_axi_coralnpu_isa_test",
    ("core_mini_axi_rand_instr_test", "large"),
    ("core_mini_axi_burst_types_test", "large"),
    "core_mini_axi_float_csr_test",
    "unreachable_prefetch_fault",
    "core_mini_axi_frm_test",
    "core_mini_axi_backdoor_load_test",
]
# END_TESTCASES_FOR_core_mini_axi_sim_cocotb

# BEGIN_TESTCASES_FOR_rvv_core_mini_axi_sim_cocotb
RVV_CORE_MINI_AXI_SIM_TESTCASES = [
    ("core_mini_axi_basic_write_read_memory", "enormous"),
    "core_mini_axi_run_wfi_in_all_slots",
    "core_mini_axi_slow_bready",
    "core_mini_axi_write_read_memory_stress_test",
    "core_mini_axi_master_write_alignment",
    "core_mini_axi_finish_txn_before_halt_test",
    "core_mini_axi_riscv_tests",
    "core_mini_axi_riscv_dv",
    ("core_mini_axi_csr_test", "large"),
    "core_mini_axi_exceptions_test",
    "rvv_exceptions_test",
    "core_mini_axi_coralnpu_isa_test",
    ("core_mini_axi_rand_instr_test", "large"),
    ("core_mini_axi_burst_types_test", "large"),
    "core_mini_axi_float_csr_test",
    "unreachable_prefetch_fault",
    "core_mini_axi_frm_test",
    "core_mini_axi_backdoor_load_test",
]
# END_TESTCASES_FOR_rvv_core_mini_axi_sim_cocotb

# Matrix+RVV 椤跺眰鍏堝鐢ㄥ畬鏁?CoreMini/RVV 鍐掔儫鐢ㄤ緥锛岀‘璁?256-bit AXI/LSU
# 閰嶇疆涓嬬殑鍙栨寚銆丏Bus銆丷VV 鍜岀煩闃垫牳鎸傝浇璺緞閮借兘琚畬鏁翠緥鍖栥€?MATRIX_RVV_CORE_MINI_AXI_SIM_TESTCASES = RVV_CORE_MINI_AXI_SIM_TESTCASES

MATRIX_RVV_CORE_MINI_AXI_SIM_TESTCASES = RVV_CORE_MINI_AXI_SIM_TESTCASES

CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS = {
    "waves": False,
    "seed": "42",
    "test_module": ["core_mini_axi_sim.py"],
    "deps": [
        "//coralnpu_test_utils:core_mini_axi_sim_interface",
        "//coralnpu_test_utils:sim_test_fixture",
        requirement("tqdm"),
        "@bazel_tools//tools/python/runfiles",
    ],
    "data": COCOTB_TEST_BINARY_TARGETS,
    "size": "enormous",
}

template_rule(
    cocotb_test_suite,
    {
        "core_mini_axi_sim_cocotb": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "CoreMiniAxi",
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:core_mini_axi_cc_library_verilog"],
            "verilator_model": ":core_mini_axi_model",
            "testcases": CORE_MINI_AXI_SIM_TESTCASES,
            "testcases_vname": "CORE_MINI_AXI_SIM_TESTCASES",
        },
        "rvv_core_mini_axi_sim_cocotb": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "RvvCoreMiniAxi",
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
            "verilator_model": ":rvv_core_mini_axi_model",
            "testcases": RVV_CORE_MINI_AXI_SIM_TESTCASES,
            "testcases_vname": "RVV_CORE_MINI_AXI_SIM_TESTCASES",
        },
        "matrix_rvv_core_mini_axi_sim_cocotb": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog"],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_RVV_CORE_MINI_AXI_SIM_TESTCASES,
            "testcases_vname": "MATRIX_RVV_CORE_MINI_AXI_SIM_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

MATRIX_NN_MOBILENET_TFLM_TESTCASES = [
    ("core_mini_matrix_nn_mobilenet_tflm_boot", "enormous"),
    ("core_mini_matrix_nn_mobilenet_tflm_layer0_tile", "enormous"),
    ("core_mini_matrix_nn_mobilenet_tflm_layer0_full", "enormous"),
    ("core_mini_matrix_nn_mobilenet_tflm_depthwise_layer1", "enormous"),
    ("core_mini_matrix_nn_mobilenet_tflm_full", "enormous"),
]

coralnpu_v2_binary(
    name = "matrix_nn_mobilenet_tflm_runner",
    srcs = [
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_runner.cc",
    ],
    hdrs = [
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_encoding.h",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.h",
    ],
    dtcm_size_kbytes = 1024,
    itcm_size_kbytes = 1024,
    deps = [
        "//tests/cocotb/tutorial/tfmicro:mobilenet_v1_025_224_int8_dummy_lib",
        "@tflite_micro//tensorflow/lite/kernels/internal:common",
        "@tflite_micro//tensorflow/lite/micro:micro_framework",
        "@tflite_micro//tensorflow/lite/micro:micro_log",
        "@tflite_micro//tensorflow/lite/micro:op_resolvers",
        "@tflite_micro//tensorflow/lite/micro:system_setup",
    ],
)

cc_binary(
    name = "matrix_nn_mobilenet_tflm_golden",
    srcs = [
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_golden.cc",
    ],
    deps = [
        "//tests/cocotb/tutorial/tfmicro:mobilenet_v1_025_224_int8_dummy_lib",
        "@tflite_micro//tensorflow/lite/kernels/internal:common",
        "@tflite_micro//tensorflow/lite/micro:micro_framework",
        "@tflite_micro//tensorflow/lite/micro:op_resolvers",
        "@tflite_micro//tensorflow/lite/micro:system_setup",
    ],
)

py_library(
    name = "matrix_nn_mobilenet_py",
    srcs = [
        "matrix/__init__.py",
        "matrix/matrix_nn/__init__.py",
        "matrix/matrix_nn/mobilenet/__init__.py",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_backdoor.py",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_descriptor.py",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_golden.py",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_manifest.py",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_pack.py",
        "matrix/matrix_nn/mobilenet/matrix_nn_tflm_testbench.py",
        "matrix_nn_mobilenet_tflm_cocotb_test.py",
    ],
    deps = [
        "//coralnpu_test_utils:core_mini_axi_sim_interface",
        "//coralnpu_test_utils:sim_test_fixture",
        "@bazel_tools//tools/python/runfiles",
        requirement("numpy"),
    ],
    data = [
        ":matrix_nn_mobilenet_tflm_golden",
        ":matrix_nn_mobilenet_tflm_runner.elf",
        "//tests/cocotb/tutorial/tfmicro:mobilenet_v1_025_224_int8_dummy_tflite",
    ],
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_nn_mobilenet_tflm_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniHighmemAxi",
                waves = False,
                test_module = ["matrix_nn_mobilenet_tflm_cocotb_test.py"],
                deps = [
                    ":matrix_nn_mobilenet_py",
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    ":matrix_nn_mobilenet_tflm_golden",
                    ":matrix_nn_mobilenet_tflm_runner.elf",
                    "//tests/cocotb/tutorial/tfmicro:mobilenet_v1_025_224_int8_dummy_tflite",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_highmem_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_highmem_axi_model",
            "testcases": MATRIX_NN_MOBILENET_TFLM_TESTCASES,
            "testcases_vname": "MATRIX_NN_MOBILENET_TFLM_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        ":matrix_nn_mobilenet_tflm_golden",
        ":matrix_nn_mobilenet_tflm_runner.elf",
        "//tests/cocotb/tutorial/tfmicro:mobilenet_v1_025_224_int8_dummy_tflite",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

MATRIX_COMPUTE_LSU_INSTRUCTION_COVERAGE_DTC_TESTCASES = [
    "core_mini_matrix_compute_lsu_instruction_coverage_group_00_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_01_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_02_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_03_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_04_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_05_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_06_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_07_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_08_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_09_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_10_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_11_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_12_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_13_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_14_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_15_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_16_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_17_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_18_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_19_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_20_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_21_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_22_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_23_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_24_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_25_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_26_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_27_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_28_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_29_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_30_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_31_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_32_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_33_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_34_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_35_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_36_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_37_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_38_dtc",
    "core_mini_matrix_compute_lsu_instruction_coverage_group_39_dtc",
]

template_rule(
    cocotb_test_suite,
    {
        "matrix_compute_lsu_instruction_coverage_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = [
                    "matrix_compute_lsu_instruction_coverage_cocotb_test.py",
                ],
                deps = [
                    ":matrix_pipeline_monitor",
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_instruction_coverage_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_COMPUTE_LSU_INSTRUCTION_COVERAGE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_COMPUTE_LSU_INSTRUCTION_COVERAGE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_instruction_coverage_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

MATRIX_COMPUTE_LSU_STAGE2_RAW_DTC_TESTCASES = [
    "core_mini_matrix_compute_lsu_stage2_raw_dtc",
]

template_rule(
    cocotb_test_suite,
    {
        "matrix_compute_lsu_stage2_raw_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = [
                    "matrix_compute_lsu_stage2_raw_dtc_cocotb_test.py",
                ],
                deps = [
                    ":matrix_pipeline_monitor",
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage2_raw_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_COMPUTE_LSU_STAGE2_RAW_DTC_TESTCASES,
            "testcases_vname": "MATRIX_COMPUTE_LSU_STAGE2_RAW_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage2_raw_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

MATRIX_COMPUTE_LSU_STAGE3_WAW_WAR_DTC_TESTCASES = [
    "core_mini_matrix_compute_lsu_stage3_waw_war_dtc",
]

template_rule(
    cocotb_test_suite,
    {
        "matrix_compute_lsu_stage3_waw_war_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = [
                    "matrix_compute_lsu_stage3_waw_war_dtc_cocotb_test.py",
                ],
                deps = [
                    ":matrix_pipeline_monitor",
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage3_waw_war_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_COMPUTE_LSU_STAGE3_WAW_WAR_DTC_TESTCASES,
            "testcases_vname": "MATRIX_COMPUTE_LSU_STAGE3_WAW_WAR_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage3_waw_war_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

MATRIX_COMPUTE_LSU_STAGE6_MIXED_DTC_TESTCASES = [
    "core_mini_matrix_compute_lsu_stage6_group_00_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_01_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_02_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_03_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_04_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_05_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_06_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_07_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_08_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_09_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_10_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_11_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_12_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_13_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_14_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_15_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_16_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_17_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_18_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_19_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_20_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_21_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_22_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_23_dtc",
    "core_mini_matrix_compute_lsu_stage6_group_24_dtc",
]

template_rule(
    cocotb_test_suite,
    {
        "matrix_compute_lsu_stage6_mixed_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = [
                    "matrix_compute_lsu_stage6_mixed_dtc_cocotb_test.py",
                ],
                deps = [
                    ":matrix_pipeline_monitor",
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage6_mixed_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_COMPUTE_LSU_STAGE6_MIXED_DTC_TESTCASES,
            "testcases_vname": "MATRIX_COMPUTE_LSU_STAGE6_MIXED_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage6_mixed_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

# BEGIN_TESTCASES_FOR_core_mini_axi_debug_cocotb
CORE_MINI_AXI_DEBUG_TESTCASES = [
    "core_mini_axi_debug_gdbserver",
    "core_mini_axi_debug_dmactive",
    "core_mini_axi_debug_probe_impl",
    "core_mini_axi_debug_ndmreset",
    "core_mini_axi_debug_halt_resume",
    "core_mini_axi_debug_hartsel",
    "core_mini_axi_debug_abstract_access_registers",
    "core_mini_axi_debug_abstract_access_nonexistent_register",
    "core_mini_axi_debug_single_step",
    "core_mini_axi_debug_breakpoint",
    "core_mini_axi_debug_scalar_registers",
]
# END_TESTCASES_FOR_core_mini_axi_debug_cocotb

# BEGIN_TESTCASES_FOR_rvv_assembly_cocotb_test
RVV_ASSEMBLY_TESTCASES = [
    "core_mini_rvv_load",
    "core_mini_rvv_add",
    "core_mini_vstart_store",
    "core_mini_vcsr_test",
    "core_mini_viota_test",
    "core_mini_vfirst_test",
    "core_mini_vcpop_exception_test",
    "core_mini_vcpop_test",
    "core_mini_vcompress_test",
    "core_mini_vmsbf_test",
    "core_mini_vmsof_test",
    "core_mini_vmsif_test",
    "core_mini_vill_test",
    "core_mini_vl_test",
    "vsetvl_test",
    "vslideup_test",
    "vslidedown_test",
    "vslide1up_test",
    "vslide1down_test",
]
# END_TESTCASES_FOR_rvv_assembly_cocotb_test

# BEGIN_TESTCASES_FOR_rvv_load_store_test
RVV_LOAD_STORE_TESTCASES = [
    "load_store_bits",
    "load_store_whole_register_test",
    "load_unit_masked",
    "load_unit_all_vtypes_test",
    ("load_strided_all_vtypes_test", "large"),
    "load8_index8",
    "load8_index8_seg",
    "load8_index16",
    ("load8_index16_seg", "large"),
    "load8_index32",
    ("load8_index32_seg", "large"),
    "load8_seg_unit",
    "load8_stride2_m1",
    "load8_stride2_m1_partial",
    "load8_stride2_mf4",
    "load16_index8",
    "load16_index8_seg",
    "load16_index16_seg",
    "load16_index32_seg",
    "load16_seg_unit",
    "load16_stride4_m1",
    "load16_stride4_m1_partial",
    "load16_stride4_mf2",
    "load32_index8",
    "load32_index8_seg",
    "load32_index16_seg",
    "load32_index32_seg",
    "load32_seg_unit",
    "load32_stride8_m1",
    "load32_stride8_m1_partial",
    "load_store8_unit_m2",
    "load_store16_unit_m2",
    "load_store32_unit_m2",
    "load8_segment2_stride6_m1",
    "load16_segment2_stride6_m1",
    "store_unit_masked",
    "store_unit_all_vtypes_test",
    ("store_strided_all_vtypes_test", "large"),
    "store8_index8",
    "store8_index8_seg",
    "store8_index16",
    "store8_index32",
    "store16_index8",
    "store16_index16",
    "store16_index32",
    "store32_index8",
    "store32_index16",
    "store32_index32",
    "store8_seg_unit",
    "store16_seg_unit",
    "store32_seg_unit",
    "load_store8_test",
]
# END_TESTCASES_FOR_rvv_load_store_test

# BEGIN_TESTCASES_FOR_rvv_arithmetic_cocotb_test
RVV_ARITHMETIC_TESTCASES = [
    "arithmetic_m1_vanilla_ops",
    "float32_arithmetic_m1_vanilla_ops",
    "reduction_m1_vanilla_ops",
    "float32_reduction_m1_vanilla_ops",
    "reduction_m1_failure_ops",
    "widen_math_ops_test_impl",
    "vnclip_test",
    "vnclip_vxsat_test",
    "vnclipu_test",
    "vnsra_test",
    "vnsrl_test",
    "ternary_op_vx",
    "comparison_op_vx",
    "comparison_op_vv",
    "carry_op_vx",
    "merge_op_vv",
    "widen_wide_math_ops_test",
    "extension_op_test",
    "immediate_op_test",
    "float_comparison_op",
    "float_misc_op",
    "float_convert_op",
    ("binary_op_vx", "large"),
]
# END_TESTCASES_FOR_rvv_arithmetic_cocotb_test

# BEGIN_TESTCASES_FOR_highmem_test
HIGHMEM_TESTCASES = [
    "core_mini_axi_run_wfi_in_all_slots_highmem",
    "core_mini_rvv_matmul_test",
    "core_mini_axi_basic_write_read_memory",
]
# END_TESTCASES_FOR_highmem_test

COCOTB_DEBUG_TEST_BINARY_TARGETS = [
    ":fptr.elf",
    ":loop.elf",
    ":math.elf",
    ":noop.elf",
    ":registers.elf",
]

CORE_MINI_AXI_DEBUG_COMMON_TEST_KWARGS = {
    "deps": [
        "//coralnpu_test_utils:core_mini_axi_sim_interface",
        "//coralnpu_test_utils:core_mini_axi_pyocd_gdbserver",
        "@bazel_tools//tools/python/runfiles",
    ],
    "waves": False,
    "seed": "42",
    "test_module": ["core_mini_axi_debug.py"],
    "data": COCOTB_DEBUG_TEST_BINARY_TARGETS,
    "default_testcase_size": "medium",
    "size": "medium",
}

template_rule(
    cocotb_test_suite,
    {
        "core_mini_axi_debug_cocotb": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_DEBUG_COMMON_TEST_KWARGS,
                hdl_toplevel = "CoreMiniAxi",
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:core_mini_axi_cc_library_verilog"],
            "verilator_model": ":core_mini_axi_model",
        },
        "rvv_core_mini_axi_debug_cocotb": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_DEBUG_COMMON_TEST_KWARGS,
                hdl_toplevel = "RvvCoreMiniAxi",
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
            "verilator_model": ":rvv_core_mini_axi_model",
        },
        "matrix_rvv_core_mini_axi_debug_cocotb": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_DEBUG_COMMON_TEST_KWARGS,
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog"],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    testcases = CORE_MINI_AXI_DEBUG_TESTCASES,
    testcases_vname = "CORE_MINI_AXI_DEBUG_TESTCASES",
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_DEBUG_TEST_BINARY_TARGETS + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

cocotb_test_suite(
    name = "rvv_assembly_cocotb_test",
    simulators = [
        "verilator",
        "vcs",
    ],
    testcases = RVV_ASSEMBLY_TESTCASES,
    testcases_vname = "RVV_ASSEMBLY_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_assembly_cocotb_test.py"],
        "deps": [
            "//coralnpu_test_utils:core_mini_axi_sim_interface",
            "//coralnpu_test_utils:rvv_type_util",
            "//coralnpu_test_utils:sim_test_fixture",
            requirement("tqdm"),
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": ["//tests/cocotb/rvv:rvv_assem_tests"],
        "default_testcase_size": "medium",
        "size": "medium",
    },
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = ["//tests/cocotb/rvv:rvv_assem_tests"] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
    vcs_verilog_sources = ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
    verilator_model = ":rvv_core_mini_axi_model",
)

coralnpu_v2_binary(
    name = "loop",
    srcs = [
        "loop.S",
    ],
)

coralnpu_v2_binary(
    name = "align_test",
    srcs = [
        "align_test.cc",
    ],
)

# Generate WFI targets for each slot (for elf generation)
template_rule(
    coralnpu_v2_binary,
    get_wfi_slot_targets(),
)

cocotb_test_suite(
    name = "rvv_highmem_tests",
    simulators = [
        "verilator",
    ],
    testcases = HIGHMEM_TESTCASES,
    testcases_vname = "HIGHMEM_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniHighmemAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_highmem_sim.py"],
        "deps": [
            "//coralnpu_test_utils:core_mini_axi_sim_interface",
            "//coralnpu_test_utils:sim_test_fixture",
            requirement("tqdm"),
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": [
            ":wfi_slot_0_highmem.elf",
            ":wfi_slot_1_highmem.elf",
            ":wfi_slot_2_highmem.elf",
            ":wfi_slot_3_highmem.elf",
            "//tests/cocotb/rvv/ml_ops:rvv_matmul_assembly_highmem.elf",
            "//tests/cocotb/rvv/ml_ops:rvv_matmul_highmem.elf",
        ],
        "size": "large",
    },
    verilator_model = ":rvv_core_mini_highmem_axi_model",
)

cocotb_test_suite(
    name = "rvv_itcm512kb_dtcm512kb_tests",
    simulators = [
        "verilator",
    ],
    testcases = [
        "core_mini_axi_run_wfi_in_all_slots_itcm512kb_dtcm512kb",
        "core_mini_rvv_matmul_test",
        "core_mini_axi_basic_write_read_memory",
    ],
    testcases_vname = "ITCM512KB_DTCM512KB_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMini_ITCM512KB_DTCM512KBAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_itcm512kb_dtcm512kb_sim.py"],
        "deps": [
            "//coralnpu_test_utils:core_mini_axi_sim_interface",
            "//coralnpu_test_utils:sim_test_fixture",
            requirement("tqdm"),
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": [
            ":wfi_slot_0_itcm512kb_dtcm512kb.elf",
            ":wfi_slot_1_itcm512kb_dtcm512kb.elf",
            ":wfi_slot_2_itcm512kb_dtcm512kb.elf",
            ":wfi_slot_3_itcm512kb_dtcm512kb.elf",
            "//tests/cocotb/rvv/ml_ops:rvv_matmul_assembly_itcm512kb_dtcm512kb.elf",
            "//tests/cocotb/rvv/ml_ops:rvv_matmul_itcm512kb_dtcm512kb.elf",
        ],
        "size": "large",
    },
    verilator_model = ":rvv_core_mini_itcm512kb_dtcm512kb_axi_model",
)

coralnpu_v2_binary(
    name = "finish_txn_before_halt",
    srcs = [
        "finish_txn_before_halt.cc",
    ],
)

coralnpu_v2_binary(
    name = "unreachable_prefetch_fault",
    srcs = [
        "unreachable_prefetch_fault.cc",
    ],
)

coralnpu_v2_binary(
    name = "stress_test",
    srcs = [
        "stress_test.cc",
    ],
)

coralnpu_v2_binary(
    name = "timer_interrupt_test",
    srcs = [
        "timer_interrupt_test.cc",
    ],
)

coralnpu_v2_binary(
    name = "software_interrupt_test",
    srcs = [
        "software_interrupt_test.cc",
    ],
)

coralnpu_v2_binary(
    name = "plic_test",
    srcs = [
        "plic_test.cc",
    ],
)

coralnpu_v2_binary(
    name = "float_csr_interlock_test",
    srcs = [
        "float_csr_interlock_test.S",
    ],
)

coralnpu_v2_binary(
    name = "frm_test",
    srcs = [
        "frm_test.cc",
    ],
    copts = [
        "-std=c++20",
    ],
)

coralnpu_v2_binary(
    name = "fptr",
    srcs = [
        "fptr.cc",
    ],
)

coralnpu_v2_binary(
    name = "math",
    srcs = [
        "math.cc",
    ],
)

coralnpu_v2_binary(
    name = "noop",
    srcs = [
        "noop.cc",
    ],
)

coralnpu_v2_binary(
    name = "mcycle_test",
    srcs = [
        "mcycle_test.cc",
    ],
)


# This test is used for baseline vector power analysis.
coralnpu_v2_binary(
    name = "nop_test",
    srcs = [
        "nop_test.cc",
    ],
)

coralnpu_v2_binary(
    name = "registers",
    srcs = [
        "registers.S",
    ],
)

coralnpu_v2_binary(
    name = "float_store",
    srcs = ["float_store.cc"],
)

coralnpu_v2_binary(
    name = "vector_store",
    srcs = ["vector_store.cc"],
)

coralnpu_v2_binary(
    name = "vector_store_fault",
    srcs = ["vector_store_fault.cc"],
)

cocotb_test_suite(
    name = "rvv_load_store_test",
    simulators = [
        "verilator",
        "vcs",
    ],
    testcases = RVV_LOAD_STORE_TESTCASES,
    testcases_vname = "RVV_LOAD_STORE_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_load_store_test.py"],
        "deps": [
            "//coralnpu_test_utils:rvv_type_util",
            "//coralnpu_test_utils:sim_test_fixture",
            "@bazel_tools//tools/python/runfiles",
            requirement("tqdm"),
        ],
        "data": ["//tests/cocotb/rvv/load_store:rvv_load_store_tests"],
        "default_testcase_size": "medium",
        "size": "enormous",
    },
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = ["//tests/cocotb/rvv/load_store:rvv_load_store_tests"] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
    vcs_verilog_sources = ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
    verilator_model = ":rvv_core_mini_axi_model",
)

cocotb_test_suite(
    name = "rvv_arithmetic_cocotb_test",
    simulators = [
        "verilator",
        "vcs",
    ],
    testcases = RVV_ARITHMETIC_TESTCASES,
    testcases_vname = "RVV_ARITHMETIC_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_arithmetic_cocotb_test.py"],
        "deps": [
            "//coralnpu_test_utils:sim_test_fixture",
            "@bazel_tools//tools/python/runfiles",
            requirement("tqdm"),
        ],
        "data": [
            "//tests/cocotb/rvv/arithmetics:rvv_arith_tests",
        ],
        "default_testcase_size": "medium",
        "size": "large",
    },
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = ["//tests/cocotb/rvv/arithmetics:rvv_arith_tests"] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
    vcs_verilog_sources = ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
    verilator_model = ":rvv_core_mini_axi_model",
)

pkg_zip(
    name = "rvv_test_binaries",
    srcs = [
        "//tests/cocotb/rvv/arithmetics:rvv_arith_tests",
        "//tests/cocotb/rvv/load_store:rvv_load_store_tests",
    ],
)

# BEGIN_TESTCASES_FOR_rvv_ml_ops_cocotb_test
RVV_ML_OPS_TESTCASES = [
    "core_mini_rvv_matmul_c_test",
    "core_mini_rvv_matmul_asm_test",
    "core_mini_rvv_float_matmul_c_test",
    "core_mini_rvv_float_matmul_asm_test",
    "core_mini_rvv_float_matmul_optimized_c_test",
]
# END_TESTCASES_FOR_rvv_ml_ops_cocotb_test

cocotb_test_suite(
    name = "rvv_ml_ops_cocotb_test",
    simulators = [
        "verilator",
        "vcs",
    ],
    testcases = RVV_ML_OPS_TESTCASES,
    testcases_vname = "RVV_ML_OPS_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_ml_ops_cocotb_test.py"],
        "deps": [
            "//coralnpu_test_utils:sim_test_fixture",
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": ["//tests/cocotb/rvv/ml_ops:rvv_mlop_tests"],
        "size": "enormous",
    },
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = ["//tests/cocotb/rvv/ml_ops:rvv_mlop_tests"] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
    vcs_verilog_sources = ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
    verilator_model = ":rvv_core_mini_axi_model",
)


MATRIX_ML_OPS_TESTCASES = [
    "core_mini_matrix_instr_step_smoke",
]

MATRIX_ML_OPS_SEQUENCE_TESTCASES = [
    "core_mini_matrix_instr_sequence_smoke",
]

MATRIX_ML_OPS_ACCUM_TESTCASES = [
    "core_mini_matrix_instr_accumulate_sequence_smoke",
]

MATRIX_FRONTDOOR_TESTCASES = [
    "core_mini_matrix_frontdoor_data_path_smoke",
]

MATRIX_LSU_LOAD_ZRF_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_zrf_dtc_smoke",
]

MATRIX_LSU_LOAD_ZA_LD1W_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_za_ld1w_dtc_smoke",
]

MATRIX_LSU_LOAD_ZA_SEQUENCE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_za_sequence_dtc",
]

MATRIX_LSU_STORE_ZA_SEQUENCE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_store_za_sequence_dtc",
]

MATRIX_LSU_STORE_ZRF_PRF_SEQUENCE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_store_zrf_prf_sequence_dtc",
]

MATRIX_LSU_LOAD_ZA_BACKPRESSURE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_za_memory_backpressure",
]

MATRIX_LSU_LOAD_ZRF_SEQUENCE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_zrf_sequence_dtc",
]

MATRIX_LSU_LOAD_ZLD1_SEQUENCE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_zld1_sequence_dtc",
]

MATRIX_LSU_LOAD_PRF_SEQUENCE_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_prf_sequence_dtc",
]

MATRIX_LSU_MIXED_LOAD_HAZARD_DTC_TESTCASES = [
    "core_mini_matrix_lsu_mixed_load_hazard_dtc",
]

MATRIX_GEMM_FMOPA_DTC_TESTCASES = [
    "core_mini_matrix_gemm_fmopa_dtc",
]

MATRIX_LSU_LOAD_ZRF_PROTOCOL_FAULT_DTC_TESTCASES = [
    "core_mini_matrix_lsu_load_zrf_protocol_fault_dtc",
]

template_rule(
    cocotb_test_suite,
    {
        "matrix_ml_ops_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                # waves=True 鏄湰鏁欑▼涓绘祦绋嬭姹傘€傚嵆浣?testcase 閫氳繃锛屼篃瑕佽兘鎵撳紑娉㈠舰
                # 浜哄伐纭 decode/dispatch/MatrixCoreTop/ZA slot 鐨勬椂搴忋€?                waves = False,
                test_module = ["matrix_ml_ops_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    "//tests/cocotb/matrix/ml_ops:matrix_mlop_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_ML_OPS_TESTCASES,
            "testcases_vname": "MATRIX_ML_OPS_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        "//tests/cocotb/matrix/ml_ops:matrix_mlop_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_ml_ops_waves_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                verilator_waves = True,
                vcs_waves = True,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                test_module = ["matrix_ml_ops_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    "//tests/cocotb/matrix/ml_ops:matrix_mlop_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_waves_model",
            "testcases": MATRIX_ML_OPS_TESTCASES,
            "testcases_vname": "MATRIX_ML_OPS_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    name_fsdb_after_test = True,
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        "//tests/cocotb/matrix/ml_ops:matrix_mlop_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_ml_ops_sequence_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_ml_ops_sequence_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    "//tests/cocotb/matrix/ml_ops:matrix_mlop_sequence_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_ML_OPS_SEQUENCE_TESTCASES,
            "testcases_vname": "MATRIX_ML_OPS_SEQUENCE_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        "//tests/cocotb/matrix/ml_ops:matrix_mlop_sequence_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_ml_ops_sequence_waves_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                verilator_waves = True,
                vcs_waves = True,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                test_module = ["matrix_ml_ops_sequence_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    "//tests/cocotb/matrix/ml_ops:matrix_mlop_sequence_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_waves_model",
            "testcases": MATRIX_ML_OPS_SEQUENCE_TESTCASES,
            "testcases_vname": "MATRIX_ML_OPS_SEQUENCE_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    name_fsdb_after_test = True,
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        "//tests/cocotb/matrix/ml_ops:matrix_mlop_sequence_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_frontdoor_data_path_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_frontdoor_data_path_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_frontdoor_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_FRONTDOOR_TESTCASES,
            "testcases_vname": "MATRIX_FRONTDOOR_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_frontdoor_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_zrf_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_zrf_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zrf_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZRF_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZRF_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zrf_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_za_ld1w_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_za_ld1w_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_za_ld1w_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZA_LD1W_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZA_LD1W_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_za_ld1w_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_za_sequence_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_za_sequence_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_za_sequence_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZA_SEQUENCE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZA_SEQUENCE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_za_sequence_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_store_za_sequence_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_store_za_sequence_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_store_za_sequence_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_STORE_ZA_SEQUENCE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_STORE_ZA_SEQUENCE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_store_za_sequence_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_store_zrf_prf_sequence_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_store_zrf_prf_sequence_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_store_zrf_prf_sequence_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_STORE_ZRF_PRF_SEQUENCE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_STORE_ZRF_PRF_SEQUENCE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_store_zrf_prf_sequence_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_za_backpressure_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_za_backpressure_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_za_backpressure_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZA_BACKPRESSURE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZA_BACKPRESSURE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_za_backpressure_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_zrf_sequence_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_zrf_sequence_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zrf_sequence_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZRF_SEQUENCE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZRF_SEQUENCE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zrf_sequence_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_zld1_sequence_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_zld1_sequence_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zld1_sequence_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZLD1_SEQUENCE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZLD1_SEQUENCE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zld1_sequence_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_prf_sequence_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_prf_sequence_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_prf_sequence_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_PRF_SEQUENCE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_PRF_SEQUENCE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_prf_sequence_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_mixed_load_hazard_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_mixed_load_hazard_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_mixed_load_hazard_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_MIXED_LOAD_HAZARD_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_MIXED_LOAD_HAZARD_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_mixed_load_hazard_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_gemm_fmopa_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_gemm_fmopa_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_gemm_fmopa_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_GEMM_FMOPA_DTC_TESTCASES,
            "testcases_vname": "MATRIX_GEMM_FMOPA_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_gemm_fmopa_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_lsu_load_zrf_protocol_fault_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = ["matrix_lsu_load_zrf_protocol_fault_dtc_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zrf_protocol_fault_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_LSU_LOAD_ZRF_PROTOCOL_FAULT_DTC_TESTCASES,
            "testcases_vname": "MATRIX_LSU_LOAD_ZRF_PROTOCOL_FAULT_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_lsu_load_zrf_protocol_fault_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

cocotb_test_suite(
    name = "matrix_scalar_startup_debug_cocotb_test",
    simulators = [
        "verilator",
    ],
    testcases = [
        "core_mini_matrix_scalar_addi_smoke",
        "core_mini_matrix_scalar_csr_smoke",
        "core_mini_matrix_scalar_reversed_line_smoke",
        "core_mini_matrix_math_startup_diagnostic",
        "core_mini_matrix_math_frontdoor_diagnostic",
    ],
    testcases_vname = "MATRIX_SCALAR_STARTUP_DEBUG_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "MatrixRvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["matrix_scalar_startup_debug_cocotb_test.py"],
        "deps": [
            "//coralnpu_test_utils:core_mini_axi_sim_interface",
            "//coralnpu_test_utils:sim_test_fixture",
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": [
            ":math.elf",
        ],
        "size": "enormous",
    },
    verilator_model = ":matrix_rvv_core_mini_axi_model",
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_frontdoor_data_path_waves_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                verilator_waves = True,
                vcs_waves = True,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                test_module = ["matrix_frontdoor_data_path_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_frontdoor_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_waves_model",
            "testcases": MATRIX_FRONTDOOR_TESTCASES,
            "testcases_vname": "MATRIX_FRONTDOOR_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    name_fsdb_after_test = True,
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_frontdoor_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_ml_ops_accumulate_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                test_module = ["matrix_ml_ops_accumulate_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    "//tests/cocotb/matrix/ml_ops:matrix_mlop_accum_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_ML_OPS_ACCUM_TESTCASES,
            "testcases_vname": "MATRIX_ML_OPS_ACCUM_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        "//tests/cocotb/matrix/ml_ops:matrix_mlop_accum_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)

template_rule(
    cocotb_test_suite,
    {
        "matrix_ml_ops_accumulate_waves_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                verilator_waves = True,
                vcs_waves = True,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                test_module = ["matrix_ml_ops_accumulate_cocotb_test.py"],
                deps = [
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = COCOTB_TEST_BINARY_TARGETS + [
                    "//tests/cocotb/matrix/ml_ops:matrix_mlop_accum_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_waves_model",
            "testcases": MATRIX_ML_OPS_ACCUM_TESTCASES,
            "testcases_vname": "MATRIX_ML_OPS_ACCUM_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    name_fsdb_after_test = True,
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + [
        "//tests/cocotb/matrix/ml_ops:matrix_mlop_accum_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)













# This test is used for baseline vector power analysis.
cocotb_test_suite(
    name = "nop_stress_test",
    simulators = [
        "verilator",
    ],
    testcases = [
        "nop_stress_test",
    ],
    testcases_vname = "NOP_STRESS_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["nop_test.py"],
        "deps": [
            "//coralnpu_test_utils:sim_test_fixture",
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": [
            ":nop_test.elf",
        ],
        "size": "medium",
    },
    verilator_model = ":rvv_core_mini_axi_model",
)

coralnpu_v2_binary(
    name = "zfbfmin_test",
    srcs = [
        "zfbfmin_test.cc",
    ],
)

cocotb_test_suite(
    name = "zfbfmin_cocotb_test",
    simulators = [
        "verilator",
        "vcs",
    ],
    testcases = [
        "zfbfmin_test",
    ],
    testcases_vname = "ZFBFMIN_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["zfbfmin_test.py"],
        "deps": [
            "//coralnpu_test_utils:sim_test_fixture",
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": [
            ":zfbfmin_test.elf",
        ],
        "size": "medium",
    },
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [":zfbfmin_test.elf"] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
    vcs_verilog_sources = ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
    verilator_model = ":rvv_core_mini_axi_model",
)

coralnpu_v2_binary(
    name = "ddr_test",
    srcs = [
        "ddr_test.cc",
    ],
)

cocotb_test_suite(
    name = "rvv_highmem_tests_slow",
    simulators = [
        "verilator",
    ],
    testcases = HIGHMEM_TESTCASES,
    testcases_vname = "HIGHMEM_TESTCASES",
    tests_kwargs = {
        "hdl_toplevel": "RvvCoreMiniHighmemAxi",
        "waves": False,
        "seed": "42",
        "test_module": ["rvv_highmem_sim.py"],
        "deps": [
            "//coralnpu_test_utils:core_mini_axi_sim_interface",
            "//coralnpu_test_utils:sim_test_fixture",
            requirement("tqdm"),
            "@bazel_tools//tools/python/runfiles",
        ],
        "data": [
            ":wfi_slot_0_highmem.elf",
            ":wfi_slot_1_highmem.elf",
            ":wfi_slot_2_highmem.elf",
            ":wfi_slot_3_highmem.elf",
            "//tests/cocotb/rvv/ml_ops:rvv_matmul_assembly_highmem.elf",
            "//tests/cocotb/rvv/ml_ops:rvv_matmul_highmem.elf",
        ],
        "size": "large",
        "test_args": ["+CLOCK_NS=2.0"],
    },
    verilator_model = ":rvv_core_mini_highmem_axi_model",
)

template_rule(
    cocotb_test_suite,
    {
        "core_mini_axi_sim_cocotb_slow": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "CoreMiniAxi",
                test_args = ["+CLOCK_NS=2.0"],
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:core_mini_axi_cc_library_verilog"],
            "verilator_model": ":core_mini_axi_model",
            "testcases": CORE_MINI_AXI_SIM_TESTCASES,
            "testcases_vname": "CORE_MINI_AXI_SIM_TESTCASES",
        },
        "rvv_core_mini_axi_sim_cocotb_slow": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "RvvCoreMiniAxi",
                test_args = ["+CLOCK_NS=2.0"],
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:rvv_core_mini_axi_cc_library_verilog"],
            "verilator_model": ":rvv_core_mini_axi_model",
            "testcases": RVV_CORE_MINI_AXI_SIM_TESTCASES,
            "testcases_vname": "RVV_CORE_MINI_AXI_SIM_TESTCASES",
        },
        "matrix_rvv_core_mini_axi_sim_cocotb_slow": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                test_args = ["+CLOCK_NS=2.0"],
            ),
            "vcs_verilog_sources": ["//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog"],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_RVV_CORE_MINI_AXI_SIM_TESTCASES,
            "testcases_vname": "MATRIX_RVV_CORE_MINI_AXI_SIM_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = COCOTB_TEST_BINARY_TARGETS + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS + ["+CLOCK_NS=2.0"],
)

filegroup(
    name = "cocotb_test_binary_targets",
    srcs = COCOTB_TEST_BINARY_TARGETS,
)

exports_files([
    "core_mini_axi_sim.py",
    "coverage_exclude.cfg",
    "xprop.cfg",
    "rvv_ml_ops_cocotb_test.py",
])

py_library(
    name = "matrix_pipeline_monitor",
    srcs = ["matrix_pipeline_monitor.py"],
    deps = [
        requirement("cocotb"),
    ],
)

MATRIX_COMPUTE_LSU_STAGE1_TRACE_DTC_TESTCASES = [
    "core_mini_matrix_compute_lsu_stage1_trace_dtc",
]

template_rule(
    cocotb_test_suite,
    {
        "matrix_compute_lsu_stage1_trace_dtc_cocotb_test": {
            "tests_kwargs": dict(
                CORE_MINI_AXI_SIM_COMMON_TEST_KWARGS,
                size = "enormous",
                default_testcase_size = "medium",
                hdl_toplevel = "MatrixRvvCoreMiniAxi",
                waves = False,
                test_module = [
                    "matrix_compute_lsu_stage1_trace_dtc_cocotb_test.py",
                ],
                deps = [
                    ":matrix_pipeline_monitor",
                    "//coralnpu_test_utils:core_mini_axi_sim_interface",
                    "//coralnpu_test_utils:sim_test_fixture",
                    "@bazel_tools//tools/python/runfiles",
                ],
                data = [
                    "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage1_trace_dtc_tests",
                ],
            ),
            "vcs_verilog_sources": [
                "//hdl/chisel/src/coralnpu:matrix_rvv_core_mini_axi_cc_library_verilog",
            ],
            "verilator_model": ":matrix_rvv_core_mini_axi_model",
            "testcases": MATRIX_COMPUTE_LSU_STAGE1_TRACE_DTC_TESTCASES,
            "testcases_vname": "MATRIX_COMPUTE_LSU_STAGE1_TRACE_DTC_TESTCASES",
        },
    },
    simulators = [
        "verilator",
        "vcs",
    ],
    vcs_build_args = VCS_BUILD_ARGS,
    vcs_data = [
        "//tests/cocotb/matrix/ml_ops:matrix_compute_lsu_stage1_trace_dtc_tests",
    ] + VCS_COMMON_DATA,
    vcs_defines = VCS_DEFINES,
    vcs_test_args = VCS_TEST_ARGS,
)
