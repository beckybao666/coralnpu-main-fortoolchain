package(default_visibility = ["//visibility:public"])

exports_files(
    srcs = glob(
        ["*.sv", "*.v", "*.svh"],
        exclude = ["*_tb.sv", "*tb*.sv"],
    ),
)

filegroup(
    name = "rvv_design_rtl",
    srcs = glob(
        ["*.sv", "*.v", "*.svh"],
        exclude = ["*_tb.sv", "*tb*.sv"],
    ),
)
