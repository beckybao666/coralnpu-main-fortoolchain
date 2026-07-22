load("@io_bazel_rules_scala//scala:scala.bzl", "scala_library")

def autogen_scm_info(name):
    """Generate a deterministic SCM info class for the portable VU9P tree."""
    out = name + ".scala"
    native.genrule(
        name = name + "_src",
        srcs = [],
        outs = [out],
        cmd = "printf 'package coralnpu\\n\\nclass ScmInfo {\\n    val revision = BigInt(\"ffffffffffffffffffffffffffffffffffffffff\", 16)\\n}\\n' > $@",
    )
    scala_library(
        name = name,
        srcs = [":" + name + "_src"],
    )
