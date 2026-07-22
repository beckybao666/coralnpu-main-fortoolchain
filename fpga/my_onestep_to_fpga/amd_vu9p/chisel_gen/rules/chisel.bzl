"""Minimal Chisel build rules for VU9P board RTL generation.

The original project rule also creates Verilator/SystemC products.  The VU9P
board directory only needs Chisel-to-SystemVerilog generation, so this local
copy intentionally keeps the rule surface small.
"""

load("@io_bazel_rules_scala//scala:scala.bzl", "scala_binary", "scala_library")

SCALA_COPTS = [
    "-Ymacro-annotations",
    "-Xplugin:$(execpath @org_chipsalliance_chisel_plugin//jar)",
    "-explaintypes",
    "-feature",
    "-language:reflectiveCalls",
    "-unchecked",
    "-deprecation",
    "-Xcheckinit",
    "-Xlint:infer-any",
    "-Xlint:unused",
]

def chisel_library(
        name,
        srcs = [],
        deps = [],
        exports = [],
        resources = [],
        resource_strip_prefix = "",
        visibility = None,
        allow_warnings = False,
        scalacopts = []):
    warn_opts = []
    if not allow_warnings:
        warn_opts += ["-Xfatal-warnings"]

    scala_library(
        name = name,
        srcs = srcs,
        deps = [
            "@coralnpu_hw//lib:chisel_lib",
            "@org_chipsalliance_chisel_plugin//jar",
        ] + deps,
        resources = resources,
        resource_strip_prefix = resource_strip_prefix,
        exports = exports,
        scalacopts = SCALA_COPTS + warn_opts + scalacopts,
        visibility = visibility,
    )

def chisel_binary(
        name,
        main_class,
        srcs = [],
        deps = [],
        visibility = None):
    scala_binary(
        name = name,
        srcs = srcs,
        main_class = main_class,
        deps = [
            "@coralnpu_hw//lib:chisel_lib",
            "@org_chipsalliance_chisel_plugin//jar",
        ] + deps,
        scalacopts = SCALA_COPTS,
        visibility = visibility,
    )

def chisel_test(name, **kwargs):
    """Board generation build does not materialize Chisel tests."""
    native.filegroup(name = name, srcs = [])

def chisel_cc_library(
        name,
        chisel_lib,
        emit_class,
        module_name,
        verilog_deps = [],
        verilog_file_path = "",
        vopts = [],
        gen_flags = [],
        extra_outs = []):
    gen_binary_name = name + "_emit_verilog_binary"
    chisel_binary(
        name = gen_binary_name,
        deps = [chisel_lib],
        main_class = emit_class,
    )

    if verilog_file_path == "":
        verilog_file_path = module_name + ".sv"

    native.genrule(
        name = name + "_emit_verilog",
        srcs = [],
        outs = [verilog_file_path] + extra_outs,
        cmd = "CHISEL_FIRTOOL_PATH=$$(dirname $(execpath @coralnpu_hw//third_party/llvm-firtool:firtool)) ./$(location " + gen_binary_name + ") --target-dir=$(RULEDIR) " + " ".join(gen_flags),
        tools = [
            ":{}".format(gen_binary_name),
            "@coralnpu_hw//third_party/llvm-firtool:firtool",
        ],
    )

    native.filegroup(
        name = name + "_verilog",
        srcs = [verilog_file_path] + verilog_deps,
    )
