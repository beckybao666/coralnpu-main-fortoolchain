"""Frontdoor Matrix data-path tests for MatrixRvvCoreMiniAxi.

This suite intentionally does not preload MatrixCore internal state. The device
program fills DTCM with scalar stores, writes MSRF with MLIM.HI/LO, and then
executes Matrix LOAD/MOVE/compute/STORE instructions.
"""

import struct

import cocotb
from bazel_tools.tools.python.runfiles import runfiles
from coralnpu_test_utils.sim_test_fixture import Fixture


MATRIX_FRONTDOOR_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_frontdoor_data_path.elf"
)

FRONTDOOR_SYMBOLS = [
    "matrix_fd_transport_input",
    "matrix_fd_transport_output",
    "matrix_fd_lhs",
    "matrix_fd_rhs",
    "matrix_fd_compute_output",
    "matrix_fd_status",
    "matrix_fd_checksum",
]

EXPECTED_SYMBOL_ADDRS = {
    "matrix_fd_transport_input": 0x00015000,
    "matrix_fd_transport_output": 0x00015100,
    "matrix_fd_lhs": 0x00015200,
    "matrix_fd_rhs": 0x00015400,
    "matrix_fd_compute_output": 0x00015600,
    "matrix_fd_status": 0x00015700,
    "matrix_fd_checksum": 0x00015720,
}


def expected_transport_bytes():
    return bytes(((i * 13 + 7) & 0xFF) for i in range(256))


def checksum_bytes(data):
    checksum = 0
    for value in data:
        checksum = ((checksum << 5) & 0xFFFF_FFFF) ^ (checksum >> 2) ^ value
    return checksum & 0xFFFF_FFFF


async def load_frontdoor_elf(fixture, elf_path):
    await fixture.core_mini_axi.reset()
    with open(elf_path, "rb") as elf:
        fixture.entry_point = await fixture.core_mini_axi.load_elf(elf, backdoor=False)
        fixture.symbols = {}
        for symbol in FRONTDOOR_SYMBOLS:
            fixture.symbols[symbol] = fixture.core_mini_axi.lookup_symbol(elf, symbol)


async def read_symbol_bytes(fixture, symbol, size):
    data = await fixture.core_mini_axi.read(fixture.symbols[symbol], size)
    return bytes(data.tolist())


async def read_symbol_word(fixture, symbol):
    data = await read_symbol_bytes(fixture, symbol, 4)
    return struct.unpack("<I", data)[0]


@cocotb.test()
async def core_mini_matrix_frontdoor_data_path_smoke(dut):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(MATRIX_FRONTDOOR_ELF)

    await load_frontdoor_elf(fixture, elf_path)

    for symbol, expected_addr in EXPECTED_SYMBOL_ADDRS.items():
        observed_addr = fixture.symbols[symbol]
        assert observed_addr == expected_addr, (
            f"{symbol} address mismatch: got 0x{observed_addr:08x}, "
            f"expected 0x{expected_addr:08x}"
        )

    await fixture.run_to_halt(timeout_cycles=200000)

    status = await read_symbol_word(fixture, "matrix_fd_status")
    assert status == 0x2000, f"frontdoor program status=0x{status:08x}"

    transport = await read_symbol_bytes(fixture, "matrix_fd_transport_output", 256)
    expected_transport = expected_transport_bytes()
    assert transport == expected_transport, "LDR->STR transport output mismatch"

    checksum = await read_symbol_word(fixture, "matrix_fd_checksum")
    assert checksum == checksum_bytes(expected_transport), (
        f"transport checksum mismatch: got 0x{checksum:08x}"
    )

    compute = await read_symbol_bytes(fixture, "matrix_fd_compute_output", 256)
    nonzero = [idx for idx, value in enumerate(compute) if value != 0]
    assert nonzero, "LD1B->MOVA->SMOPA->ST1W output stayed all zero"
    assert any(value == 0 for value in compute), (
        "ST1W P3 mask did not leave any zero bytes in the output window"
    )
