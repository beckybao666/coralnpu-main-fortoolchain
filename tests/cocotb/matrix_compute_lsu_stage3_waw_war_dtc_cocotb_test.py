"""Stage-3 WAW, WAR, and independent-overlap verification."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile

from matrix_pipeline_monitor import (
    EventKind,
    FunctionalCoverageModel,
    InstructionProgressLogger,
    MatrixMonitorSuite,
    read_za_64x64_bytes,
    resolve_dut_path,
    resolve_za_cell_handles,
)


ELF_RUNFILE = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_compute_lsu_stage3_waw_war_dtc.elf"
)
STATUS_SYMBOL = "matrix_compute_lsu_stage3_waw_war_status"
START_SYMBOL = "matrix_compute_lsu_stage3_waw_war_start"
START_MAGIC = 0xC0DEC0DE

VECTOR_BYTES = 64
GUARD_BYTES = 32
GUARD_VALUE = 0xA5
STARTUP_TIMEOUT_CYCLES = 5000
TRACE_TIMEOUT_CYCLES = 50000
EXEC_TIMEOUT_CYCLES = 50000
EXPECTED_XZEROT_COUNT = 4

PRED_A_ADDR = 0x0001_4000
PRED_B_ADDR = 0x0001_4020
VEC_A_ADDR = 0x0001_4100
VEC_B_ADDR = 0x0001_4200
VEC_C_ADDR = 0x0001_4300
VEC_D_ADDR = 0x0001_4400
ZA_A_ADDR = 0x0001_4500
ZA_B_ADDR = 0x0001_4600

OUTPUT_Z_WAR = 0x0001_5000
OUTPUT_P_WAR = 0x0001_5100
OUTPUT_WAW_A1 = 0x0001_5200
OUTPUT_WAW_A2 = 0x0001_5300
OUTPUT_WAR_A = 0x0001_5400

RN_ADDR = {
    1: PRED_A_ADDR,
    2: PRED_B_ADDR,
    3: VEC_A_ADDR,
    4: VEC_B_ADDR,
    5: VEC_C_ADDR,
    6: OUTPUT_Z_WAR,
    7: OUTPUT_P_WAR,
    8: ZA_A_ADDR,
    9: ZA_B_ADDR,
    10: OUTPUT_WAW_A1,
    11: OUTPUT_WAW_A2,
    12: 0,
    13: OUTPUT_WAR_A,
    14: PRED_A_ADDR,
    15: VEC_D_ADDR,
    16: 0,
    20: 0,
    21: VEC_D_ADDR,
}

PRED_A = 0x0F0F_F0F0_55AA_33CC
PRED_B = 0x3333_CCCC_A5A5_5A5A
PRED_OLD_P4 = 0x5555_5555_5555_5555
PSET_PATTERN_5 = 0xA5A5_A5A5_A5A5_A5A5
PSET_PATTERN_3 = 0x5555_5555_5555_5555


def byte_pattern(seed, step):
    return np.asarray(
        [(seed + step * index) & 0xFF for index in range(VECTOR_BYTES)],
        dtype=np.uint8,
    )


def fp32_vector(start):
    values = np.arange(start, start + 16, dtype="<f4")
    return np.frombuffer(values.tobytes(), dtype=np.uint8).copy()


VEC_A = byte_pattern(0x21, 3)
VEC_B = byte_pattern(0x82, 5)
VEC_C = byte_pattern(0x43, 7)
VEC_D = byte_pattern(0xC4, 9)
ZA_A = byte_pattern(0x15, 11)
ZA_B = byte_pattern(0x96, 13)
OLD_Z16 = byte_pattern(0x31, 5)
OLD_Z17 = byte_pattern(0x52, 7)
OLD_Z18 = byte_pattern(0x73, 9)
Z29_INDEPENDENT = fp32_vector(3)
Z30_COMPUTE = fp32_vector(1)
Z31_COMPUTE = fp32_vector(2)


def encode_mlim(rd, imm12, hi):
    return (
        (0x3C << 25)
        | ((imm12 & 0xFFF) << 13)
        | ((hi & 1) << 12)
        | ((rd & 0x1F) << 7)
        | 0x2B
    )


def encode_pset(pd, pattern):
    return (
        (0x3D << 25)
        | ((pattern & 0xF) << 13)
        | ((pd & 0x7) << 7)
        | 0x5B
    )


def encode_pldr(rn, imm9, pt):
    return (
        (0x12 << 27)
        | ((imm9 & 0x1FF) << 18)
        | ((pt & 0x7) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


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


def encode_zstr(rn, imm9, zt):
    return (
        (0x17 << 27)
        | ((imm9 & 0x1FF) << 18)
        | ((zt & 0x1F) << 12)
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
WORD_MOVA_V2T_Z16_SLICE5 = 0x31038A2B

OPS = []


def add(name, word, pipe, commit):
    OPS.append({"name": name, "word": word, "pipe": pipe, "commit": commit})


def add_blocker(name, predicate=7, zada=3):
    add(
        name,
        encode_fmopas(30, predicate, predicate, 31, zada),
        "compute",
        "za",
    )


add_blocker("WAW-P0 blocker")
add("WAW-P0 producer PLDR P2 A", encode_pldr(1, 0, 2), "lsu", "prf")
add("WAW-P0 consumer PLDR P2 B", encode_pldr(2, 0, 2), "lsu", "prf")

add_blocker("WAW-P1 blocker")
add("WAW-P1 producer PSET P3 A", encode_pset(3, 5), "immediate", "prf")
add("WAW-P1 consumer PLDR P3 B", encode_pldr(2, 0, 3), "lsu", "prf")

add_blocker("WAW-Z0 blocker")
add("WAW-Z0 producer ZLDR Z8 A", encode_zldr(3, 0, 8), "lsu", "zrf")
add("WAW-Z0 consumer ZLDR Z8 B", encode_zldr(4, 0, 8), "lsu", "zrf")

add("WAW-Z1 setup LD1B slice5 A", encode_ld1b(8, 16, 7, 0, 5, 0), "lsu", "za")
add(
    "WAW-Z1 producer MOVA Z10 A",
    encode_mova_t2v_b(10, 7, 0, 0, 5),
    "compute",
    "zrf",
)
add("WAW-Z1 consumer ZLDR Z10 B", encode_zldr(4, 0, 10), "lsu", "zrf")

add("WAW-Z2 setup LD1B slice6 B", encode_ld1b(9, 16, 7, 0, 6, 0), "lsu", "za")
add("WAW-Z2 producer ZLDR Z11 A", encode_zldr(3, 0, 11), "lsu", "zrf")
add(
    "WAW-Z2 consumer MOVA Z11 B",
    encode_mova_t2v_b(11, 7, 0, 0, 6),
    "compute",
    "zrf",
)

add("WAW-A0 setup ZERO", WORD_ZERO, "compute", "za")
add("WAW-A0 producer LD1B A", encode_ld1b(8, 16, 7, 0, 1, 0), "lsu", "za")
add("WAW-A0 consumer LD1B B", encode_ld1b(9, 16, 7, 0, 1, 0), "lsu", "za")
add(
    "WAW-A0 observer MOVA Z20",
    encode_mova_t2v_b(20, 7, 0, 0, 1),
    "compute",
    "zrf",
)

add("WAW-A1 setup ZERO", WORD_ZERO, "compute", "za")
add("WAW-A1 producer FMOPAS", encode_fmopas(30, 7, 7, 31, 0), "compute", "za")
add("WAW-A1 consumer FMOPAS", encode_fmopas(30, 7, 7, 31, 0), "compute", "za")
add("WAW-A1 observer ST1W", encode_st1w(10, 16, 7, 0, 0, 0, 0), "lsu", "za")

add("WAW-A2 producer FMOPAS", encode_fmopas(30, 7, 7, 31, 1), "compute", "za")
add("WAW-A2 consumer ZERO", WORD_ZERO, "compute", "za")
add("WAW-A2 observer ST1B", encode_st1b(11, 16, 7, 0, 0, 0), "lsu", "za")

add(
    "WAR-Z0 reader MOVA V2T Z16",
    WORD_MOVA_V2T_Z16_SLICE5,
    "compute",
    "za",
)
add("WAR-Z0 writer ZLDR Z16", encode_zldr(4, 0, 16), "lsu", "zrf")
add(
    "WAR-Z0 observer MOVA Z21",
    encode_mova_t2v_b(21, 7, 0, 0, 5),
    "compute",
    "zrf",
)

add("WAR-Z1 reader ZSTR Z17", encode_zstr(6, 0, 17), "lsu", None)
add("WAR-Z1 writer ZLDR Z17", encode_zldr(4, 0, 17), "lsu", "zrf")

add("WAR-P0 reader ZST1B P4", encode_zst1b(7, 16, 4, 18), "lsu", None)
add("WAR-P0 writer PLDR P4", encode_pldr(2, 0, 4), "lsu", "prf")

add("WAR-A0 setup LD1B A", encode_ld1b(8, 16, 7, 0, 2, 0), "lsu", "za")
add("WAR-A0 reader ST1B", encode_st1b(13, 16, 7, 0, 2, 0), "lsu", "za")
add("WAR-A0 writer ZERO", WORD_ZERO, "compute", "za")
add(
    "WAR-A0 observer MOVA Z22",
    encode_mova_t2v_b(22, 7, 0, 0, 2),
    "compute",
    "zrf",
)

add("OVL-0 LSU ZLD1B", encode_zld1b(15, 16, 7, 23), "lsu", "zrf")
add("OVL-0 Compute FMOPAS", encode_fmopas(30, 7, 7, 31, 2), "compute", "za")

add_blocker("OVL-1 blocker")
add("OVL-1 producer PLDR P5", encode_pldr(14, 0, 5), "lsu", "prf")
add("OVL-1 independent ZLDR Z24", encode_zldr(15, 0, 24), "lsu", "zrf")
add("OVL-1 consumer ZLD1B Z25", encode_zld1b(15, 16, 5, 25), "lsu", "zrf")

add("OVL-2 first Compute", encode_fmopas(30, 7, 7, 31, 0), "compute", "za")
add("OVL-2 independent ZLDR Z26", encode_zldr(15, 0, 26), "lsu", "zrf")
add("OVL-2 second Compute", encode_fmopas(30, 7, 7, 31, 1), "compute", "za")

add_blocker("IND-P blocker", predicate=6)
add("IND-P producer PSET P7", encode_pset(7, 3), "immediate", "prf")
add("IND-P consumer ZLD1B P6", encode_zld1b(15, 16, 6, 27), "lsu", "zrf")

add("IND-Z producer ZLDR Z28", encode_zldr(15, 0, 28), "lsu", "zrf")
add("IND-Z consumer FMOPAS Z29", encode_fmopas(29, 6, 6, 29, 2), "compute", "za")

add_blocker("IND-M blocker", predicate=6)
add("IND-M producer MLIM R20", encode_mlim(20, 0x015, 1), "immediate", "msrf")
add("IND-M consumer ZLDR R21", encode_zldr(21, 0, 29), "lsu", "zrf")

add("ZA-GLOBAL producer slice3", encode_ld1b(8, 16, 6, 0, 3, 0), "lsu", "za")
add("ZA-GLOBAL consumer slice4", encode_ld1b(9, 16, 6, 0, 4, 0), "lsu", "za")

EXPECTED_MATRIX_WORDS = tuple(op["word"] for op in OPS)

WAW_CASES = (
    ("WAW-P0", "WAW-P0 producer PLDR P2 A", "WAW-P0 consumer PLDR P2 B"),
    ("WAW-P1", "WAW-P1 producer PSET P3 A", "WAW-P1 consumer PLDR P3 B"),
    ("WAW-Z0", "WAW-Z0 producer ZLDR Z8 A", "WAW-Z0 consumer ZLDR Z8 B"),
    ("WAW-Z1", "WAW-Z1 producer MOVA Z10 A", "WAW-Z1 consumer ZLDR Z10 B"),
    ("WAW-Z2", "WAW-Z2 producer ZLDR Z11 A", "WAW-Z2 consumer MOVA Z11 B"),
    ("WAW-A0", "WAW-A0 producer LD1B A", "WAW-A0 consumer LD1B B"),
    ("WAW-A1", "WAW-A1 producer FMOPAS", "WAW-A1 consumer FMOPAS"),
    ("WAW-A2", "WAW-A2 producer FMOPAS", "WAW-A2 consumer ZERO"),
)

WAR_CASES = (
    ("WAR-Z0", "WAR-Z0 reader MOVA V2T Z16", "WAR-Z0 writer ZLDR Z16", False),
    ("WAR-Z1", "WAR-Z1 reader ZSTR Z17", "WAR-Z1 writer ZLDR Z17", False),
    ("WAR-P0", "WAR-P0 reader ZST1B P4", "WAR-P0 writer PLDR P4", False),
    ("WAR-A0", "WAR-A0 reader ST1B", "WAR-A0 writer ZERO", True),
)

OVERLAP_CASES = (
    ("OVL-0", "OVL-0 LSU ZLD1B", "OVL-0 Compute FMOPAS"),
    ("OVL-1", "OVL-1 producer PLDR P5", "OVL-1 independent ZLDR Z24"),
    ("OVL-2", "OVL-2 first Compute", "OVL-2 independent ZLDR Z26"),
)

EXECUTION_OVERLAP_CASES = {
    "OVL-0": ("OVL-0 LSU ZLD1B", "OVL-0 Compute FMOPAS"),
    "OVL-2": ("OVL-2 independent ZLDR Z26", "OVL-2 first Compute"),
}

INDEPENDENT_CASES = (
    ("IND-P", "IND-P producer PSET P7", "IND-P consumer ZLD1B P6"),
    ("IND-Z", "IND-Z producer ZLDR Z28", "IND-Z consumer FMOPAS Z29"),
    ("IND-M", "IND-M producer MLIM R20", "IND-M consumer ZLDR R21"),
)

SNAPSHOT_SPECS = {
    "WAW-P0 producer PLDR P2 A": ("prf", 2),
    "WAW-P0 consumer PLDR P2 B": ("prf", 2),
    "WAW-P1 producer PSET P3 A": ("prf", 3),
    "WAW-P1 consumer PLDR P3 B": ("prf", 3),
    "WAW-Z0 producer ZLDR Z8 A": ("zrf", 8),
    "WAW-Z0 consumer ZLDR Z8 B": ("zrf", 8),
    "WAW-Z1 producer MOVA Z10 A": ("zrf", 10),
    "WAW-Z1 consumer ZLDR Z10 B": ("zrf", 10),
    "WAW-Z2 producer ZLDR Z11 A": ("zrf", 11),
    "WAW-Z2 consumer MOVA Z11 B": ("zrf", 11),
}

ZA_INTERMEDIATE_SNAPSHOT_SPECS = {
    "WAW-A0 producer LD1B A": ("za", None),
    "WAW-A1 producer FMOPAS": ("za", None),
    "WAW-A2 producer FMOPAS": ("za", None),
}
SNAPSHOT_SPECS.update(ZA_INTERMEDIATE_SNAPSHOT_SPECS)


class RegisterCommitSnapshots:
    def __init__(self, prf, zrf, za_cells):
        self.prf = prf
        self.zrf = zrf
        self.za_cells = za_cells
        self.retire_index = 0
        self.values = {}
        self.pending = []

    def _capture_completed_writes(self, cycle):
        remaining = []
        for retire_cycle, name, resource, register in self.pending:
            if cycle > retire_cycle:
                handle = (
                    self.prf[register]
                    if resource == "prf"
                    else self.zrf[register]
                )
                self.values[name] = int(handle.value)
            else:
                remaining.append((retire_cycle, name, resource, register))
        self.pending = remaining

    def on_event(self, event):
        self._capture_completed_writes(event.cycle)
        if event.kind != EventKind.RETIRE:
            return
        op = OPS[self.retire_index]
        self.retire_index += 1
        spec = SNAPSHOT_SPECS.get(op["name"])
        if spec is not None:
            resource, register = spec
            if resource == "za":
                self.values[op["name"]] = read_za_64x64_bytes(
                    self.za_cells
                )
            else:
                self.pending.append(
                    (event.cycle, op["name"], resource, register)
                )

async def load_and_check_elf(dut, fixture, elf_path):
    await fixture.load_elf_and_lookup_symbols(
        elf_path, [STATUS_SYMBOL, START_SYMBOL]
    )
    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(segment["p_paddr"])
        expected = np.frombuffer(segment.data()[:16], dtype=np.uint8)
    actual = await fixture.core_mini_axi.read(load_addr, len(expected))
    assert np.array_equal(actual, expected), "ELF load readback mismatch"
    dut._log.info("ELF readback PASS at 0x%08x", load_addr)


async def read_status(fixture):
    value = await fixture.read_word(STATUS_SYMBOL)
    return int(value.view(np.uint32)[0])


async def wait_for_status(dut, fixture, expected):
    last = 0
    for cycle in range(STARTUP_TIMEOUT_CYCLES):
        if cycle % 16 == 0:
            last = await read_status(fixture)
            if last == expected:
                return cycle
        await RisingEdge(dut.io_aclk)
    raise AssertionError(
        f"status timeout: expected=0x{expected:08x}, last=0x{last:08x}"
    )


async def wait_until_halt_or_fault(dut):
    for cycle in range(1, EXEC_TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", EXEC_TIMEOUT_CYCLES


def msrf_mem_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_msrf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_msrf.mem",
            "matrixCore.wrapper.u_backend.u_msrf.mem",
        ],
        "MSRF storage",
    )


def prf_mem_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
            "matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
        ],
        "PRF storage",
    )


def zrf_mem_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
            "matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        ],
        "ZRF storage",
    )


async def observe_xzerot_execution(dut):
    backend = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
            "matrixCore.wrapper.u_backend",
        ],
        "Matrix backend",
    )
    za_cell = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[0].COL[0].u_PE_Node.u_ZA_Mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_compute."
            "u_pe_za_array.u_pe_array.ROW[0].COL[0].u_PE_Node.u_ZA_Mem",
            "matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[0].COL[0].u_PE_Node.u_ZA_Mem",
        ],
        "ZA physical sample cell",
    )
    observations = []
    for cycle in range(TRACE_TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()
        if int(backend.comp_ex_valid.value) and int(
            backend.comp_ex_ready.value
        ):
            uop = int(backend.comp_ex_uop.value)
            funct = (uop >> 64) & 0x7F
            if funct == 0x3B:
                inst_type = (uop >> 63) & 1
                rob_idx = int(backend.comp_ex_rob_idx.value)
                before = int(za_cell.o_za_val_0.value)
                assert inst_type == 1, (
                    "XZEROT reached compute execution with inst_type=0; "
                    "decode/encoding mismatch"
                )
                await RisingEdge(dut.io_aclk)
                await ReadOnly()
                after = int(za_cell.o_za_val_0.value)
                dut._log.info(
                    "XZEROT EXEC cycle=%d rob=%d uop=0x%018x "
                    "za_cell_before=0x%08x za_cell_after=0x%08x",
                    cycle,
                    rob_idx,
                    uop,
                    before,
                    after,
                )
                assert after == 0, (
                    "XZEROT physical clear failed: "
                    f"rob={rob_idx} before=0x{before:08x} "
                    f"after=0x{after:08x}"
                )
                observations.append((cycle, rob_idx, before, after))
                if len(observations) == EXPECTED_XZEROT_COUNT:
                    return observations
    raise AssertionError(
        "XZEROT execution count mismatch: "
        f"observed={len(observations)} expected={EXPECTED_XZEROT_COUNT}"
    )


async def observe_compute_lsu_execution_overlap(dut):
    backend = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
            "matrixCore.wrapper.u_backend",
        ],
        "Matrix backend",
    )
    active_compute_rob = None
    active_lsu_rob = None
    overlaps = []

    for cycle in range(TRACE_TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()

        if int(backend.comp_ex_valid.value) and int(
            backend.comp_ex_ready.value
        ):
            active_compute_rob = int(backend.comp_ex_rob_idx.value)
        if int(backend.lsu_exec_valid.value) and int(
            backend.lsu_exec_ready.value
        ):
            active_lsu_rob = int(backend.lsu_exec_rob_idx.value)

        if active_compute_rob is not None and active_lsu_rob is not None:
            overlaps.append(
                {
                    "cycle": cycle,
                    "compute_rob": active_compute_rob,
                    "lsu_rob": active_lsu_rob,
                }
            )

        if int(backend.comp_wb_we.value) and int(backend.comp_wb_ack.value):
            completed_rob = int(backend.comp_wb_rob_idx.value)
            if active_compute_rob == completed_rob:
                active_compute_rob = None
        if int(backend.lsu_wb_we.value) and int(backend.lsu_wb_ack.value):
            completed_rob = int(backend.lsu_wb_rob_idx.value)
            if active_lsu_rob == completed_rob:
                active_lsu_rob = None
        if int(backend.lsu_done_raw_valid.value):
            completed_rob = int(backend.lsu_done_raw_rob_idx.value)
            if active_lsu_rob == completed_rob:
                active_lsu_rob = None

        if int(dut.io_halted.value) or int(dut.io_fault.value):
            return overlaps

    raise AssertionError("Compute/LSU execution overlap observation timed out")


async def observe_waw_a2_zero_store_path(dut):
    backend = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
            "matrixCore.wrapper.u_backend",
        ],
        "Matrix backend",
    )
    lsu = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_lsu",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_lsu",
            "matrixCore.wrapper.u_backend.u_lsu",
        ],
        "Matrix LSU",
    )
    za_cell = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[0].COL[0].u_PE_Node.u_ZA_Mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_compute."
            "u_pe_za_array.u_pe_array.ROW[0].COL[0].u_PE_Node.u_ZA_Mem",
            "matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[0].COL[0].u_PE_Node.u_ZA_Mem",
        ],
        "ZA physical sample cell",
    )

    zero_count = 0
    read_capture = None
    memory_beats = []
    for cycle in range(TRACE_TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()

        if int(backend.comp_ex_valid.value) and int(
            backend.comp_ex_ready.value
        ):
            uop = int(backend.comp_ex_uop.value)
            if ((uop >> 64) & 0x7F) == 0x3B:
                zero_count += 1

        if zero_count >= 3 and read_capture is None and int(
            backend.arb_za_rd_en.value
        ):
            za_rdata = int(backend.za_lsu_rdata.value)
            read_capture = {
                "cycle": cycle,
                "za_cell": int(za_cell.o_za_val_0.value),
                "za_rdata": za_rdata,
                "lsu_data_before": int(lsu.data_buf_q.value),
            }
            dut._log.info(
                "WAW-A2 ZA READ cycle=%d cell=0x%08x "
                "za_rdata_low64B=%s lsu_data_before_low64B=%s",
                cycle,
                read_capture["za_cell"],
                za_rdata.to_bytes(256, "little")[:VECTOR_BYTES].hex(),
                read_capture["lsu_data_before"]
                .to_bytes(256, "little")[:VECTOR_BYTES]
                .hex(),
            )
            await RisingEdge(dut.io_aclk)
            await ReadOnly()
            read_capture["lsu_data_after"] = int(lsu.data_buf_q.value)
            dut._log.info(
                "WAW-A2 LSU CAPTURE cycle=%d lsu_data_after_low64B=%s",
                cycle + 1,
                read_capture["lsu_data_after"]
                .to_bytes(256, "little")[:VECTOR_BYTES]
                .hex(),
            )

        if (
            read_capture is not None
            and int(backend.o_mem_req_valid.value)
            and int(backend.i_mem_req_ready.value)
            and int(backend.o_mem_req_write.value)
        ):
            address = int(backend.o_mem_req_addr.value)
            if OUTPUT_WAW_A2 <= address < OUTPUT_WAW_A2 + VECTOR_BYTES:
                data = int(backend.o_mem_req_data.value)
                memory_beats.append(
                    {
                        "cycle": cycle,
                        "address": address,
                        "data": data,
                        "wstrb": int(backend.o_mem_req_wstrb.value),
                        "last": int(backend.o_mem_req_last.value),
                    }
                )
                dut._log.info(
                    "WAW-A2 MEM WRITE cycle=%d addr=0x%08x "
                    "data=%s wstrb=0x%08x last=%d",
                    cycle,
                    address,
                    data.to_bytes(32, "little").hex(),
                    memory_beats[-1]["wstrb"],
                    memory_beats[-1]["last"],
                )
                if memory_beats[-1]["last"]:
                    return {
                        "read": read_capture,
                        "memory_beats": memory_beats,
                    }

    raise AssertionError(
        "WAW-A2 ZERO-to-ST1B path observation timed out: "
        f"zero_count={zero_count} read_capture={read_capture is not None} "
        f"memory_beats={len(memory_beats)}"
    )


async def initialize_registers(dut):
    msrf = msrf_mem_handle(dut)
    prf = prf_mem_handle(dut)
    zrf = zrf_mem_handle(dut)

    for register in range(32):
        msrf[register].value = 0
    for register, address in RN_ADDR.items():
        msrf[register].value = address

    for register in range(8):
        prf[register].value = 0
    prf[4].value = PRED_OLD_P4
    prf[6].value = 0xFFFF_FFFF_FFFF_FFFF
    prf[7].value = 0xFFFF_FFFF_FFFF_FFFF

    poison = int.from_bytes(bytes([0xC7]) * VECTOR_BYTES, "little")
    for register in range(30):
        zrf[register].value = poison
    zrf[16].value = int.from_bytes(bytes(OLD_Z16), "little")
    zrf[17].value = int.from_bytes(bytes(OLD_Z17), "little")
    zrf[18].value = int.from_bytes(bytes(OLD_Z18), "little")
    zrf[29].value = int.from_bytes(bytes(Z29_INDEPENDENT), "little")
    zrf[30].value = int.from_bytes(bytes(Z30_COMPUTE), "little")
    zrf[31].value = int.from_bytes(bytes(Z31_COMPUTE), "little")
    await RisingEdge(dut.io_aclk)
    return msrf, prf, zrf


async def preload_memory(fixture):
    await fixture.core_mini_axi.write(
        PRED_A_ADDR,
        np.frombuffer(PRED_A.to_bytes(8, "little"), dtype=np.uint8),
    )
    await fixture.core_mini_axi.write(
        PRED_B_ADDR,
        np.frombuffer(PRED_B.to_bytes(8, "little"), dtype=np.uint8),
    )
    for address, vector in (
        (VEC_A_ADDR, VEC_A),
        (VEC_B_ADDR, VEC_B),
        (VEC_C_ADDR, VEC_C),
        (VEC_D_ADDR, VEC_D),
        (ZA_A_ADDR, ZA_A),
        (ZA_B_ADDR, ZA_B),
    ):
        await fixture.core_mini_axi.write(address, vector)

    initial_regions = {}
    for address in (
        OUTPUT_Z_WAR,
        OUTPUT_P_WAR,
        OUTPUT_WAW_A1,
        OUTPUT_WAW_A2,
        OUTPUT_WAR_A,
    ):
        region = np.full(
            GUARD_BYTES + VECTOR_BYTES + GUARD_BYTES,
            GUARD_VALUE,
            dtype=np.uint8,
        )
        await fixture.core_mini_axi.write(address - GUARD_BYTES, region)
        initial_regions[address] = region
    return initial_regions


def frontdoor_stalls(suite, record, start_cycle):
    return [
        event
        for event in suite.logger.events
        if event.kind == EventKind.FRONTDOOR_STALL
        and event.pc == record.pc
        and event.inst == record.inst
        and start_cycle <= event.cycle < record.dispatch_cycle
    ]


def scoreboard_only_stalls(suite, record, start_cycle):
    stalls = frontdoor_stalls(suite, record, start_cycle)
    ready_key = (
        "compute_ready" if record.pipe == "compute" else "lsu_ready"
    )
    return [
        event
        for event in stalls
        if event.payload["rob_ready"] and event.payload[ready_key]
    ]


def validate_records(dut, suite, snapshots, execution_overlaps):
    records = suite.collector.retired
    observed_words = tuple(record.inst for record in records)
    assert observed_words == EXPECTED_MATRIX_WORDS, (
        "retired Matrix sequence mismatch: "
        f"observed={[hex(word) for word in observed_words]}"
    )
    assert tuple(event.inst for event in suite.collector.frontdoor_events) == (
        EXPECTED_MATRIX_WORDS
    )

    by_name = {}
    for op, record in zip(OPS, records):
        assert record.pipe == op["pipe"], (
            f"{op['name']} pipe={record.pipe}, expected={op['pipe']}"
        )
        if op["commit"] is not None:
            assert op["commit"] in record.commit_kinds, (
                f"{op['name']} commits={record.commit_kinds}"
            )
        assert record.completion_cycle is not None
        assert record.retire_cycle is not None
        by_name[op["name"]] = record

    execution_overlap_evidence = {}
    for bin_name, (lsu_name, compute_name) in EXECUTION_OVERLAP_CASES.items():
        lsu_record = by_name[lsu_name]
        compute_record = by_name[compute_name]
        lsu_rob = lsu_record.rob_idx
        compute_rob = compute_record.rob_idx
        overlap_start = max(
            lsu_record.dispatch_cycle, compute_record.dispatch_cycle
        )
        overlap_end = min(
            lsu_record.retire_cycle, compute_record.retire_cycle
        )
        matching = [
            item
            for item in execution_overlaps
            if item["lsu_rob"] == lsu_rob
            and item["compute_rob"] == compute_rob
            and overlap_start <= item["cycle"] <= overlap_end
        ]
        assert matching, (
            f"{bin_name} had no Compute/LSU execution-level overlap: "
            f"lsu_rob={lsu_rob} compute_rob={compute_rob}"
        )
        execution_overlap_evidence[bin_name] = matching

    coverage = FunctionalCoverageModel(
        "Matrix Stage-3 WAW/WAR/independent overlap coverage"
    )
    for bin_name, _, _ in WAW_CASES:
        coverage.define_bin(bin_name, dependency="WAW")
    for bin_name, _, _, _ in WAR_CASES:
        coverage.define_bin(bin_name, dependency="WAR")
    for bin_name, _, _ in OVERLAP_CASES:
        coverage.define_bin(bin_name, dependency="overlap")
    for bin_name, _, _ in INDEPENDENT_CASES:
        coverage.define_bin(bin_name, dependency="independent")
    coverage.define_bin("ZA-GLOBAL", dependency="architectural_contract")

    for bin_name, producer_name, consumer_name in WAW_CASES:
        producer = by_name[producer_name]
        consumer = by_name[consumer_name]
        stalls = frontdoor_stalls(suite, consumer, producer.dispatch_cycle)
        scoreboard_stalls = scoreboard_only_stalls(
            suite, consumer, producer.dispatch_cycle
        )
        assert producer.dispatch_cycle < consumer.dispatch_cycle
        assert consumer.dispatch_cycle >= producer.retire_cycle, (
            f"{bin_name} consumer dispatched before producer retired"
        )
        assert stalls, f"{bin_name} did not visibly stall"
        assert scoreboard_stalls, (
            f"{bin_name} only stalled because the ROB or "
            f"{consumer.pipe} pipeline was unavailable"
        )
        coverage.hit(
            bin_name,
            producer_retire=producer.retire_cycle,
            consumer_dispatch=consumer.dispatch_cycle,
            stall_cycles=len(stalls),
            scoreboard_only_cycles=len(scoreboard_stalls),
        )

    expected_snapshots = {
        "WAW-P0 producer PLDR P2 A": PRED_A,
        "WAW-P0 consumer PLDR P2 B": PRED_B,
        "WAW-P1 producer PSET P3 A": PSET_PATTERN_5,
        "WAW-P1 consumer PLDR P3 B": PRED_B,
        "WAW-Z0 producer ZLDR Z8 A": int.from_bytes(bytes(VEC_A), "little"),
        "WAW-Z0 consumer ZLDR Z8 B": int.from_bytes(bytes(VEC_B), "little"),
        "WAW-Z1 producer MOVA Z10 A": int.from_bytes(bytes(ZA_A), "little"),
        "WAW-Z1 consumer ZLDR Z10 B": int.from_bytes(bytes(VEC_B), "little"),
        "WAW-Z2 producer ZLDR Z11 A": int.from_bytes(bytes(VEC_A), "little"),
        "WAW-Z2 consumer MOVA Z11 B": int.from_bytes(bytes(ZA_B), "little"),
    }
    assert not snapshots.pending, (
        f"commit snapshots still pending after trace: {snapshots.pending}"
    )
    assert snapshots.values.keys() == SNAPSHOT_SPECS.keys()
    for name, expected in expected_snapshots.items():
        assert snapshots.values[name] == expected, (
            f"{name} intermediate commit value mismatch"
        )

    for bin_name, reader_name, writer_name, conservative in WAR_CASES:
        reader = by_name[reader_name]
        writer = by_name[writer_name]
        assert reader.dispatch_cycle < writer.dispatch_cycle
        if conservative:
            stalls = frontdoor_stalls(suite, writer, reader.dispatch_cycle)
            assert writer.dispatch_cycle >= reader.retire_cycle, (
                f"{bin_name} violated the retained global ZA lock"
            )
            assert stalls, f"{bin_name} did not exercise ZA serialization"
        else:
            assert writer.dispatch_cycle < reader.retire_cycle, (
                f"{bin_name} did not overlap the unresolved reader"
            )
        coverage.hit(
            bin_name,
            reader_dispatch=reader.dispatch_cycle,
            reader_retire=reader.retire_cycle,
            writer_dispatch=writer.dispatch_cycle,
            conservative=conservative,
        )

    ovl0_lsu = by_name["OVL-0 LSU ZLD1B"]
    ovl0_compute = by_name["OVL-0 Compute FMOPAS"]
    assert max(ovl0_lsu.dispatch_cycle, ovl0_compute.dispatch_cycle) < min(
        ovl0_lsu.retire_cycle, ovl0_compute.retire_cycle
    )
    coverage.hit(
        "OVL-0",
        lsu_rob=ovl0_lsu.rob_idx,
        compute_rob=ovl0_compute.rob_idx,
        execution_overlap_cycles=len(execution_overlap_evidence["OVL-0"]),
        first_execution_overlap_cycle=execution_overlap_evidence["OVL-0"][0][
            "cycle"
        ],
    )

    ovl1_producer = by_name["OVL-1 producer PLDR P5"]
    ovl1_independent = by_name["OVL-1 independent ZLDR Z24"]
    ovl1_consumer = by_name["OVL-1 consumer ZLD1B Z25"]
    assert ovl1_independent.dispatch_cycle < ovl1_producer.retire_cycle
    assert ovl1_consumer.dispatch_cycle >= ovl1_producer.retire_cycle
    assert ovl1_independent.dispatch_cycle < ovl1_consumer.dispatch_cycle
    coverage.hit(
        "OVL-1",
        producer_retire=ovl1_producer.retire_cycle,
        independent_dispatch=ovl1_independent.dispatch_cycle,
        consumer_dispatch=ovl1_consumer.dispatch_cycle,
    )

    ovl2_compute0 = by_name["OVL-2 first Compute"]
    ovl2_load = by_name["OVL-2 independent ZLDR Z26"]
    ovl2_compute1 = by_name["OVL-2 second Compute"]
    assert ovl2_load.dispatch_cycle < ovl2_compute0.retire_cycle
    assert ovl2_compute1.dispatch_cycle >= ovl2_compute0.retire_cycle
    coverage.hit(
        "OVL-2",
        compute_retire=ovl2_compute0.retire_cycle,
        load_dispatch=ovl2_load.dispatch_cycle,
        second_compute_dispatch=ovl2_compute1.dispatch_cycle,
        execution_overlap_cycles=len(execution_overlap_evidence["OVL-2"]),
        first_execution_overlap_cycle=execution_overlap_evidence["OVL-2"][0][
            "cycle"
        ],
    )

    for bin_name, producer_name, consumer_name in INDEPENDENT_CASES:
        producer = by_name[producer_name]
        consumer = by_name[consumer_name]
        assert producer.dispatch_cycle < consumer.dispatch_cycle
        assert consumer.dispatch_cycle < producer.retire_cycle, (
            f"{bin_name} independent consumer was falsely serialized"
        )
        coverage.hit(
            bin_name,
            producer_retire=producer.retire_cycle,
            consumer_dispatch=consumer.dispatch_cycle,
        )

    ind_z = by_name["IND-Z consumer FMOPAS Z29"]
    ready = int(ind_z.dispatch_payload["src_z_ready"])
    assert (ready & 0x11) == 0x11, "IND-Z independent Z29 source was not ready"

    za_producer = by_name["ZA-GLOBAL producer slice3"]
    za_consumer = by_name["ZA-GLOBAL consumer slice4"]
    za_stalls = frontdoor_stalls(suite, za_consumer, za_producer.dispatch_cycle)
    assert za_consumer.dispatch_cycle >= za_producer.retire_cycle
    assert za_stalls, "ZA-GLOBAL did not retain the agreed global ZA lock"
    coverage.hit(
        "ZA-GLOBAL",
        producer_retire=za_producer.retire_cycle,
        consumer_dispatch=za_consumer.dispatch_cycle,
        stall_cycles=len(za_stalls),
    )

    coverage.assert_complete()
    return coverage


def expected_outer_row(accumulations):
    lhs = np.frombuffer(bytes(Z30_COMPUTE), dtype="<f4")
    rhs = np.frombuffer(bytes(Z31_COMPUTE), dtype="<f4")
    row = np.asarray(accumulations * lhs[0] * rhs, dtype="<f4")
    return np.frombuffer(row.tobytes(), dtype=np.uint8).copy()


def expected_double_outer_row():
    return expected_outer_row(2.0)


def validate_za_waw_intermediate_values(snapshots):
    expected_single = expected_outer_row(1.0)
    checks = {
        "WAW-A0 producer LD1B A": (1, ZA_A),
        "WAW-A1 producer FMOPAS": (0, expected_single),
        "WAW-A2 producer FMOPAS": (1, expected_single),
    }
    for name, (row, expected) in checks.items():
        observed = snapshots.values[name][row]
        assert np.array_equal(observed, expected), (
            f"{name} intermediate ZA row {row} mismatch; "
            f"observed={observed.tobytes().hex()} "
            f"expected={bytes(expected).hex()}"
        )


async def validate_final_state(dut, fixture, initial_regions):
    prf = prf_mem_handle(dut)
    zrf = zrf_mem_handle(dut)
    msrf = msrf_mem_handle(dut)

    assert int(prf[2].value) == PRED_B
    assert int(prf[3].value) == PRED_B
    assert int(prf[4].value) == PRED_B
    assert int(prf[5].value) == PRED_A
    assert int(prf[7].value) == PSET_PATTERN_3
    assert int(msrf[20].value) == 0x0001_5000

    expected_zrf = {
        8: VEC_B,
        10: VEC_B,
        11: ZA_B,
        16: VEC_B,
        17: VEC_B,
        20: ZA_B,
        21: OLD_Z16,
        22: np.zeros(VECTOR_BYTES, dtype=np.uint8),
        23: VEC_D,
        24: VEC_D,
        25: np.asarray(
            [
                value if (PRED_A >> index) & 1 else 0
                for index, value in enumerate(VEC_D)
            ],
            dtype=np.uint8,
        ),
        26: VEC_D,
        27: VEC_D,
        28: VEC_D,
        29: VEC_D,
    }
    for register, expected in expected_zrf.items():
        observed = int(zrf[register].value).to_bytes(VECTOR_BYTES, "little")
        assert observed == bytes(expected), f"final Z{register} mismatch"

    expected_payloads = {
        OUTPUT_Z_WAR: OLD_Z17,
        OUTPUT_WAW_A1: expected_double_outer_row(),
        OUTPUT_WAW_A2: np.zeros(VECTOR_BYTES, dtype=np.uint8),
        OUTPUT_WAR_A: ZA_A,
    }
    for address, payload in expected_payloads.items():
        expected = initial_regions[address].copy()
        expected[GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES] = payload
        actual = await fixture.core_mini_axi.read(
            address - GUARD_BYTES, len(expected)
        )
        mismatch_indices = np.flatnonzero(actual != expected)
        actual_payload = actual[
            GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES
        ]
        expected_payload = expected[
            GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES
        ]
        assert np.array_equal(actual, expected), (
            f"memory/guard mismatch at 0x{address:08x}; "
            f"mismatch_indices={mismatch_indices.tolist()}; "
            f"actual_payload={actual_payload.tobytes().hex()}; "
            f"expected_payload={expected_payload.tobytes().hex()}"
        )

    expected = initial_regions[OUTPUT_P_WAR].copy()
    for index, value in enumerate(OLD_Z18):
        if (PRED_OLD_P4 >> index) & 1:
            expected[GUARD_BYTES + index] = value
    actual = await fixture.core_mini_axi.read(
        OUTPUT_P_WAR - GUARD_BYTES, len(expected)
    )
    assert np.array_equal(actual, expected), "WAR-P0 old predicate snapshot mismatch"


def validate_no_faults(suite):
    faults = [
        event
        for event in suite.logger.events
        if event.kind == EventKind.MEMORY_FAULT
    ]
    assert not faults, f"unexpected Matrix memory faults: {faults}"
    requests = sum(
        event.kind == EventKind.MEMORY_REQUEST for event in suite.logger.events
    )
    responses = sum(
        event.kind == EventKind.MEMORY_RESPONSE for event in suite.logger.events
    )
    assert requests > 0 and responses > 0
    return requests, responses


@cocotb.test()
async def core_mini_matrix_compute_lsu_stage3_waw_war_dtc(dut):
    dut._log.info(
        "Matrix stage-3 start: 8 WAW, 4 WAR, 3 overlap, "
        "3 independent-resource, 1 retained ZA-global bin"
    )
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(ELF_RUNFILE)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {ELF_RUNFILE}"
    await load_and_check_elf(dut, fixture, elf_path)
    initial_regions = await preload_memory(fixture)
    await fixture.write_word(START_SYMBOL, 0)

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_for_status(dut, fixture, 0x1000)
    _, prf, zrf = await initialize_registers(dut)

    suite = MatrixMonitorSuite(dut)
    snapshots = RegisterCommitSnapshots(
        prf, zrf, resolve_za_cell_handles(dut)
    )
    suite.bus.subscribe(snapshots.on_event)
    progress = InstructionProgressLogger(dut._log, OPS)
    suite.bus.subscribe(progress.on_event)
    dut._log.info(
        "Stage-3 live progress enabled for %d expected Matrix instructions",
        len(OPS),
    )
    monitor_task = cocotb.start_soon(
        suite.run_until(
            lambda: suite.collector.retired_at_least(EXPECTED_MATRIX_WORDS),
            TRACE_TIMEOUT_CYCLES,
        )
    )
    xzerot_task = cocotb.start_soon(observe_xzerot_execution(dut))
    execution_overlap_task = cocotb.start_soon(
        observe_compute_lsu_execution_overlap(dut)
    )
    waw_a2_path_task = cocotb.start_soon(observe_waw_a2_zero_store_path(dut))
    await fixture.write_word(START_SYMBOL, START_MAGIC)

    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(dut)
    monitor_cycles = await monitor_task
    xzerot_observations = await xzerot_task
    execution_overlaps = await execution_overlap_task
    waw_a2_path = await waw_a2_path_task
    status = await read_status(fixture)
    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"stage-3 status=0x{status:08x}"

    suite.checker.assert_clean()
    validate_za_waw_intermediate_values(snapshots)
    coverage = validate_records(
        dut, suite, snapshots, execution_overlaps
    )
    requests, responses = validate_no_faults(suite)
    suite.log_summary()
    suite.write_artifacts("matrix_compute_lsu_stage3_waw_war")
    coverage_paths = coverage.write_artifacts(
        "matrix_compute_lsu_stage3_waw_war"
    )
    waw_a2_read = waw_a2_path["read"]
    waw_a2_memory_payload = b"".join(
        beat["data"].to_bytes(32, "little")
        for beat in waw_a2_path["memory_beats"]
    )
    dut._log.info(
        "WAW-A2 PATH SUMMARY za_read_cycle=%d cell=0x%08x "
        "za_rdata_low64B=%s lsu_before_low64B=%s "
        "lsu_after_low64B=%s memory_payload=%s",
        waw_a2_read["cycle"],
        waw_a2_read["za_cell"],
        waw_a2_read["za_rdata"].to_bytes(256, "little")[
            :VECTOR_BYTES
        ].hex(),
        waw_a2_read["lsu_data_before"].to_bytes(256, "little")[
            :VECTOR_BYTES
        ].hex(),
        waw_a2_read["lsu_data_after"].to_bytes(256, "little")[
            :VECTOR_BYTES
        ].hex(),
        waw_a2_memory_payload.hex(),
    )
    await validate_final_state(dut, fixture, initial_regions)

    summary = coverage.summary()
    dut._log.info(
        "STAGE3 COVERAGE SUMMARY mandatory=%d/%d artifacts=%s,%s",
        summary["mandatory_hit"],
        summary["mandatory"],
        coverage_paths[0],
        coverage_paths[1],
    )
    await ClockCycles(dut.io_aclk, 2)
    dut._log.info(
        "Matrix stage-3 PASS: bins=%d/%d retired=%d requests=%d "
        "responses=%d monitor_cycles=%d cpu_cycles=%d",
        summary["hit"],
        summary["bins"],
        len(suite.collector.retired),
        requests,
        responses,
        monitor_cycles,
        elapsed_cycles,
    )
    dut._log.info(
        "XZEROT execution checks passed: %d",
        len(xzerot_observations),
    )
