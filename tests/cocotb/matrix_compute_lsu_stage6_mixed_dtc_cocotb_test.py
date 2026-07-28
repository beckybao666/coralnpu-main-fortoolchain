"""Stage-6 FP32 mixed full-system regression."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile

from matrix_pipeline_monitor import EventKind, MatrixMonitorSuite, resolve_dut_path


ELF_RUNFILE = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_compute_lsu_stage6_mixed_dtc.elf"
)
STATUS_SYMBOL = "matrix_compute_lsu_stage6_mixed_status"
START_SYMBOL = "matrix_compute_lsu_stage6_mixed_start"
GROUP_SYMBOL = "matrix_compute_lsu_stage6_mixed_group_id"
START_MAGIC = 0xC0DEC0DE

GROUP_COUNT = 25
SHORT_GROUP_COUNT = 20
VECTOR_BYTES = 64
GUARD_BYTES = 32
GUARD_VALUE = 0xA5
STARTUP_TIMEOUT_CYCLES = 5000
TRACE_TIMEOUT_CYCLES = 100000
EXEC_TIMEOUT_CYCLES = 100000

BASE = 0x0001_4000
VEC_A_ADDR = BASE + 0x000
VEC_B_ADDR = BASE + 0x100
VEC_C_ADDR = BASE + 0x200
VEC_D_ADDR = BASE + 0x300
ZA_A_ADDR = BASE + 0x400
ZA_B_ADDR = BASE + 0x500

OUTPUTS = {
    10: 0x0001_5000,
    11: 0x0001_5100,
    12: 0x0001_5200,
    13: 0x0001_5300,
    14: 0x0001_5400,
    17: 0x0001_5500,
    18: 0x0001_5600,
    19: 0x0001_5700,
    20: 0x0001_5800,
}


def encode_pset(pd, pattern):
    return (0x3D << 25) | ((pattern & 0xF) << 13) | ((pd & 0x7) << 7) | 0x5B


def encode_zldr(rn, imm9, zt):
    return (
        (0x11 << 27)
        | ((imm9 & 0x1FF) << 18)
        | ((zt & 0x1F) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_zld1b(rn, rm, pg, zt):
    return (
        (0x0D << 27)
        | ((rm & 0x1F) << 22)
        | ((zt & 0x1F) << 17)
        | ((pg & 0x7) << 13)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_zst1b(rn, rm, pg, zt):
    return (
        (0x13 << 27)
        | ((rm & 0x1F) << 22)
        | ((zt & 0x1F) << 17)
        | ((pg & 0x7) << 13)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_ld1b(rn, rm, pg, rs, slice4, vertical):
    return (
        (0x01 << 27)
        | ((rm & 0x1F) << 22)
        | ((slice4 & 0xF) << 18)
        | ((pg & 0x7) << 15)
        | ((rs & 0x3) << 13)
        | ((vertical & 1) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_st1b(rn, rm, pg, rs, slice4, vertical):
    return (
        (0x07 << 27)
        | ((rm & 0x1F) << 22)
        | ((slice4 & 0xF) << 18)
        | ((pg & 0x7) << 15)
        | ((rs & 0x3) << 13)
        | ((vertical & 1) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_st1w(rn, rm, pg, rs, zada, slice2, vertical):
    return (
        (0x0B << 27)
        | ((rm & 0x1F) << 22)
        | ((zada & 0x3) << 20)
        | ((slice2 & 0x3) << 18)
        | ((pg & 0x7) << 15)
        | ((rs & 0x3) << 13)
        | ((vertical & 1) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_mova_t2v_b(zd, pg, rs, vertical, slice4):
    return (
        (0x13 << 25)
        | ((zd & 0x1F) << 20)
        | ((vertical & 1) << 19)
        | ((pg & 0x7) << 15)
        | ((rs & 0x3) << 13)
        | ((slice4 & 0xF) << 9)
        | 0x2B
    )


def encode_fmopas(zn, pm, pn, zm, zada):
    return (
        (0x04 << 25)
        | ((zn & 0x1F) << 20)
        | ((pm & 0x7) << 17)
        | ((pn & 0x7) << 14)
        | ((zm & 0x1F) << 9)
        | ((zada & 0x3) << 7)
        | 0x2B
    )


WORD_ZERO = 0x7600002B
CASE_WORDS = {
    0: (
        WORD_ZERO, encode_pset(7, 3), encode_zldr(3, 0, 0),
        encode_zldr(4, 0, 1), encode_fmopas(0, 7, 7, 1, 0),
        encode_st1w(10, 16, 7, 0, 0, 0, 0),
    ),
    1: (
        WORD_ZERO, encode_pset(6, 1), encode_zld1b(5, 16, 6, 2),
        encode_ld1b(8, 16, 6, 0, 1, 0),
        encode_fmopas(2, 6, 6, 2, 1),
        encode_st1b(11, 16, 6, 0, 1, 0),
    ),
    2: (
        encode_pset(7, 3), encode_zldr(6, 0, 3),
        encode_fmopas(3, 7, 7, 3, 2),
        encode_st1w(12, 16, 7, 0, 2, 0, 0),
    ),
    3: (
        encode_pset(7, 3), encode_ld1b(8, 16, 7, 0, 2, 0),
        encode_ld1b(9, 16, 7, 0, 2, 0),
        encode_mova_t2v_b(4, 7, 0, 0, 2),
        encode_zldr(4, 0, 4), encode_st1b(13, 16, 7, 0, 2, 0),
    ),
    4: (
        encode_pset(7, 3), encode_zldr(3, 0, 30),
        encode_zldr(4, 0, 31), encode_fmopas(30, 7, 7, 31, 1),
        WORD_ZERO, encode_st1b(14, 16, 7, 0, 0, 0),
    ),
    5: (
        encode_pset(5, 5), encode_zld1b(15, 16, 5, 5),
        encode_zst1b(17, 16, 5, 5),
    ),
    6: (
        WORD_ZERO, encode_pset(7, 3), encode_zldr(3, 0, 6),
        encode_zldr(4, 0, 7), encode_zldr(5, 0, 8),
        encode_fmopas(6, 7, 7, 7, 0),
        encode_fmopas(8, 7, 7, 7, 1),
        encode_st1w(18, 16, 7, 0, 0, 0, 0),
    ),
    7: (
        WORD_ZERO, encode_pset(7, 3), encode_zldr(3, 0, 9),
        encode_zldr(4, 0, 10), encode_fmopas(9, 7, 7, 10, 0),
        encode_fmopas(9, 7, 7, 10, 1),
        encode_fmopas(9, 7, 7, 10, 2),
        encode_fmopas(9, 7, 7, 10, 3),
        encode_st1w(19, 16, 7, 0, 0, 0, 0),
        encode_st1w(20, 16, 7, 0, 1, 0, 0),
    ),
}


def expected_words(group):
    count = 5 if group < SHORT_GROUP_COUNT else 8
    return tuple(
        word
        for case_id in range(count)
        for word in CASE_WORDS[(group + case_id) & 7]
    )


def byte_pattern(seed, step, size=VECTOR_BYTES + 64):
    return np.asarray([(seed + step * i) & 0xFF for i in range(size)], dtype=np.uint8)


def fp32_vector(start):
    values = np.arange(start, start + 16, dtype="<f4")
    return np.frombuffer(values.tobytes(), dtype=np.uint8).copy()


def resolve_mem(dut, paths, name):
    return resolve_dut_path(dut, paths, name)


def msrf_mem_handle(dut):
    return resolve_mem(dut, [
        "core.matrixCore.wrapper.u_backend.u_msrf.mem",
        "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_msrf.mem",
        "matrixCore.wrapper.u_backend.u_msrf.mem",
    ], "MSRF storage")


def prf_mem_handle(dut):
    return resolve_mem(dut, [
        "core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
        "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
        "matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
    ], "PRF storage")


def zrf_mem_handle(dut):
    return resolve_mem(dut, [
        "core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        "matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
    ], "ZRF storage")


async def read_status(fixture):
    value = await fixture.read_word(STATUS_SYMBOL)
    return int(value.view(np.uint32)[0])


async def wait_for_status(dut, fixture, expected):
    last = 0
    for cycle in range(STARTUP_TIMEOUT_CYCLES):
        if cycle % 16 == 0:
            last = await read_status(fixture)
            if last == expected:
                return
        await RisingEdge(dut.io_aclk)
    raise AssertionError(f"status timeout expected=0x{expected:08x} last=0x{last:08x}")


async def wait_until_halt_or_fault(dut):
    for cycle in range(1, EXEC_TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", EXEC_TIMEOUT_CYCLES


async def load_and_check_elf(dut, fixture, elf_path):
    await fixture.load_elf_and_lookup_symbols(
        elf_path, [STATUS_SYMBOL, START_SYMBOL, GROUP_SYMBOL]
    )
    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(segment["p_paddr"])
        expected = np.frombuffer(segment.data()[:16], dtype=np.uint8)
    actual = await fixture.core_mini_axi.read(load_addr, len(expected))
    assert np.array_equal(actual, expected), "ELF load readback mismatch"
    dut._log.info("Stage6 ELF readback PASS at 0x%08x", load_addr)


async def preload_memory(fixture, group):
    offsets = [0, 4, 16, 28]
    offset = offsets[group % len(offsets)]
    for address, payload in {
        VEC_A_ADDR + offset: byte_pattern(0x11 + group, 3),
        VEC_B_ADDR + ((group * 4) % 32): byte_pattern(0x51 + group, 5),
        VEC_C_ADDR: byte_pattern(0x91 + group, 7),
        VEC_D_ADDR + offset: byte_pattern(0xD1 + group, 9),
        ZA_A_ADDR: byte_pattern(0x21 + group, 11),
        ZA_B_ADDR: byte_pattern(0x61 + group, 13),
    }.items():
        await fixture.core_mini_axi.write(address, payload)

    initial = {}
    for address in OUTPUTS.values():
        region = np.full(GUARD_BYTES + VECTOR_BYTES + GUARD_BYTES, GUARD_VALUE, dtype=np.uint8)
        await fixture.core_mini_axi.write(address - GUARD_BYTES, region)
        initial[address] = region
    return initial, offset


async def initialize_registers(dut, group, offset):
    msrf = msrf_mem_handle(dut)
    prf = prf_mem_handle(dut)
    zrf = zrf_mem_handle(dut)
    for register in range(32):
        msrf[register].value = 0
    msrf[3].value = VEC_A_ADDR + offset
    msrf[4].value = VEC_B_ADDR + ((group * 4) % 32)
    msrf[5].value = VEC_D_ADDR + offset
    msrf[6].value = VEC_C_ADDR
    msrf[8].value = ZA_A_ADDR
    msrf[9].value = ZA_B_ADDR
    msrf[15].value = VEC_D_ADDR + offset
    msrf[16].value = 0
    for register, address in OUTPUTS.items():
        msrf[register].value = address

    for register in range(8):
        prf[register].value = 0
    prf[5].value = 0xAAAA_AAAA_5555_5555
    prf[6].value = 0x0000_0000_FFFF_FFFF if group % 3 == 0 else 0xFFFF_FFFF_FFFF_FFFF
    prf[7].value = 0xFFFF_FFFF_FFFF_FFFF

    poison = int.from_bytes(bytes([0xC7]) * VECTOR_BYTES, "little")
    for register in range(32):
        zrf[register].value = poison
    zrf[29].value = int.from_bytes(bytes(fp32_vector(3)), "little")
    zrf[30].value = int.from_bytes(bytes(fp32_vector(1)), "little")
    zrf[31].value = int.from_bytes(bytes(fp32_vector(2)), "little")
    await RisingEdge(dut.io_aclk)


async def validate_output_guards(fixture, initial_regions):
    changed = 0
    for address, expected in initial_regions.items():
        actual = await fixture.core_mini_axi.read(address - GUARD_BYTES, len(expected))
        assert np.array_equal(actual[:GUARD_BYTES], expected[:GUARD_BYTES])
        assert np.array_equal(actual[-GUARD_BYTES:], expected[-GUARD_BYTES:])
        payload = actual[GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES]
        if np.any(payload != GUARD_VALUE):
            changed += 1
    assert changed > 0, "no Stage6 output payload changed"


def validate_records(group, suite):
    records = suite.collector.retired
    observed = tuple(record.inst for record in records)
    assert observed == expected_words(group), (
        f"Stage6 group {group:02d} retired sequence mismatch: "
        f"observed={[hex(word) for word in observed]}"
    )
    assert [r.retire_cycle for r in records] == sorted(r.retire_cycle for r in records)
    assert all(record.completion_cycle is not None for record in records)
    faults = [e for e in suite.logger.events if e.kind == EventKind.MEMORY_FAULT]
    assert not faults, f"unexpected Matrix memory faults: {faults}"
    requests = sum(e.kind == EventKind.MEMORY_REQUEST for e in suite.logger.events)
    responses = sum(e.kind == EventKind.MEMORY_RESPONSE for e in suite.logger.events)
    assert requests > 0 and responses > 0
    overlap = False
    for a in records:
        for b in records:
            if a.pipe != b.pipe and max(a.dispatch_cycle, b.dispatch_cycle) < min(a.retire_cycle, b.retire_cycle):
                overlap = True
    assert overlap, "no Compute/LSU overlap observed"
    return records, requests, responses


async def run_stage6_group(dut, group):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(ELF_RUNFILE)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {ELF_RUNFILE}"
    await load_and_check_elf(dut, fixture, elf_path)
    initial_regions, offset = await preload_memory(fixture, group)
    await fixture.write_word(START_SYMBOL, 0)
    await fixture.write_word(GROUP_SYMBOL, group)

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_for_status(dut, fixture, 0x1000)
    await initialize_registers(dut, group, offset)

    suite = MatrixMonitorSuite(dut)
    monitor_task = cocotb.start_soon(
        suite.run_until(
            lambda: suite.collector.retired_at_least(expected_words(group)),
            TRACE_TIMEOUT_CYCLES,
        )
    )
    await fixture.write_word(START_SYMBOL, START_MAGIC)
    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(dut)
    monitor_cycles = await monitor_task
    status = await read_status(fixture)
    assert cpu_state == "halted", f"CPU {cpu_state}, status=0x{status:08x}"
    assert status == 0x2000, f"Stage6 group {group:02d} status=0x{status:08x}"
    suite.checker.assert_clean()
    records, requests, responses = validate_records(group, suite)
    await validate_output_guards(fixture, initial_regions)
    suite.log_summary()
    suite.write_artifacts(f"matrix_compute_lsu_stage6_group_{group:02d}")
    await ClockCycles(dut.io_aclk, 2)
    dut._log.info(
        "Stage6 group %02d PASS retired=%d requests=%d responses=%d "
        "monitor_cycles=%d cpu_cycles=%d",
        group, len(records), requests, responses, monitor_cycles, elapsed_cycles,
    )


def _make_group_test(group):
    async def test(dut):
        await run_stage6_group(dut, group)

    test.__name__ = f"core_mini_matrix_compute_lsu_stage6_group_{group:02d}_dtc"
    return cocotb.test()(test)


for _group in range(GROUP_COUNT):
    globals()[f"core_mini_matrix_compute_lsu_stage6_group_{_group:02d}_dtc"] = _make_group_test(_group)
