"""Instruction-level sequence test for four LOAD ZRF operations."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


SEQUENCE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_zrf_sequence_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_zrf_sequence_status"
BASE_ADDR = 0x00015000
VL_BYTES = 64
EXEC_TIMEOUT_CYCLES = 20000
RETIRE_TIMEOUT_CYCLES = 20000

# ZLDR effective address is BASE_ADDR + imm9 * VL_BYTES.
LOAD_CASES = (
    {"imm9": -1, "zreg": 0, "address": BASE_ADDR - VL_BYTES, "seed": 0x11},
    {"imm9": 0, "zreg": 4, "address": BASE_ADDR, "seed": 0x23},
    {"imm9": 1, "zreg": 8, "address": BASE_ADDR + VL_BYTES, "seed": 0x47},
    {"imm9": 3, "zreg": 31, "address": BASE_ADDR + 3 * VL_BYTES, "seed": 0x89},
)


def make_pattern(case_index, seed):
    step = 17 + 2 * case_index
    return np.array(
        [(seed + step * byte_index) & 0xFF for byte_index in range(VL_BYTES)],
        dtype=np.uint8,
    )


def bytes_to_le_int(data):
    value = 0
    for byte_index, byte in enumerate(bytes(data)):
        value |= int(byte) << (8 * byte_index)
    return value


def find_signals_by_name(root, signal_name, max_depth=12):
    matches = []

    def walk(handle, depth):
        if depth < 0:
            return
        try:
            children = list(handle)
        except (TypeError, AttributeError):
            return
        except Exception:
            return
        for child in children:
            if getattr(child, "_name", "") == signal_name:
                matches.append(child)
            walk(child, depth - 1)

    walk(root, max_depth)
    return matches


def single_signal(root, signal_name):
    matches = find_signals_by_name(root, signal_name)
    assert matches, f"cannot find public signal {signal_name}"
    assert len(matches) == 1, (
        f"expected one public signal named {signal_name}, got "
        f"{[str(match._path) for match in matches]}"
    )
    return matches[0]


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


async def observe_zrf_retire_sequence(dut, cases, patterns, timeout_cycles):
    zrf_we = single_signal(dut, "retire_zrf_we")
    zrf_we_byte = single_signal(dut, "retire_zrf_we_byte")
    zrf_waddr = single_signal(dut, "retire_zrf_waddr")
    zrf_wdata = single_signal(dut, "retire_zrf_wdata")
    expected_we_byte = (1 << VL_BYTES) - 1
    data_mask = (1 << (VL_BYTES * 8)) - 1
    next_case = 0

    dut._log.info(
        "watching ordered ZRF retire sequence on %s", zrf_we._path
    )

    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)
        if int(zrf_we.value) != 1:
            continue

        assert next_case < len(cases), (
            f"unexpected extra ZRF retire write at cycle {cycle}: "
            f"z{int(zrf_waddr.value)}"
        )
        case = cases[next_case]
        observed_waddr = int(zrf_waddr.value)
        observed_we_byte = int(zrf_we_byte.value)
        observed_data = int(zrf_wdata.value) & data_mask
        expected_data = bytes_to_le_int(patterns[next_case])

        dut._log.info(
            "retire[%d] cycle=%d z%d imm9=%d addr=0x%08x we_byte=0x%016x",
            next_case,
            cycle,
            observed_waddr,
            case["imm9"],
            case["address"],
            observed_we_byte,
        )
        assert observed_waddr == case["zreg"], (
            f"retire order/address mismatch at index {next_case}: "
            f"got z{observed_waddr}, expected z{case['zreg']}"
        )
        assert observed_we_byte == expected_we_byte, (
            f"z{observed_waddr} byte-enable mismatch: "
            f"got 0x{observed_we_byte:016x}, "
            f"expected 0x{expected_we_byte:016x}"
        )
        assert observed_data == expected_data, (
            f"z{observed_waddr} data mismatch: "
            f"got 0x{observed_data:0128x}, "
            f"expected 0x{expected_data:0128x}"
        )

        next_case += 1
        if next_case == len(cases):
            return next_case

    dut._log.warning(
        "retire observer timeout after %d/%d ordered ZRF writes",
        next_case,
        len(cases),
    )
    return next_case


async def run_until_halt_or_fault(fixture, timeout_cycles):
    dut = fixture.core_mini_axi.dut
    await fixture.core_mini_axi.execute_from(fixture.entry_point)

    for cycle in range(1, timeout_cycles + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value) == 1:
            return "fault", cycle
        if int(dut.io_halted.value) == 1:
            return "halted", cycle
    return "timeout", timeout_cycles


@cocotb.test()
async def core_mini_matrix_lsu_load_zrf_sequence_dtc(dut):
    dut._log.info("LOAD ZRF sequence DTC test start")
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(SEQUENCE_ELF)
    assert elf_path is not None, f"ELF is missing from Bazel runfiles: {SEQUENCE_ELF}"

    await fixture.load_elf_and_lookup_symbols(elf_path, [STATUS_SYMBOL])

    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        text_segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(text_segment["p_paddr"])
        expected_elf = np.frombuffer(text_segment.data()[:16], dtype=np.uint8)

    actual_elf = await fixture.core_mini_axi.read(load_addr, len(expected_elf))
    dut._log.info(
        "ELF readback addr=0x%08x expected=%s actual=%s",
        load_addr,
        expected_elf.tobytes().hex(),
        actual_elf.tobytes().hex(),
    )
    assert np.array_equal(actual_elf, expected_elf), "ELF load readback mismatch"

    patterns = []
    for case_index, case in enumerate(LOAD_CASES):
        pattern = make_pattern(case_index, case["seed"])
        patterns.append(pattern)
        dut._log.info(
            "writing pattern[%d] to DTCM 0x%08x for imm9=%d -> z%d",
            case_index,
            case["address"],
            case["imm9"],
            case["zreg"],
        )
        await fixture.core_mini_axi.write(case["address"], pattern)

    retire_task = cocotb.start_soon(
        observe_zrf_retire_sequence(
            dut,
            LOAD_CASES,
            patterns,
            RETIRE_TIMEOUT_CYCLES,
        )
    )
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(
        fixture,
        EXEC_TIMEOUT_CYCLES,
    )
    status = await read_status(fixture)
    retire_count = await retire_task
    dpc = None
    if cpu_state != "halted":
        try:
            await fixture.core_mini_axi.dm_request_halt()
            await fixture.core_mini_axi.dm_wait_for_halted()
            dpc = await fixture.core_mini_axi.dm_read_reg(0x7B1)
        except Exception as exc:
            dut._log.warning("debug halt/read DPC failed: %s", exc)

    dpc_text = "unavailable" if dpc is None else f"0x{dpc:08x}"
    dut._log.info(
        "sequence summary: cpu_state=%s cycles=%d status=0x%08x "
        "retire_count=%d/%d dpc=%s",
        cpu_state,
        elapsed_cycles,
        status,
        retire_count,
        len(LOAD_CASES),
        dpc_text,
    )
    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles; "
        f"status=0x{status:08x} retire_count={retire_count}/{len(LOAD_CASES)} "
        f"dpc={dpc_text} halted={int(dut.io_halted.value)} "
        f"fault={int(dut.io_fault.value)}"
    )
    dut._log.info("CPU reached MPAUSE after %d cycles", elapsed_cycles)

    assert status == 0x2000, f"sequence status=0x{status:08x}, expected 0x00002000"
    assert retire_count == len(LOAD_CASES), (
        f"observed {retire_count}/{len(LOAD_CASES)} ordered ZRF retire writes"
    )
    dut._log.info("observed all %d ordered ZRF retire writes", len(LOAD_CASES))

    await ClockCycles(dut.io_aclk, 4)
