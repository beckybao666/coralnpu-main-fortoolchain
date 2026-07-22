# Copyright lowRISC contributors (OpenTitan project).
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0

load("@bazel_skylib//lib:dicts.bzl", "dicts")
load("@nonhermetic//:env.bzl", "BIN_PATHS", "ENV")

"""Rules for running FuseSoC.

FuseSoC is a package manager and set of build tools for HDL code.

Because we want the output of some FuseSoC built resources to be
available to bazel (such as the verilated chip model for running
tests), the `fusesoc_build` rule allows bazel to delegate certain
targets to FuseSoC.

This rule is not sandboxed, as our current configuration depends
on FuseSoC and its dependencies (verible, verilator, etc) already
having been installed.  In the future, we will try to rework our
dependencies so the FuseSoC rules can be sandboxed.
"""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

def _corefiles2rootarg(core):
    return core.dirname

def _fusesoc_build_impl(ctx):
    build_dir = "build.{}".format(ctx.label.name)
    out_dir = "{}/{}/{}".format(ctx.bin_dir.path, ctx.label.package, build_dir)
    flags = [ctx.expand_location(f, ctx.attr.srcs) for f in ctx.attr.flags]
    outputs = []
    groups = {}

    # Vivado expects `HOME` environment variable to exist. Redirect it to a fake directory.
    home_dir = "{}/homeless-shelter".format(out_dir)

    # TODO(#27346): Use of `/tmp` here isn't hermetic.
    cache_dir = "/tmp/fusesoc-cache"
    cfg_file_path = "build.{}.fusesoc_config.toml".format(ctx.label.name)
    cfg_file = ctx.actions.declare_file(cfg_file_path)
    cfg_str = "[main]\n  cache_root = {}".format(cache_dir)
    ctx.actions.write(cfg_file, cfg_str)

    args = ctx.actions.args()
    args.add(cfg_file.path, format = "--config=%s")

    for group, files in ctx.attr.output_groups.items():
        deps = []
        for file in files:
            path = "{}/{}".format(build_dir, file)
            if file.endswith("/"):
                deps.append(ctx.actions.declare_directory(path))
            else:
                deps.append(ctx.actions.declare_file(path))
        outputs.extend(deps)
        groups[group] = depset(deps)

    if ctx.attr.verilator_options:
        verilator_options = ctx.attr.verilator_options[BuildSettingInfo].value
        flags.append("--verilator_options={}".format(" ".join(verilator_options)))

    if ctx.attr.make_options:
        make_options = ctx.attr.make_options[BuildSettingInfo].value
        flags.append("--make_options={}".format(" ".join(make_options)))

    args.add_all(
        ctx.files.cores,
        uniquify = True,
        map_each = _corefiles2rootarg,
        format_each = "--cores-root=%s",
    )

    args.add("run")
    args.add(ctx.attr.target, format = "--target=%s")
    args.add_all([
        "--setup",
        "--build",
    ])
    args.add(out_dir, format = "--build-root=%s")

    args.add_all(ctx.attr.systems)
    args.add_all(flags)

    # Determine PATH and extra inputs/env for sim vs synth targets.
    extra_inputs = depset()
    extra_env = {}
    if ctx.attr.target == "sim" and ctx.attr._verilator:
        verilator_bin = ctx.executable._verilator
        # Include the verilator binary and all its runfiles (data deps like
        # include/verilated.h, include/verilated_std.sv, etc.).
        extra_inputs = depset(
            ctx.files._verilator,
            transitive = [ctx.attr._verilator[DefaultInfo].default_runfiles.files],
        )

        # Create a wrapper script named "verilator" that exec's the real
        # verilator_bin. FuseSoC and its check_tool_requirements script
        # expect to find "verilator" on PATH. The wrapper resolves its own
        # absolute directory so it works regardless of the caller's cwd.
        verilator_wrapper = ctx.actions.declare_file(build_dir + "/.verilator-bin/verilator")
        ctx.actions.write(
            output = verilator_wrapper,
            content = '#!/bin/sh\nexec "$(cd "$(dirname "$0")" && pwd)/{}" "$@"\n'.format(
                ("../" * (verilator_wrapper.dirname.count("/") + 1)) + verilator_bin.path,
            ),
            is_executable = True,
        )
        extra_inputs = depset([verilator_wrapper], transitive = [extra_inputs])

        # VERILATOR_ROOT must point to a directory containing both source files
        # (include/verilated.h) and generated files (include/verilated.mk).
        # Source files are at external/verilator/ and generated files at
        # bazel-out/.../bin/external/verilator/. We build a merged tree at
        # runtime using a setup script.
        verilator_src_root = ctx.attr._verilator.label.workspace_root
        verilator_gen_root = verilator_bin.dirname
        merged_root = build_dir + "/.verilator-root"

        # Override VERILATOR so edalize's Makefile uses our wrapper.
        extra_env["VERILATOR"] = verilator_wrapper.path
        # Use the hermetic CC toolchain for compiling verilated C++ code.
        cc_toolchain = ctx.toolchains["@bazel_tools//tools/cpp:toolchain_type"].cc
        extra_env["VERILATOR_CXX"] = cc_toolchain.compiler_executable
        extra_env["VERILATOR_AR"] = cc_toolchain.ar_executable
        # Create python and python3 wrappers so FuseSoC scripts and
        # check_tool_requirements find the hermetic interpreter.
        python_bin = ctx.file._python
        python_wrappers = []
        for name in ("python", "python3"):
            wrapper = ctx.actions.declare_file(build_dir + "/.verilator-bin/" + name)
            ctx.actions.write(
                output = wrapper,
                content = '#!/bin/sh\nexec "$(cd "$(dirname "$0")" && pwd)/{}" "$@"\n'.format(
                    ("../" * (wrapper.dirname.count("/") + 1)) + python_bin.path,
                ),
                is_executable = True,
            )
            python_wrappers.append(wrapper)
        extra_env["VERILATOR_PYTHON3"] = python_wrappers[1].path
        extra_inputs = depset(
            [python_bin] + python_wrappers,
            transitive = [extra_inputs, cc_toolchain.all_files, ctx.attr._python_files.files],
        )
        path = verilator_wrapper.dirname + ":/bin:/usr/bin:/usr/local/bin"
    elif ctx.attr.target == "synth":
        path = BIN_PATHS["vivado"] + ":/bin:/usr/bin:/usr/local/bin"
    else:
        path = BIN_PATHS["verilator"] + ":/bin:/usr/bin:/usr/local/bin"

    env = dicts.add(
        # Verilator build doesn't need nonhermetic environment variables
        ENV if ctx.attr.target == "synth" else {},
        extra_env,
        {
            "HOME": home_dir,
            "PATH": path,
        },
    )

    if ctx.attr.target == "sim" and ctx.attr._verilator:
        # Use run_shell to create a merged VERILATOR_ROOT before invoking FuseSoC.
        # The merged root symlinks source and generated include files so verilator
        # can find everything (verilated.h from source, verilated.mk from genrule).
        setup_cmd = " ".join([
            "VERILATOR_ROOT=$(pwd)/{merged_root}".format(merged_root = merged_root),
            "&&", "mkdir", "-p", "$VERILATOR_ROOT/include", "$VERILATOR_ROOT/bin",
            "&&", "cp", "-as", "$(pwd)/{src}/include/.".format(src = verilator_src_root), "$VERILATOR_ROOT/include/",
            "&&", "cp", "-asf", "$(pwd)/{gen}/include/.".format(gen = verilator_gen_root), "$VERILATOR_ROOT/include/",
            "&&", "cp", "-as", "$(pwd)/{src}/bin/.".format(src = verilator_src_root), "$VERILATOR_ROOT/bin/",
            "&&", "export", "VERILATOR_ROOT",
            "&&", "export", "VERILATOR=$(pwd)/{wrapper}".format(wrapper = verilator_wrapper.path),
            "&&", "export", "VERILATOR_PYTHON3=$(pwd)/{wrapper}".format(wrapper = python_wrappers[1].path),
            "&&", "export", "PATH=$(pwd)/{wrapper_dir}:$PATH".format(wrapper_dir = verilator_wrapper.dirname),
            "&&",
        ])
        ctx.actions.run_shell(
            mnemonic = "FuseSoC",
            outputs = outputs,
            inputs = depset(
                ctx.files.srcs + ctx.files.cores + ctx.files._fusesoc + [cfg_file],
                transitive = [extra_inputs],
            ),
            command = setup_cmd + ctx.executable._fusesoc.path + ' "$@"',
            arguments = [args],
            use_default_shell_env = False,
            env = env,
            tools = [ctx.executable._fusesoc],
        )
    else:
        ctx.actions.run(
            mnemonic = "FuseSoC",
            outputs = outputs,
            inputs = depset(
                ctx.files.srcs + ctx.files.cores + ctx.files._fusesoc + [cfg_file],
                transitive = [extra_inputs],
            ),
            arguments = [args],
            executable = ctx.executable._fusesoc,
            use_default_shell_env = False,
            env = env,
        )
    return [
        DefaultInfo(
            files = depset(outputs),
            data_runfiles = ctx.runfiles(files = outputs + ctx.files.data),
        ),
        OutputGroupInfo(**groups),
    ]

