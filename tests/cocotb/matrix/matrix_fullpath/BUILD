load("//rules:coralnpu_v2.bzl", "coralnpu_v2_binary")

coralnpu_v2_binary(
    name = "matrix_smopa_lsu_builtin",
    srcs = [
        "matrix_smopa_lsu_builtin.cc",
    ],
    copts = [
        "-O3",
        "-fno-lto",
    ],
)