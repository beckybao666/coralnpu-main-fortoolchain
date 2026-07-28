"""All-in-one instruction, cross, dependency, and overlap coverage."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile

from matrix_pipeline_monitor import EventKind, MatrixMonitorSuite


ELF_RUNFILE = "coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_compute_lsu_instruction_coverage_dtc.elf"
STATUS_SYMBOL = "matrix_compute_lsu_instruction_coverage_status"
START_SYMBOL = "matrix_compute_lsu_instruction_coverage_start"
GROUP_SYMBOL = "matrix_compute_lsu_instruction_coverage_group_id"
MAGIC = 0xC0DEC0DE
GROUP_COUNT = 40
CASES_PER_GROUP = 8
VECTOR_BYTES = 64
GUARD_BYTES = 32
GUARD_VALUE = 0xA5
TRACE_TIMEOUT_CYCLES = 120000
EXEC_TIMEOUT_CYCLES = 120000


def enc_zldr(rn, imm, zt):
    return (0x11 << 27) | ((imm & 0x1FF) << 18) | ((zt & 0x1F) << 12) | ((rn & 0x1F) << 7) | 0x5B


def enc_zld1(funct, rn, rm, pg, zt):
    return (funct << 27) | ((rm & 0x1F) << 22) | ((zt & 0x1F) << 17) | ((pg & 7) << 13) | ((rn & 0x1F) << 7) | 0x5B


def enc_zst1(funct, rn, rm, pg, zt):
    return enc_zld1(funct, rn, rm, pg, zt)


def enc_ld1(funct, rn, rm, pg, rs, tile, vertical):
    return ((funct << 27) | ((rm & 0x1F) << 22) | ((tile & 0xF) << 18) | ((pg & 7) << 15) | ((rs & 3) << 13) | ((vertical & 1) << 12) | ((rn & 0x1F) << 7) | 0x5B)


def enc_st1(funct, rn, rm, pg, rs, tile, vertical):
    return enc_ld1(funct, rn, rm, pg, rs, tile, vertical)


def enc_pldr(rn, imm, pt):
    return (0x12 << 27) | ((imm & 0x1FF) << 18) | ((pt & 0xF) << 12) | ((rn & 0x1F) << 7) | 0x5B


def enc_pstr(rn, imm, pt):
    return (0x18 << 27) | ((imm & 0x1FF) << 18) | ((pt & 7) << 12) | ((rn & 0x1F) << 7) | 0x5B


def enc_ldr(rn, rm):
    return (0x06 << 27) | ((rm & 0x1F) << 22) | ((rn & 0x1F) << 7) | 0x5B


def enc_str(rn, rm):
    return (0x0C << 27) | ((rm & 0x1F) << 22) | ((rn & 0x1F) << 7) | 0x5B


def enc_xlim(rd, imm, hi):
    return (0x3C << 25) | ((imm & 0xFFF) << 13) | ((hi & 1) << 12) | ((rd & 0x1F) << 7) | 0x2B


def enc_pset(pd, pattern):
    return (0x3D << 25) | ((pattern & 0xF) << 13) | ((pd & 7) << 7) | 0x5B


def enc_fmopas(zn, pm, pn, zm, zada):
    return (0x04 << 25) | ((zn & 0x1F) << 20) | ((pm & 7) << 17) | ((pn & 7) << 14) | ((zm & 0x1F) << 9) | ((zada & 3) << 7) | 0x2B


def enc_compute_word(funct, zn, zm, pm, pn, zada):
    return (funct << 25) | ((zn & 0x1F) << 20) | ((pm & 7) << 17) | ((pn & 7) << 14) | ((zm & 0x1F) << 9) | ((zada & 3) << 7) | 0x2B


COMPUTE_WORDS = {
    "SMOPA": 0x162F462B, "SMOPS": 0x184DCAAB,
    "FMOPAS": 0x0942AAAB, "FMOPSS": 0x0D8E332B,
    "FDOT2": 0x3B20822B, "FDOT4": 0x3CA0A42B, "FMLA32_2": 0x3F61C62B,
    "FMLA32_4": 0x42C10A2B, "FMLAL2": 0x47A2C22B, "FMLAL4": 0x4880642B,
    "SDOT2": 0x4BC30E2B, "SDOT4": 0x4C02202B, "UDOT2": 0x4FE3C42B,
    "UDOT4": 0x5022E62B, "SMLAL2": 0x5204062B, "SMLAL4": 0x5443202B,
    "SMLALL2": 0x5624C02B, "SMLALL4": 0x5863F02B, "UMLAL2": 0x5A45022B,
    "UMLAL4": 0x5C80242B, "UMLALL2": 0x5E65D02B, "UMLALL4": 0x60A0E02B,
    "MOVA_A2V": 0x72600A2B, "MOVA_V2A": 0x74018A2B,
    "MOVA_T2V_B": 0x26038A2B, "MOVA_T2V_H": 0x281BACAB,
    "MOVA_T2V_W": 0x2A23C72B, "MOVA_T2V_D": 0x2C3BF2AB,
    "MOVA_V2T_B": 0x31038A2B, "MOVA_V2T_H": 0x331BACAB,
    "MOVA_V2T_W": 0x3523C72B, "MOVA_V2T_D": 0x373BF2AB,
    "MOVA_T2V_B4": 0x6220042B, "MOVA_T2V_H4": 0x643830AB,
    "MOVA_T2V_W4": 0x6640412B, "MOVA_T2V_D4": 0x685861AB,
    "MOVA_V2T_B4": 0x6A02842B, "MOVA_V2T_H4": 0x6C0B30AB,
    "MOVA_V2T_W4": 0x6E00C12B, "MOVA_V2T_D4": 0x700961AB,
}


TEMPLATES = [
    (enc_xlim(20, 0x015, 1), enc_pset(7, 3), enc_zldr(3, 0, 0), enc_fmopas(0, 7, 7, 1, 0), enc_st1(0x0B, 10, 16, 7, 0, 0, 0)),
    (enc_pset(5, 5), enc_pldr(1, 0, 2), enc_pstr(11, 0, 2)),
    (enc_zldr(3, 1, 8), (0x17 << 27) | (1 << 18) | (8 << 12) | (12 << 7) | 0x5B),
    (enc_zld1(0x0D, 15, 16, 7, 1), enc_zst1(0x13, 17, 16, 7, 1)),
    (enc_zld1(0x0E, 15, 16, 7, 2), enc_zst1(0x14, 17, 16, 7, 2)),
    (enc_zld1(0x0F, 15, 16, 7, 3), enc_zst1(0x15, 17, 16, 7, 3)),
    (enc_zld1(0x10, 15, 16, 7, 4), enc_zst1(0x16, 17, 16, 7, 4)),
    (enc_ld1(1, 8, 16, 7, 0, 1, 0), enc_st1(7, 10, 16, 7, 0, 1, 0)),
    (enc_ld1(3, 8, 16, 7, 0, 1, 1), enc_st1(9, 10, 16, 7, 0, 1, 1)),
    (enc_ld1(5, 8, 16, 7, 0, 1, 0), enc_st1(11, 10, 16, 7, 0, 1, 0)),
    (enc_ld1(2, 8, 16, 7, 0, 1, 1), enc_st1(8, 10, 16, 7, 0, 1, 1)),
    (enc_ld1(4, 8, 16, 7, 0, 1, 0), enc_st1(10, 10, 16, 7, 0, 1, 0)),
    (enc_ldr(8, 16), enc_str(10, 16)),
]
TEMPLATES += [
    (COMPUTE_WORDS[name], COMPUTE_WORDS[name2])
    for name, name2 in [
        ("MOVA_T2V_B", "MOVA_V2T_B"), ("MOVA_T2V_H", "MOVA_V2T_H"),
        ("MOVA_T2V_W", "MOVA_V2T_W"), ("MOVA_T2V_D", "MOVA_V2T_D"),
        ("MOVA_T2V_B4", "MOVA_V2T_B4"), ("MOVA_T2V_H4", "MOVA_V2T_H4"),
        ("MOVA_T2V_W4", "MOVA_V2T_W4"), ("MOVA_T2V_D4", "MOVA_V2T_D4"),
        ("FMOPAS", "FMOPAS"), ("FMOPAS", "FMOPSS"), ("SMOPA", "SMOPS"),
        ("FDOT2", "FDOT4"), ("FMLA32_2", "FMLA32_4"),
        ("FMLAL2", "FMLAL4"), ("SDOT2", "SDOT4"), ("UDOT2", "UDOT4"),
        ("SMLAL2", "SMLAL4"), ("SMLALL2", "SMLALL4"),
        ("UMLAL2", "UMLAL4"), ("UMLALL2", "UMLALL4"),
        ("MOVA_A2V", "MOVA_V2A"),
    ]
]
TEMPLATES[21] = (0x7600002B, *TEMPLATES[21])
TEMPLATES += [
    (enc_pset(6, 1), enc_zld1(0x0D, 15, 16, 6, 29), enc_fmopas(29, 6, 6, 29, 2), enc_st1(7, 13, 16, 6, 0, 2, 0)),
    (0x7600002B, enc_fmopas(30, 7, 7, 31, 0), enc_st1(0x0B, 10, 16, 7, 0, 0, 0)),
    (enc_zldr(3, 0, 28), enc_fmopas(29, 7, 7, 29, 0), enc_st1(7, 13, 16, 7, 0, 0, 0)),
    (enc_ld1(5, 8, 16, 7, 0, 1, 0), enc_fmopas(30, 7, 7, 31, 0), enc_st1(0x0B, 10, 16, 7, 0, 1, 0)),
    (enc_zld1(0x0D, 15, 16, 7, 20), COMPUTE_WORDS["MOVA_T2V_B"], COMPUTE_WORDS["MOVA_V2T_B"]),
]
TEMPLATES.append((enc_pset(6, 1), enc_zld1(0x0D, 15, 16, 6, 29), enc_fmopas(29, 6, 6, 29, 2), enc_st1(7, 13, 16, 6, 0, 2, 0)))
assert len(TEMPLATES) == 40


def expected_words(group):
    return tuple(
        word
        for case in range(CASES_PER_GROUP)
        for word in TEMPLATES[(group + case * 5) % 40]
    )


def group_template_ids(group):
    return tuple((group + case * 5) % 40 for case in range(CASES_PER_GROUP))


def mem_handle(dut, paths, name):
    from matrix_pipeline_monitor import resolve_dut_path
    return resolve_dut_path(dut, paths, name)


def zrf_mem_handle(dut):
    return mem_handle(dut, ["core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem", "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem", "matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem"], "ZRF storage")


def prf_mem_handle(dut):
    return mem_handle(dut, ["core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem", "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem", "matrixCore.wrapper.u_backend.u_prf.u_prf.mem"], "PRF storage")


def msrf_mem_handle(dut):
    return mem_handle(dut, ["core.matrixCore.wrapper.u_backend.u_msrf.mem", "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_msrf.mem", "matrixCore.wrapper.u_backend.u_msrf.mem"], "MSRF storage")


async def read_status(fixture):
    value = await fixture.read_word(STATUS_SYMBOL)
    return int(value.view(np.uint32)[0])


async def wait_status(dut, fixture, expected):
    for _ in range(5000):
        if await read_status(fixture) == expected:
            return
        await RisingEdge(dut.io_aclk)
    raise AssertionError(f"status timeout expected=0x{expected:08x}")


async def halt_or_fault(dut):
    for cycle in range(1, EXEC_TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", EXEC_TIMEOUT_CYCLES


async def load_elf(dut, fixture, path):
    await fixture.load_elf_and_lookup_symbols(path, [STATUS_SYMBOL, START_SYMBOL, GROUP_SYMBOL])
    with open(path, "rb") as elf_file:
        segment = next(ELFFile(elf_file).iter_segments(type="PT_LOAD"))
        address = int(segment["p_paddr"])
        expected = np.frombuffer(segment.data()[:16], dtype=np.uint8)
    actual = await fixture.core_mini_axi.read(address, len(expected))
    assert np.array_equal(actual, expected), "ELF load readback mismatch"


async def setup(dut, fixture, group):
    msrf, prf, zrf = msrf_mem_handle(dut), prf_mem_handle(dut), zrf_mem_handle(dut)
    offset = (0, 4, 16, 28)[group % 4]
    addresses = {
        1: 0x00014000 + offset,
        3: 0x00014100 + offset,
        8: 0x00014500 + offset,
        10: 0x00015000 + offset,
        11: 0x00015400 + offset,
        12: 0x00015800 + offset,
        13: 0x00015C00 + offset,
        15: 0x00014200 + offset,
        16: 0,
        17: 0x00016000 + offset,
    }
    for i in range(32): msrf[i].value = 0
    for i, address in addresses.items(): msrf[i].value = address + (group % 4) * 4
    for i in range(8): prf[i].value = 0xFFFFFFFFFFFFFFFF if i in (6, 7) else 0
    prf[5].value = 0xAAAA5555AAAA5555
    poison = int.from_bytes(bytes([0xC7]) * VECTOR_BYTES, "little")
    for i in range(32): zrf[i].value = poison
    zrf[29].value = int.from_bytes(np.arange(3, 19, dtype="<f4").tobytes(), "little")
    zrf[30].value = int.from_bytes(np.arange(1, 17, dtype="<f4").tobytes(), "little")
    zrf[31].value = int.from_bytes(np.arange(2, 18, dtype="<f4").tobytes(), "little")
    for address in (addresses[1], addresses[3], addresses[8], addresses[15]):
        await fixture.core_mini_axi.write(
            address,
            np.arange(VECTOR_BYTES * 2, dtype=np.uint8),
        )
    initial_regions = {}
    for address in (
        addresses[10],
        addresses[11],
        addresses[12],
        addresses[13],
        addresses[17],
    ):
        region = np.full(
            GUARD_BYTES + VECTOR_BYTES + GUARD_BYTES,
            GUARD_VALUE,
            dtype=np.uint8,
        )
        await fixture.core_mini_axi.write(address - GUARD_BYTES, region)
        initial_regions[address] = region
    await RisingEdge(dut.io_aclk)
    return initial_regions


async def validate_memory(fixture, initial_regions):
    changed = 0
    for address, expected in initial_regions.items():
        actual = await fixture.core_mini_axi.read(
            address - GUARD_BYTES,
            len(expected),
        )
        assert np.array_equal(actual[:GUARD_BYTES], expected[:GUARD_BYTES]), (
            f"lower guard changed at 0x{address:08x}"
        )
        assert np.array_equal(actual[-GUARD_BYTES:], expected[-GUARD_BYTES:]), (
            f"upper guard changed at 0x{address:08x}"
        )
        payload = actual[GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES]
        if np.any(payload != GUARD_VALUE):
            changed += 1
    assert changed > 0, "instruction group produced no observable Store payload"


async def run_group(dut, group):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(ELF_RUNFILE)
    assert elf_path is not None
    await load_elf(dut, fixture, elf_path)
    await fixture.write_word(START_SYMBOL, 0)
    await fixture.write_word(GROUP_SYMBOL, group)
    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_status(dut, fixture, 0x1000)
    initial_regions = await setup(dut, fixture, group)
    suite = MatrixMonitorSuite(dut)
    monitor = cocotb.start_soon(suite.run_until(lambda: suite.collector.retired_at_least(expected_words(group)), TRACE_TIMEOUT_CYCLES))
    await fixture.write_word(START_SYMBOL, MAGIC)
    state, cycles = await halt_or_fault(dut)
    await monitor
    status = await read_status(fixture)
    assert state == "halted", f"group {group:02d}: CPU {state} after {cycles} cycles"
    assert status == 0x2000, f"group {group:02d}: status=0x{status:08x}"
    suite.checker.assert_clean()
    records = suite.collector.retired
    assert tuple(record.inst for record in records) == expected_words(group)
    assert [record.retire_cycle for record in records] == sorted(record.retire_cycle for record in records)
    assert all(record.completion_cycle is not None for record in records)
    assert not [event for event in suite.logger.events if event.kind == EventKind.MEMORY_FAULT]
    assert sum(event.kind == EventKind.MEMORY_REQUEST for event in suite.logger.events) > 0
    assert sum(event.kind == EventKind.MEMORY_RESPONSE for event in suite.logger.events) > 0
    overlap = any(
        a.pipe != b.pipe
        and max(a.dispatch_cycle, b.dispatch_cycle)
        < min(a.retire_cycle, b.retire_cycle)
        for a in records
        for b in records
    )
    if 36 in group_template_ids(group):
        assert overlap, "independent Compute/LSU template did not overlap"
    await validate_memory(fixture, initial_regions)
    suite.log_summary()
    suite.write_artifacts(f"matrix_compute_lsu_instruction_coverage_group_{group:02d}")
    await ClockCycles(dut.io_aclk, 2)
    dut._log.info("Instruction coverage group %02d PASS retired=%d", group, len(records))


def make_test(group):
    async def test(dut):
        await run_group(dut, group)
    test.__name__ = f"core_mini_matrix_compute_lsu_instruction_coverage_group_{group:02d}_dtc"
    return cocotb.test()(test)


for _group in range(GROUP_COUNT):
    globals()[f"core_mini_matrix_compute_lsu_instruction_coverage_group_{_group:02d}_dtc"] = make_test(_group)