fusesoc_build = rule(
    implementation = _fusesoc_build_impl,
    attrs = {
        "cores": attr.label_list(allow_files = True, doc = "FuseSoC core specification files"),
        "srcs": attr.label_list(allow_files = True, doc = "Source files"),
        "data": attr.label_list(allow_files = True, doc = "Files needed at runtime"),
        "target": attr.string(mandatory = True, doc = "Target name (e.g. 'sim')"),
        "systems": attr.string_list(mandatory = True, doc = "Systems to build"),
        "flags": attr.string_list(doc = "Flags controlling the FuseSOC system build"),
        "output_groups": attr.string_list_dict(
            allow_empty = True,
            doc = """
                Mappings from output group names to lists of paths contained in
                that group.

                Paths to directories must have a trailing `/`. It is not
                possible to output both a directory and a file from within that
                directory.
            """,
        ),
        "verilator_options": attr.label(),
        "make_options": attr.label(),
        "_fusesoc": attr.label(
            default = "//util:fusesoc_build",
            executable = True,
            cfg = "exec",
        ),
        "_verilator": attr.label(
            default = "@verilator//:verilator_bin",
            executable = True,
            cfg = "exec",
        ),
        "_python": attr.label(
            default = "@python311_x86_64-unknown-linux-gnu//:python",
            allow_single_file = True,
        ),
        "_python_files": attr.label(
            default = "@python311_x86_64-unknown-linux-gnu//:files",
        ),
    },
    toolchains = ["@bazel_tools//tools/cpp:toolchain_type"],
)
