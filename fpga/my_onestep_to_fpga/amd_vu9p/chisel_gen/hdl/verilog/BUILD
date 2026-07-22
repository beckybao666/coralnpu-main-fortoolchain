package(default_visibility = ["//visibility:public"])

exports_files([
    "ClockGate.sv",
    "RstSync.sv",
    "Sram.v",
    "Sram_1rw_256x256.v",
    "Sram_1rwm_256x288.v",
])

filegroup(
    name = "clock_gate",
    srcs = ["ClockGate.sv"],
)

filegroup(
    name = "RstSync",
    srcs = ["RstSync.sv"],
)

filegroup(
    name = "Sram",
    srcs = ["Sram.v"],
)

filegroup(
    name = "sram_1rw_256x256",
    srcs = ["Sram_1rw_256x256.v"],
)

filegroup(
    name = "sram_1rw_256x288",
    srcs = ["Sram_1rwm_256x288.v"],
)
