"""Stage-2 directed RAW verification for Matrix MSRF/PRF/ZRF/ZA."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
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
    "matrix_compute_lsu_stage2_raw_dtc.elf"
)
STATUS_SYMBOL = "matrix_compute_lsu_stage2_raw_status"
START_SYMBOL = "matrix_compute_lsu_stage2_raw_start"
START_MAGIC = 0xC0DEC0DE

VECTOR_BYTES = 64
GUARD_BYTES = 32
GUARD_VALUE = 0xA5
MSRF_RAW_ADDR = 0x0001_5000
OUTPUT_BASE = 0x0001_4400
EXT_OUTPUT_BASE = 0x0001_6000
EXT_OUTPUT_START = EXT_OUTPUT_BASE - GUARD_BYTES
EXT_OUTPUT_SIZE = 0x200

STARTUP_TIMEOUT_CYCLES = 5000
TRACE_TIMEOUT_CYCLES = 50000
EXEC_TIMEOUT_CYCLES = 50000

RN_ADDR = {
    1: 0x0001_4000,
    2: 0x0001_4020,
    3: 0x0001_4040,
    4: 0x0001_4100,
    5: 0x0001_4140,
    6: 0x0001_4180,
    7: 0x0001_4800,
    8: 0x0001_4840,
    9: 0x0001_4880,
    10: 0x0001_4200,
    11: 0x0001_4240,
    12: 0x0001_4280,
    13: OUTPUT_BASE,
    14: OUTPUT_BASE + VECTOR_BYTES,
    15: OUTPUT_BASE + 2 * VECTOR_BYTES,
    18: 0x0001_6000,
    19: 0,
    29: 0x0001_4900,
    30: 0x0001_4A00,
    31: 0x0001_4B00,
}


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
        | ((pt & 0xF) << 12)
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


def encode_zld1(funct5, rn, rm, pg, zt):
    return (
        ((funct5 & 0x1F) << 27)
        | ((rm & 0x1F) << 22)
        | ((zt & 0x1F) << 17)
        | ((pg & 0x7) << 13)
        | ((rn & 0x1F) << 7)
        | 0x5B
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


def encode_ld1w(rn, rm, pg, rs, zada, slice2, vertical):
    return (
        (0x05 << 27)
        | ((rm & 0x1F) << 22)
        | ((zada & 0x3) << 20)
        | ((slice2 & 0x3) << 18)
        | ((pg & 0x7) << 15)
        | ((rs & 0x3) << 13)
        | ((vertical & 1) << 12)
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


WORD_MOVA_T2V_B_SINGLE = 0x26038A2B
WORD_MOVA_V2T_B_SINGLE = 0x31038A2B
WORD_FDOT_2V = 0x3B20822B


OPS = []


def add(name, word, pipe, commit):
    OPS.append({"name": name, "word": word, "pipe": pipe, "commit": commit})


add("ZERO", 0x7600002B, "compute", "za")

for distance, rd, zt in ((0, 20, 24), (1, 21, 25), (2, 22, 26)):
    add(
        f"M{distance} blocker FMOPAS",
        encode_fmopas(30, 7, 7, 31, 3),
        "compute",
        "za",
    )
    add(
        f"M{distance} producer MLIM R{rd}",
        encode_mlim(rd, 0x015, 1),
        "immediate",
        "msrf",
    )
    for gap in range(distance):
        pd = 3 + distance + gap
        add(
            f"M{distance} independent PSET {gap}",
            encode_pset(pd, 1),
            "immediate",
            "prf",
        )
    add(
        f"M{distance} consumer ZLDR z{zt}",
        encode_zldr(rd, 0, zt),
        "lsu",
        "zrf",
    )

prf_consumers = (
    (0, 1, 4, 0, 10, 0x0D),
    (1, 2, 5, 1, 11, 0x0F),
    (2, 3, 6, 2, 12, 0x0E),
)
for distance, rn_mask, rn_data, preg, zt, funct5 in prf_consumers:
    add(
        f"P{distance} blocker FMOPAS",
        encode_fmopas(30, 7, 7, 31, 3),
        "compute",
        "za",
    )
    add(
        f"P{distance} producer PLDR P{preg}",
        encode_pldr(rn_mask, 0, preg),
        "lsu",
        "prf",
    )
    for gap in range(distance):
        pd = 3 + distance + gap
        add(
            f"P{distance} independent PSET {gap}",
            encode_pset(pd, 1),
            "immediate",
            "prf",
        )
    add(
        f"P{distance} consumer ZLD1 z{zt}",
        encode_zld1(funct5, rn_data, 16, preg, zt),
        "lsu",
        "zrf",
    )

for distance, rn, zt, zada in ((0, 10, 0, 0), (1, 11, 2, 1), (2, 12, 4, 2)):
    add(
        f"Z{distance} producer ZLDR z{zt}",
        encode_zldr(rn, 0, zt),
        "lsu",
        "zrf",
    )
    for gap in range(distance):
        rd = 23 + (distance - 1) * 2 + gap
        add(
            f"Z{distance} independent MLIM {gap}",
            encode_mlim(rd, 0, 0),
            "immediate",
            "msrf",
        )
    add(
        f"Z{distance} consumer FMOPAS ZA{zada}",
        encode_fmopas(zt, 7, 7, zt, zada),
        "compute",
        "za",
    )
    for gap in range(distance):
        rd = 24 + (distance - 1) * 3 + gap
        add(
            f"A{distance} independent MLIM {gap}",
            encode_mlim(rd, 0, 0),
            "immediate",
            "msrf",
        )
    add(
        f"A{distance} consumer ST1W ZA{zada}",
        encode_st1w(13 + distance, 16, 7, 0, zada, 0, 0),
        "lsu",
        "za",
    )

# Group 2: memory-side RAW dependencies.
for distance in range(3):
    add(
        f"M1-{distance} setup LD1B slice5",
        encode_ld1b(7 + distance, 16, 7, 0, 5, 0),
        "lsu",
        "za",
    )
    add(
        f"M1-{distance} blocker ZLDR",
        encode_zldr(29, 0, 29),
        "lsu",
        "zrf",
    )
    add(
        f"M1-{distance} producer MLIM R12",
        encode_mlim(12, 0, 0),
        "immediate",
        "msrf",
    )
    for gap in range(distance):
        add(
            f"M1-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"M1-{distance} consumer MOVA T2V",
        WORD_MOVA_T2V_B_SINGLE,
        "compute",
        "zrf",
    )

for distance in range(3):
    add(
        f"P1-{distance} blocker FMOPAS",
        encode_fmopas(30, 7, 7, 31, 3),
        "compute",
        "za",
    )
    add(
        f"P1-{distance} producer PLDR P3",
        encode_pldr(1, 0, 3),
        "lsu",
        "prf",
    )
    for gap in range(distance):
        add(
            f"P1-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"P1-{distance} consumer ZST1B",
        encode_zst1b(18, 19, 3, 8),
        "lsu",
        None,
    )

for distance, rn, zt in ((0, 29, 13), (1, 30, 14), (2, 31, 15)):
    add(
        f"Z2-{distance} blocker FMOPAS",
        encode_fmopas(30, 7, 7, 31, 3),
        "compute",
        "za",
    )
    add(
        f"Z2-{distance} producer ZLDR z{zt}",
        encode_zldr(rn, 0, zt),
        "lsu",
        "zrf",
    )
    for gap in range(distance):
        add(
            f"Z2-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"Z2-{distance} consumer ZSTR z{zt}",
        encode_zstr(18, 4 + distance, zt),
        "lsu",
        None,
    )

for distance in range(3):
    add(
        f"A0-{distance} producer LD1W ZA{distance}",
        encode_ld1w(7 + distance, 16, 7, 0, distance, 0, 0),
        "lsu",
        "za",
    )
    for gap in range(distance):
        add(
            f"A0-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"A0-{distance} consumer FMOPAS ZA{distance}",
        encode_fmopas(30, 7, 7, 31, distance),
        "compute",
        "za",
    )

# Group 3: compute and MOVA RAW dependencies.
for distance in range(3):
    add(
        f"P2-{distance} setup ZERO",
        0x7600002B,
        "compute",
        "za",
    )
    add(
        f"P2-{distance} producer PLDR P3",
        encode_pldr(1, 0, 3),
        "lsu",
        "prf",
    )
    for gap in range(distance):
        add(
            f"P2-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"P2-{distance} consumer FMOPAS",
        encode_fmopas(30, 3, 3, 31, 3),
        "compute",
        "za",
    )

for distance, rn, zt in ((0, 29, 2), (1, 30, 3), (2, 31, 18)):
    add(
        f"Z1-{distance} setup ZERO",
        0x7600002B,
        "compute",
        "za",
    )
    add(
        f"Z1-{distance} producer ZLDR z{zt}",
        encode_zldr(rn, 0, zt),
        "lsu",
        "zrf",
    )
    for gap in range(distance):
        add(
            f"Z1-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"Z1-{distance} consumer FDOT 2V",
        WORD_FDOT_2V,
        "compute",
        "za",
    )

for distance, rn in ((0, 29), (1, 30), (2, 31)):
    add(
        f"Z3-{distance} producer ZLDR z16",
        encode_zldr(rn, 0, 16),
        "lsu",
        "zrf",
    )
    for gap in range(distance):
        add(
            f"Z3-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"Z3-{distance} consumer MOVA V2T",
        WORD_MOVA_V2T_B_SINGLE,
        "compute",
        "za",
    )

for distance in range(3):
    add(
        f"A2-{distance} producer LD1B slice5",
        encode_ld1b(7 + distance, 16, 7, 0, 5, 0),
        "lsu",
        "za",
    )
    for gap in range(distance):
        add(
            f"A2-{distance} independent PSET {gap}",
            encode_pset(3 + distance + gap, 1),
            "immediate",
            "prf",
        )
    add(
        f"A2-{distance} consumer MOVA T2V",
        WORD_MOVA_T2V_B_SINGLE,
        "compute",
        "zrf",
    )

EXPECTED_MATRIX_WORDS = tuple(op["word"] for op in OPS)
OP_INDEX = {op["name"]: index for index, op in enumerate(OPS)}

RAW_RESULT_SNAPSHOT_SPECS = {}
for distance in range(3):
    RAW_RESULT_SNAPSHOT_SPECS.update(
        {
            f"M1-{distance} consumer MOVA T2V": ("zrf", 0),
            f"A0-{distance} consumer FMOPAS ZA{distance}": ("za", None),
            f"P2-{distance} consumer FMOPAS": ("za", None),
            f"Z1-{distance} consumer FDOT 2V": ("za", None),
            f"Z3-{distance} consumer MOVA V2T": ("za", None),
        }
    )

RAW_CASES = []
for distance in range(3):
    RAW_CASES.extend(
        (
            {
                "bin": f"RAW-M0-gap{distance}",
                "resource": "msrf",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"M{distance} producer MLIM R{20 + distance}",
                "consumer": f"M{distance} consumer ZLDR z{24 + distance}",
                "independent": [
                    f"M{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-P0-gap{distance}",
                "resource": "prf",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"P{distance} producer PLDR P{distance}",
                "consumer": f"P{distance} consumer ZLD1 z{10 + distance}",
                "independent": [
                    f"P{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-Z0-gap{distance}",
                "resource": "zrf",
                "mechanism": "producer_tag",
                "distance": distance,
                "producer": f"Z{distance} producer ZLDR z{2 * distance}",
                "consumer": f"Z{distance} consumer FMOPAS ZA{distance}",
                "independent": [
                    f"Z{distance} independent MLIM {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-A1-gap{distance}",
                "resource": "za",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"Z{distance} consumer FMOPAS ZA{distance}",
                "consumer": f"A{distance} consumer ST1W ZA{distance}",
                "independent": [
                    f"A{distance} independent MLIM {gap}"
                    for gap in range(distance)
                ],
            },
        )
    )

for distance in range(3):
    RAW_CASES.extend(
        (
            {
                "bin": f"RAW-M1-gap{distance}",
                "resource": "msrf_slice",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"M1-{distance} producer MLIM R12",
                "consumer": f"M1-{distance} consumer MOVA T2V",
                "independent": [
                    f"M1-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-P1-gap{distance}",
                "resource": "prf_store",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"P1-{distance} producer PLDR P3",
                "consumer": f"P1-{distance} consumer ZST1B",
                "independent": [
                    f"P1-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-Z2-gap{distance}",
                "resource": "zrf_store",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"Z2-{distance} producer ZLDR z{13 + distance}",
                "consumer": f"Z2-{distance} consumer ZSTR z{13 + distance}",
                "independent": [
                    f"Z2-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-A0-gap{distance}",
                "resource": "za_load_compute",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"A0-{distance} producer LD1W ZA{distance}",
                "consumer": f"A0-{distance} consumer FMOPAS ZA{distance}",
                "independent": [
                    f"A0-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-P2-gap{distance}",
                "resource": "prf_compute",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"P2-{distance} producer PLDR P3",
                "consumer": f"P2-{distance} consumer FMOPAS",
                "independent": [
                    f"P2-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
            {
                "bin": f"RAW-Z1-gap{distance}",
                "resource": "zrf_multisource",
                "mechanism": "producer_tag",
                "distance": distance,
                "producer": (
                    f"Z1-{distance} producer ZLDR z"
                    f"{(2, 3, 18)[distance]}"
                ),
                "consumer": f"Z1-{distance} consumer FDOT 2V",
                "independent": [
                    f"Z1-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
                "tag_lanes": [(0,), (1,), (4,)][distance],
            },
            {
                "bin": f"RAW-Z3-gap{distance}",
                "resource": "zrf_mova",
                "mechanism": "producer_tag",
                "distance": distance,
                "producer": f"Z3-{distance} producer ZLDR z16",
                "consumer": f"Z3-{distance} consumer MOVA V2T",
                "independent": [
                    f"Z3-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
                "tag_lanes": (0,),
            },
            {
                "bin": f"RAW-A2-gap{distance}",
                "resource": "za_mova",
                "mechanism": "scoreboard",
                "distance": distance,
                "producer": f"A2-{distance} producer LD1B slice5",
                "consumer": f"A2-{distance} consumer MOVA T2V",
                "independent": [
                    f"A2-{distance} independent PSET {gap}"
                    for gap in range(distance)
                ],
            },
        )
    )


def predicate_mask(element_bytes, active_elements):
    value = 0
    for element in active_elements:
        value |= 1 << (element * element_bytes)
    return value


PREDICATES = {
    0: predicate_mask(1, range(0, 64, 3)),
    1: predicate_mask(4, range(0, 16, 2)),
    2: predicate_mask(2, (0, 1, 4, 5, 9, 14, 20, 27, 31)),
    7: 0xFFFF_FFFF_FFFF_FFFF,
}


def byte_pattern(seed, step=7):
    return np.array(
        [(seed + step * index) & 0xFF for index in range(VECTOR_BYTES)],
        dtype=np.uint8,
    )


MSRF_RAW_VECTOR = byte_pattern(0x31, 5)
PRF_SOURCE_VECTORS = (
    byte_pattern(0x41, 3),
    byte_pattern(0x57, 5),
    byte_pattern(0x6B, 9),
)


def fp32_vector(start):
    values = np.arange(start, start + 16, dtype="<f4")
    return np.frombuffer(values.tobytes(), dtype=np.uint8).copy()


def fp16_vector(start):
    values = np.arange(start, start + 32, dtype="<f2")
    return np.frombuffer(values.tobytes(), dtype=np.uint8).copy()


COMPUTE_VECTORS = (
    fp32_vector(1),
    fp32_vector(2),
    fp32_vector(3),
)
BLOCKER_Z30 = fp32_vector(1)
BLOCKER_Z31 = fp32_vector(2)
EXT_SOURCE_VECTORS = (
    fp16_vector(1),
    fp16_vector(2),
    fp16_vector(3),
)
ZA_LOAD_VECTORS = (
    fp32_vector(10),
    fp32_vector(20),
    fp32_vector(30),
)
STORE_Z8_VECTOR = byte_pattern(0xD1, 9)
FDOT_INITIAL_Z3 = fp16_vector(4)
FDOT_INITIAL_Z18 = fp16_vector(5)
FDOT_STABLE_Z19 = fp16_vector(6)


def apply_zeroing_predicate(source, element_bytes, predicate):
    result = np.zeros_like(source)
    for byte_index, byte_value in enumerate(source):
        predicate_bit = (byte_index // element_bytes) * element_bytes
        if (predicate >> predicate_bit) & 1:
            result[byte_index] = byte_value
    return result


EXPECTED_PRF_CONSUMERS = (
    apply_zeroing_predicate(PRF_SOURCE_VECTORS[0], 1, PREDICATES[0]),
    apply_zeroing_predicate(PRF_SOURCE_VECTORS[1], 4, PREDICATES[1]),
    apply_zeroing_predicate(PRF_SOURCE_VECTORS[2], 2, PREDICATES[2]),
)


def expected_outer_row(vector):
    values = np.frombuffer(bytes(vector), dtype="<f4")
    row = np.asarray(values[0] * values, dtype="<f4")
    return np.frombuffer(row.tobytes(), dtype=np.uint8).copy()


EXPECTED_OUTPUTS = tuple(expected_outer_row(vector) for vector in COMPUTE_VECTORS)


def expected_fmopas_row(old_row, predicate):
    lhs = np.frombuffer(bytes(BLOCKER_Z30), dtype="<f4")
    rhs = np.frombuffer(bytes(BLOCKER_Z31), dtype="<f4")
    result = np.frombuffer(bytes(old_row), dtype="<f4").copy()
    lhs_active = bool(predicate & 1)
    for column in range(16):
        if lhs_active and ((predicate >> (column * 4)) & 1):
            product = np.float32(lhs[0] * rhs[column])
            result[column] = np.float32(result[column] + product)
    return np.frombuffer(result.astype("<f4").tobytes(), dtype=np.uint8).copy()


def expected_fdot_row(zn, zm):
    zn_values = np.frombuffer(bytes(zn), dtype="<f2").astype(np.float32)
    zm_values = np.frombuffer(bytes(zm), dtype="<f2").astype(np.float32)
    words = np.zeros(16, dtype="<f4")
    for word_index in range(16):
        begin = word_index * 2
        products = np.float32(
            zn_values[begin : begin + 2] * zm_values[begin : begin + 2]
        )
        words[word_index] = np.float32(
            np.float32(products[0]) + np.float32(products[1])
        )
    return np.frombuffer(words.tobytes(), dtype=np.uint8).copy()


def expected_fdot_rows(distance):
    z2 = EXT_SOURCE_VECTORS[0]
    z3 = EXT_SOURCE_VECTORS[1] if distance >= 1 else FDOT_INITIAL_Z3
    z18 = EXT_SOURCE_VECTORS[2] if distance >= 2 else FDOT_INITIAL_Z18
    return {
        5: expected_fdot_row(z2, z18),
        37: expected_fdot_row(z3, FDOT_STABLE_Z19),
    }


class RawConsumerResultSnapshots:
    def __init__(self, zrf, za_cells):
        self.zrf = zrf
        self.za_cells = za_cells
        self.retire_index = 0
        self.values = {}
        self.pending = []

    def _capture_completed_zrf_writes(self, cycle):
        remaining = []
        for retire_cycle, name, register in self.pending:
            if cycle > retire_cycle:
                self.values[name] = int(self.zrf[register].value)
            else:
                remaining.append((retire_cycle, name, register))
        self.pending = remaining

    def on_event(self, event):
        self._capture_completed_zrf_writes(event.cycle)
        if event.kind != EventKind.RETIRE:
            return

        op = OPS[self.retire_index]
        self.retire_index += 1
        spec = RAW_RESULT_SNAPSHOT_SPECS.get(op["name"])
        if spec is None:
            return

        resource, register = spec
        if resource == "za":
            self.values[op["name"]] = read_za_64x64_bytes(self.za_cells)
        else:
            self.pending.append((event.cycle, op["name"], register))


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


async def initialize_registers(dut):
    msrf = msrf_mem_handle(dut)
    prf = prf_mem_handle(dut)
    zrf = zrf_mem_handle(dut)

    for register in range(32):
        msrf[register].value = 0
    for register, address in RN_ADDR.items():
        msrf[register].value = address
    msrf[16].value = 0
    for register in (20, 21, 22):
        msrf[register].value = 0

    for register in range(8):
        prf[register].value = 0
    prf[7].value = PREDICATES[7]

    poison = int.from_bytes(bytes([0xC7]) * VECTOR_BYTES, "little")
    for register in (
        0, 2, 3, 4, 10, 11, 12, 13, 14, 15, 16, 18,
        24, 25, 26, 28, 29,
    ):
        zrf[register].value = poison
    zrf[3].value = int.from_bytes(bytes(FDOT_INITIAL_Z3), "little")
    zrf[18].value = int.from_bytes(bytes(FDOT_INITIAL_Z18), "little")
    zrf[8].value = int.from_bytes(bytes(STORE_Z8_VECTOR), "little")
    zrf[19].value = int.from_bytes(bytes(FDOT_STABLE_Z19), "little")
    zrf[30].value = int.from_bytes(bytes(BLOCKER_Z30), "little")
    zrf[31].value = int.from_bytes(bytes(BLOCKER_Z31), "little")
    await RisingEdge(dut.io_aclk)

    for register, address in RN_ADDR.items():
        assert int(msrf[register].value) == address
    assert int(prf[7].value) == PREDICATES[7]
    return zrf


async def preload_memory(fixture):
    for index, predicate in PREDICATES.items():
        if index == 7:
            continue
        data = np.frombuffer(predicate.to_bytes(8, "little"), dtype=np.uint8)
        await fixture.core_mini_axi.write(RN_ADDR[index + 1], data)

    for register, vector in zip((4, 5, 6), PRF_SOURCE_VECTORS):
        await fixture.core_mini_axi.write(RN_ADDR[register], vector)
    for register, vector in zip((10, 11, 12), COMPUTE_VECTORS):
        await fixture.core_mini_axi.write(RN_ADDR[register], vector)
    for register, vector in zip((7, 8, 9), ZA_LOAD_VECTORS):
        await fixture.core_mini_axi.write(RN_ADDR[register], vector)
    for register, vector in zip((29, 30, 31), EXT_SOURCE_VECTORS):
        await fixture.core_mini_axi.write(RN_ADDR[register], vector)
    await fixture.core_mini_axi.write(MSRF_RAW_ADDR, MSRF_RAW_VECTOR)

    output_start = OUTPUT_BASE - GUARD_BYTES
    output_size = GUARD_BYTES + 3 * VECTOR_BYTES + GUARD_BYTES
    initial_output = np.full(output_size, GUARD_VALUE, dtype=np.uint8)
    await fixture.core_mini_axi.write(output_start, initial_output)
    extension_output = np.full(
        EXT_OUTPUT_SIZE, GUARD_VALUE, dtype=np.uint8
    )
    await fixture.core_mini_axi.write(EXT_OUTPUT_START, extension_output)
    return output_start, initial_output, extension_output


def validate_records(dut, suite):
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

    coverage = FunctionalCoverageModel("Matrix Stage-2 RAW directed coverage")
    for case in RAW_CASES:
        coverage.define_bin(
            case["bin"],
            resource=case["resource"],
            mechanism=case["mechanism"],
            distance=case["distance"],
        )

    for case in RAW_CASES:
        producer = by_name[case["producer"]]
        consumer = by_name[case["consumer"]]
        independent = [by_name[name] for name in case["independent"]]
        assert producer.dispatch_cycle < consumer.dispatch_cycle
        for record in independent:
            assert producer.dispatch_cycle < record.dispatch_cycle
            assert record.dispatch_cycle < consumer.dispatch_cycle
            assert record.dispatch_cycle < producer.retire_cycle, (
                f"{case['bin']} did not overlap producer lifetime"
            )

        if case["mechanism"] == "scoreboard":
            stalls = [
                event
                for event in suite.logger.events
                if event.kind == EventKind.FRONTDOOR_STALL
                and event.pc == consumer.pc
                and event.inst == consumer.inst
                and producer.dispatch_cycle <= event.cycle < consumer.dispatch_cycle
            ]
            ready_key = (
                "compute_ready" if consumer.pipe == "compute" else "lsu_ready"
            )
            scoreboard_only = [
                event
                for event in stalls
                if event.payload["rob_ready"] and event.payload[ready_key]
            ]
            assert stalls, f"{case['bin']} consumer was never visibly stalled"
            assert scoreboard_only, (
                f"{case['bin']} only stalled while LSU or ROB was unavailable"
            )
            assert consumer.dispatch_cycle >= producer.retire_cycle, (
                f"{case['bin']} consumer dispatched before producer retire"
            )
            evidence = {
                "producer_rob": producer.rob_idx,
                "producer_retire": producer.retire_cycle,
                "consumer_dispatch": consumer.dispatch_cycle,
                "stall_cycles": len(stalls),
                "scoreboard_only_cycles": len(scoreboard_only),
            }
        else:
            assert consumer.dispatch_cycle < producer.retire_cycle, (
                f"{case['bin']} did not exercise an unresolved ZRF producer"
            )
            ready = int(consumer.dispatch_payload["src_z_ready"])
            tags = int(consumer.dispatch_payload["src_z_rob_tags"])
            for source_lane in case.get("tag_lanes", (0, 4)):
                assert not ((ready >> source_lane) & 1), (
                    f"{case['bin']} source lane {source_lane} unexpectedly ready"
                )
                tag = (tags >> (source_lane * 4)) & 0xF
                assert tag == producer.rob_idx, (
                    f"{case['bin']} lane {source_lane} tag={tag}, "
                    f"expected={producer.rob_idx}"
                )
            evidence = {
                "producer_rob": producer.rob_idx,
                "producer_retire": producer.retire_cycle,
                "consumer_dispatch": consumer.dispatch_cycle,
                "src_z_ready": ready,
                "src_z_rob_tags": tags,
            }

        coverage.hit(case["bin"], **evidence)
        dut._log.info(
            "RAW BIN HIT %-16s resource=%s mechanism=%s distance=%d evidence=%s",
            case["bin"],
            case["resource"],
            case["mechanism"],
            case["distance"],
            evidence,
        )

    coverage.assert_complete()
    return coverage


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


def validate_raw_consumer_results(snapshots):
    assert not snapshots.pending, (
        f"RAW consumer snapshots still pending: {snapshots.pending}"
    )
    assert snapshots.values.keys() == RAW_RESULT_SNAPSHOT_SPECS.keys(), (
        "RAW consumer result snapshot set mismatch"
    )

    zero_row = np.zeros(VECTOR_BYTES, dtype=np.uint8)
    for distance in range(3):
        m1_name = f"M1-{distance} consumer MOVA T2V"
        observed_m1 = snapshots.values[m1_name].to_bytes(
            VECTOR_BYTES, "little"
        )
        assert observed_m1 == bytes(ZA_LOAD_VECTORS[distance]), (
            f"{m1_name} used the wrong MSRF-selected ZA slice"
        )

        a0_name = f"A0-{distance} consumer FMOPAS ZA{distance}"
        observed_a0 = snapshots.values[a0_name][distance]
        expected_a0 = expected_fmopas_row(
            ZA_LOAD_VECTORS[distance], PREDICATES[7]
        )
        assert np.array_equal(observed_a0, expected_a0), (
            f"{a0_name} did not accumulate from the loaded ZA row"
        )

        p2_name = f"P2-{distance} consumer FMOPAS"
        observed_p2 = snapshots.values[p2_name][3]
        expected_p2 = expected_fmopas_row(zero_row, PREDICATES[0])
        assert np.array_equal(observed_p2, expected_p2), (
            f"{p2_name} did not use the newly loaded P3 predicate"
        )

        z1_name = f"Z1-{distance} consumer FDOT 2V"
        observed_z1 = snapshots.values[z1_name]
        for row, expected in expected_fdot_rows(distance).items():
            assert np.array_equal(observed_z1[row], expected), (
                f"{z1_name} source result mismatch at ZA physical row {row}"
            )

        z3_name = f"Z3-{distance} consumer MOVA V2T"
        observed_z3 = snapshots.values[z3_name][5]
        assert np.array_equal(observed_z3, EXT_SOURCE_VECTORS[distance]), (
            f"{z3_name} did not move the newly loaded Z16 into ZA slice 5"
        )


async def validate_final_state(
    dut, fixture, output_start, initial_output, extension_initial
):
    msrf = msrf_mem_handle(dut)
    prf = prf_mem_handle(dut)
    zrf = zrf_mem_handle(dut)

    for register in (20, 21, 22):
        assert int(msrf[register].value) == MSRF_RAW_ADDR, (
            f"MSRF RAW final R{register} mismatch"
        )
    for register in range(3):
        assert int(prf[register].value) == PREDICATES[register], (
            f"PRF RAW final P{register} mismatch"
        )
    assert int(msrf[12].value) == 0, "MSRF slice RAW final R12 mismatch"
    assert int(prf[3].value) == PREDICATES[0], (
        "PRF compute/store RAW final P3 mismatch"
    )

    for register in (24, 25, 26):
        observed = int(zrf[register].value).to_bytes(VECTOR_BYTES, "little")
        assert observed == bytes(MSRF_RAW_VECTOR), (
            f"MSRF consumer final Z{register} mismatch"
        )
    for register, expected in zip((10, 11, 12), EXPECTED_PRF_CONSUMERS):
        observed = int(zrf[register].value).to_bytes(VECTOR_BYTES, "little")
        assert observed == bytes(expected), f"PRF consumer final Z{register} mismatch"
    observed_z4 = int(zrf[4].value).to_bytes(VECTOR_BYTES, "little")
    assert observed_z4 == bytes(COMPUTE_VECTORS[2]), (
        "first-group ZRF producer final Z4 mismatch"
    )

    for register, expected in zip((13, 14, 15), EXT_SOURCE_VECTORS):
        observed = int(zrf[register].value).to_bytes(VECTOR_BYTES, "little")
        assert observed == bytes(expected), f"ZRF store RAW final Z{register} mismatch"
    for register, expected in zip((2, 3, 18), EXT_SOURCE_VECTORS):
        observed = int(zrf[register].value).to_bytes(VECTOR_BYTES, "little")
        assert observed == bytes(expected), (
            f"multi-source RAW final Z{register} mismatch"
        )
    observed_z16 = int(zrf[16].value).to_bytes(VECTOR_BYTES, "little")
    assert observed_z16 == bytes(EXT_SOURCE_VECTORS[2]), (
        "MOVA V2T RAW final Z16 mismatch"
    )
    observed_z0 = int(zrf[0].value).to_bytes(VECTOR_BYTES, "little")
    assert observed_z0 == bytes(ZA_LOAD_VECTORS[2]), (
        "LOAD ZA -> MOVA T2V final Z0 mismatch"
    )

    expected_region = initial_output.copy()
    for index, expected in enumerate(EXPECTED_OUTPUTS):
        begin = GUARD_BYTES + index * VECTOR_BYTES
        expected_region[begin : begin + VECTOR_BYTES] = expected
    actual_region = await fixture.core_mini_axi.read(
        output_start, len(expected_region)
    )
    assert np.array_equal(actual_region, expected_region), (
        "ZA RAW ST1W output or guard region mismatch"
    )

    extension_expected = extension_initial.copy()
    p1_begin = EXT_OUTPUT_BASE - EXT_OUTPUT_START
    for byte_index, byte_value in enumerate(STORE_Z8_VECTOR):
        if (PREDICATES[0] >> byte_index) & 1:
            extension_expected[p1_begin + byte_index] = byte_value
    for index, expected in enumerate(EXT_SOURCE_VECTORS):
        begin = (
            EXT_OUTPUT_BASE + (4 + index) * VECTOR_BYTES - EXT_OUTPUT_START
        )
        extension_expected[begin : begin + VECTOR_BYTES] = expected
    extension_actual = await fixture.core_mini_axi.read(
        EXT_OUTPUT_START, EXT_OUTPUT_SIZE
    )
    assert np.array_equal(extension_actual, extension_expected), (
        "PRF/ZRF store RAW output or guard region mismatch"
    )


@cocotb.test()
async def core_mini_matrix_compute_lsu_stage2_raw_dtc(dut):
    dut._log.info(
        "Matrix stage-2 RAW start: 12 dependency classes x 3 distances"
    )
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(ELF_RUNFILE)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {ELF_RUNFILE}"
    await load_and_check_elf(dut, fixture, elf_path)
    output_start, initial_output, extension_initial = await preload_memory(fixture)
    await fixture.write_word(START_SYMBOL, 0)

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_for_status(dut, fixture, 0x1000)
    zrf = await initialize_registers(dut)

    suite = MatrixMonitorSuite(dut)
    result_snapshots = RawConsumerResultSnapshots(
        zrf, resolve_za_cell_handles(dut)
    )
    suite.bus.subscribe(result_snapshots.on_event)
    progress = InstructionProgressLogger(dut._log, OPS)
    suite.bus.subscribe(progress.on_event)
    dut._log.info(
        "RAW live progress enabled for %d expected Matrix instructions",
        len(OPS),
    )
    monitor_task = cocotb.start_soon(
        suite.run_until(
            lambda: suite.collector.retired_at_least(EXPECTED_MATRIX_WORDS),
            TRACE_TIMEOUT_CYCLES,
        )
    )
    await fixture.write_word(START_SYMBOL, START_MAGIC)

    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(dut)
    monitor_cycles = await monitor_task
    status = await read_status(fixture)
    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"stage-2 status=0x{status:08x}"

    suite.checker.assert_clean()
    coverage = validate_records(dut, suite)
    validate_raw_consumer_results(result_snapshots)
    requests, responses = validate_no_faults(suite)
    await validate_final_state(
        dut, fixture, output_start, initial_output, extension_initial
    )

    suite.log_summary()
    suite.write_artifacts("matrix_compute_lsu_stage2_raw")
    coverage_paths = coverage.write_artifacts("matrix_compute_lsu_stage2_raw")
    summary = coverage.summary()
    dut._log.info(
        "RAW COVERAGE SUMMARY mandatory=%d/%d artifacts=%s,%s",
        summary["mandatory_hit"],
        summary["mandatory"],
        coverage_paths[0],
        coverage_paths[1],
    )
    await ClockCycles(dut.io_aclk, 2)
    dut._log.info(
        "Matrix stage-2 RAW PASS: bins=%d/%d retired=%d requests=%d "
        "responses=%d monitor_cycles=%d cpu_cycles=%d",
        summary["hit"],
        summary["bins"],
        len(suite.collector.retired),
        requests,
        responses,
        monitor_cycles,
        elapsed_cycles,
    )
