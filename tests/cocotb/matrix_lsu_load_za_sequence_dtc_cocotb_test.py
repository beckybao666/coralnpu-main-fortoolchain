"""Predicated LD1/LDR sequence coverage through the real DTCM and ZA path."""

import os
import random
import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


SEQUENCE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_za_sequence_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_za_sequence_status"
EXEC_TIMEOUT_CYCLES = 30000
PROTOCOL_TIMEOUT_CYCLES = 30000
ZA_DIM_BYTES = 64
PE_DIM = 16
CELL_BYTES = 4
ADDRESS_LAYOUT_SEED = 0x7145
MASK_LAYOUT_SEED = ADDRESS_LAYOUT_SEED ^ 0x5A5A
DATA_SEED = int(os.environ.get("MATRIX_ZA_DATA_SEED", "0x7145da7a"), 0)

TILE_B = 0
TILE_H = 1
TILE_S = 2
TILE_D = 3
TILE_Q = 4

# PSET patterns implemented by matrix_backend_retire.sv.
PSET_MASKS = {
    0: 0x0000_0000_0000_0000,
    1: 0xFFFF_FFFF_FFFF_FFFF,
    2: 0x0000_0000_FFFF_FFFF,
    3: 0x5555_5555_5555_5555,
    4: 0x00FF_00FF_00FF_00FF,
    5: 0xA5A5_A5A5_A5A5_A5A5,
}


def generate_address_layout():
    """Generate reproducible baseline and directed alignment-test addresses."""
    rng = random.Random(ADDRESS_LAYOUT_SEED)
    windows = (0x14000, 0x14200, 0x14400, 0x14800, 0x14C00, 0x15000, 0x15400)
    addresses = [base + rng.randrange(8) * 0x40 for base in windows]
    addresses.append(0x16000 + rng.randrange(1, 8) * 0x40)
    addresses.append(0x17FE0)
    addresses.extend((0x14280, 0x14603, 0x14804, 0x14900, 0x16080))
    return tuple(addresses)


def generate_mask_layout():
    """Choose the baseline masks plus directed pattern-3 and pattern-0 cases."""
    rng = random.Random(MASK_LAYOUT_SEED)
    candidates = (
        (3, 4, 5),
        (3, 4, 5),
        (3, 4, 5),
        (4,),
        (1,),
        (3, 4, 5),
        (2,),
        (3,),
        (0,),
    )
    return tuple(rng.choice(options) for options in candidates)


ADDRESSES = generate_address_layout()
MASK_IDS = generate_mask_layout()

# These assertions keep the Python-generated layout synchronized with the
# literal MLIM/PSET instruction words in matrix_lsu_load_za_sequence_dtc.cc.
assert ADDRESSES == (
    0x14040,
    0x143C0,
    0x145C0,
    0x149C0,
    0x14D00,
    0x150C0,
    0x15480,
    0x161C0,
    0x17FE0,
    0x14280,
    0x14603,
    0x14804,
    0x14900,
    0x16080,
)
assert MASK_IDS == (4, 4, 5, 4, 1, 4, 2, 3, 0)
assert ADDRESSES[10] % 4 != 0 and ADDRESSES[10] % 32 != 0
assert ADDRESSES[11] % 4 == 0 and ADDRESSES[11] % 32 != 0

# Every load is 1V (64 bytes). expected_request_offsets specifies which
# 256-bit beats may access memory after applying Pg. The final case has an
# active lower beat and an inactive upper beat outside the 32-KiB DTCM.
LOAD_CASES = (
    {
        "name": "LD1B prefill for /Z",
        "funct": 0x01,
        "address": ADDRESSES[0],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[1],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 12,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1B masked /Z overwrite",
        "funct": 0x01,
        "address": ADDRESSES[1],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[0]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 12,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1H masked horizontal",
        "funct": 0x03,
        "address": ADDRESSES[2],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[1]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_H,
        "vertical": 0,
        "da": 1,
        "base_slice": 3,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1W masked horizontal",
        "funct": 0x05,
        "address": ADDRESSES[3],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[2]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_S,
        "vertical": 0,
        "da": 2,
        "base_slice": 2,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1D masked horizontal",
        "funct": 0x02,
        "address": ADDRESSES[4],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[3]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_D,
        "vertical": 0,
        "da": 1,
        "base_slice": 1,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1Q all-active horizontal",
        "funct": 0x04,
        "address": ADDRESSES[5],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[4]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_Q,
        "vertical": 0,
        "da": 2,
        "base_slice": 0,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1W masked vertical",
        "funct": 0x05,
        "address": ADDRESSES[6],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[5]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_S,
        "vertical": 1,
        "da": 1,
        "base_slice": 3,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LDR array vector off4=7",
        "funct": 0x06,
        "address": ADDRESSES[7],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[1],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 7,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": False,
    },
    {
        "name": "LD1B alternating-byte pattern 3",
        "funct": 0x01,
        "address": ADDRESSES[9],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[MASK_IDS[7]],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 13,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1B unaligned byte address",
        "funct": 0x01,
        "address": ADDRESSES[10],
        "request_base": ADDRESSES[10] & ~0x1F,
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[1],
        "expected_request_offsets": (0, 32, 64),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 15,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1W element-aligned beat-unaligned",
        "funct": 0x05,
        "address": ADDRESSES[11],
        "request_base": ADDRESSES[11] & ~0x1F,
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[1],
        "expected_request_offsets": (0, 32, 64),
        "tile_type": TILE_S,
        "vertical": 0,
        "da": 3,
        "base_slice": 1,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1B nonzero Ws plus encoded offset",
        "funct": 0x01,
        "address": ADDRESSES[12],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[1],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "encoded_base_slice": 3,
        "za_base_scalar": 17,
        "base_slice": 20,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LDR nonzero Wv plus encoded offset",
        "funct": 0x06,
        "address": ADDRESSES[13],
        "size": 64,
        "write_size": 64,
        "p_mask": PSET_MASKS[1],
        "expected_request_offsets": (0, 32),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "encoded_base_slice": 2,
        "za_base_scalar": 21,
        "base_slice": 23,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": False,
    },
    {
        "name": "LD1B all-inactive pattern 0 /Z clear",
        "funct": 0x01,
        "address": ADDRESSES[9],
        "size": 64,
        "write_size": 0,
        "p_mask": PSET_MASKS[MASK_IDS[8]],
        "expected_request_offsets": (),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 13,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
    {
        "name": "LD1B inactive upper-beat fault suppression",
        "funct": 0x01,
        "address": ADDRESSES[8],
        "size": 64,
        "write_size": 32,
        "p_mask": PSET_MASKS[MASK_IDS[6]],
        "expected_request_offsets": (0,),
        "tile_type": TILE_B,
        "vertical": 0,
        "da": 0,
        "base_slice": 14,
        "vector_num": 1,
        "bias_slice": 0,
        "predicated": True,
    },
)

WS_ROUTING_CASE = next(
    case for case in LOAD_CASES
    if case["name"] == "LD1B nonzero Ws plus encoded offset"
)
assert WS_ROUTING_CASE["za_base_scalar"] != 0
assert WS_ROUTING_CASE["base_slice"] == (
    WS_ROUTING_CASE["za_base_scalar"] + WS_ROUTING_CASE["encoded_base_slice"]
) % 64
assert WS_ROUTING_CASE["base_slice"] != WS_ROUTING_CASE["encoded_base_slice"]

WV_ROUTING_CASE = next(
    case for case in LOAD_CASES
    if case["name"] == "LDR nonzero Wv plus encoded offset"
)
assert WV_ROUTING_CASE["za_base_scalar"] != 0
assert WV_ROUTING_CASE["base_slice"] == (
    WV_ROUTING_CASE["za_base_scalar"] + WV_ROUTING_CASE["encoded_base_slice"]
) % 64
assert WV_ROUTING_CASE["base_slice"] != WV_ROUTING_CASE["encoded_base_slice"]

_INDEXED_CHILD_RE = re.compile(r"^(.+)\[(\d+)\]$")


def make_patterns():
    """Use an independent RNG so fixture activity cannot perturb test data."""
    rng = random.Random(DATA_SEED)
    return [
        np.array([rng.randrange(1, 256) for _ in range(case["size"])], dtype=np.uint8)
        for case in LOAD_CASES
    ]


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


def resolve_literal_child(handle, name):
    try:
        return getattr(handle, name)
    except AttributeError as attr_exc:
        id_func = getattr(handle, "_id", None)
        if callable(id_func):
            for extended in (False, True):
                try:
                    return id_func(name, extended=extended)
                except (AttributeError, TypeError, IndexError, KeyError):
                    pass
        raise attr_exc


def resolve_child(handle, name):
    match = _INDEXED_CHILD_RE.match(name)
    if match:
        base_name = match.group(1)
        index = int(match.group(2))
        try:
            return resolve_literal_child(handle, base_name)[index]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
        try:
            return handle[index]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
    return resolve_literal_child(handle, name)


def resolve_dut_path(dut, path):
    handle = dut
    names = path.split(".")
    for index, name in enumerate(names):
        try:
            handle = resolve_child(handle, name)
        except AttributeError as exc:
            remaining = ".".join(names[index:])
            try:
                return resolve_literal_child(handle, remaining)
            except AttributeError:
                raise RuntimeError(
                    f"cannot resolve dut.{path}; failed at {name}"
                ) from exc
    return handle


def read_za_matrix(dut):
    pe_array = resolve_dut_path(
        dut,
        "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
    )
    za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    for pe_row in range(PE_DIM):
        for pe_col in range(PE_DIM):
            for local_row in range(CELL_BYTES):
                flat_name = (
                    f"ROW[{pe_row}].COL[{pe_col}].pe_za_{local_row}"
                )
                try:
                    handle = resolve_literal_child(pe_array, flat_name)
                except AttributeError:
                    cell = resolve_dut_path(
                        dut,
                        "core.matrixCore.wrapper.u_backend.u_compute."
                        "u_pe_za_array.u_pe_array."
                        f"ROW[{pe_row}].COL[{pe_col}].u_PE_Node.u_ZA_Mem",
                    )
                    handle = resolve_literal_child(
                        cell, f"o_za_val_{local_row}"
                    )
                word = int(handle.value) & 0xFFFF_FFFF
                global_row = pe_row * CELL_BYTES + local_row
                global_col = pe_col * CELL_BYTES
                za[global_row, global_col : global_col + CELL_BYTES] = list(
                    word.to_bytes(CELL_BYTES, byteorder="little")
                )
    return za


def vector_addresses(case):
    vector_count = {1: 1, 2: 2, 3: 4}[case["vector_num"]]
    dimension = {
        TILE_B: 64,
        TILE_H: 32,
        TILE_S: 16,
        TILE_D: 8,
        TILE_Q: 4,
    }[case["tile_type"]]
    return [
        (case["base_slice"] + case["bias_slice"] * index) % dimension
        for index in range(vector_count)
    ]


def matched_za_slices(case):
    tile = case["tile_type"]
    vertical = case["vertical"]
    da = case["da"]
    matches = set()

    for address in vector_addresses(case):
        if tile == TILE_B:
            fixed = address // 4
            slice_index = address % 4
            for varying in range(16):
                row, col = (varying, fixed) if vertical else (fixed, varying)
                matches.add((row, col, slice_index))
        elif tile == TILE_H:
            fixed = address // 2
            slice_index = (address % 2) * 2 + (da & 1)
            for varying in range(16):
                row, col = (varying, fixed) if vertical else (fixed, varying)
                matches.add((row, col, slice_index))
        elif tile == TILE_S:
            for varying in range(16):
                row, col = (varying, address) if vertical else (address, varying)
                matches.add((row, col, da & 3))
        elif tile == TILE_D:
            slice_base = (da & 1) * 2
            if vertical:
                col = address + 8 * ((da >> 2) & 1)
                rows = range(8, 16) if ((da >> 1) & 1) else range(0, 8)
                for row in rows:
                    matches.add((row, col, slice_base))
                    matches.add((row, col, slice_base + 1))
            else:
                row = address + 8 * ((da >> 1) & 1)
                cols = range(8, 16) if ((da >> 2) & 1) else range(0, 8)
                for col in cols:
                    matches.add((row, col, slice_base))
                    matches.add((row, col, slice_base + 1))
        elif tile == TILE_Q:
            if vertical:
                col = address + 4 * ((da >> 2) & 3)
                rows = range((da & 3) * 4, (da & 3) * 4 + 4)
                for row in rows:
                    for slice_index in range(4):
                        matches.add((row, col, slice_index))
            else:
                row = address + 4 * (da & 3)
                cols = range(((da >> 2) & 3) * 4, ((da >> 2) & 3) * 4 + 4)
                for col in cols:
                    for slice_index in range(4):
                        matches.add((row, col, slice_index))
        else:
            raise AssertionError(f"unsupported tile type {tile}")

    ordered = []
    if tile in (TILE_B, TILE_H):
        if vertical:
            iterator = (
                (row, col, slice_index)
                for col in range(16)
                for slice_index in range(4)
                for row in range(16)
            )
        else:
            iterator = (
                (row, col, slice_index)
                for row in range(16)
                for slice_index in range(4)
                for col in range(16)
            )
    elif vertical:
        iterator = (
            (row, col, slice_index)
            for col in range(16)
            for row in range(16)
            for slice_index in range(4)
        )
    else:
        iterator = (
            (row, col, slice_index)
            for row in range(16)
            for col in range(16)
            for slice_index in range(4)
        )

    for location in iterator:
        if location in matches:
            ordered.append(location)
    return ordered


def byte_is_active(case, byte_index):
    if not case["predicated"]:
        return True
    element_bytes = {
        TILE_B: 1,
        TILE_H: 2,
        TILE_S: 4,
        TILE_D: 8,
        TILE_Q: 16,
    }[case["tile_type"]]
    predicate_bit = (byte_index // element_bytes) * element_bytes
    return ((case["p_mask"] >> predicate_bit) & 1) == 1


def apply_load_to_expected_za(za, case, pattern):
    chunks = [bytes(pattern[index : index + 4]) for index in range(0, len(pattern), 4)]
    locations = matched_za_slices(case)
    assert len(locations) <= len(chunks), (
        f"golden route for {case['name']} needs {len(locations)} chunks, "
        f"but only {len(chunks)} are available"
    )
    for chunk_index, (location, chunk) in enumerate(zip(locations, chunks)):
        pe_row, pe_col, local_row = location
        global_row = pe_row * CELL_BYTES + local_row
        global_col = pe_col * CELL_BYTES
        for byte_lane, byte_value in enumerate(chunk):
            stream_byte = chunk_index * CELL_BYTES + byte_lane
            # LD1 ... /Z: inactive destination elements become zero.
            za[global_row, global_col + byte_lane] = (
                byte_value if byte_is_active(case, stream_byte) else 0
            )


def build_expected_za(patterns):
    za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    for case, pattern in zip(LOAD_CASES, patterns):
        apply_load_to_expected_za(za, case, pattern)
    return za


def assert_za_matches(observed, expected, context):
    if np.array_equal(observed, expected):
        return
    mismatches = np.argwhere(observed != expected)
    details = [
        (
            int(row),
            int(col),
            int(observed[row, col]),
            int(expected[row, col]),
        )
        for row, col in mismatches[:16]
    ]
    raise AssertionError(
        f"{context} has {len(mismatches)} ZA byte mismatches; "
        f"first mismatches (row,col,observed,expected)={details}"
    )


async def observe_load_sequence(dut, patterns, timeout_cycles):
    lsu = resolve_dut_path(dut, "core.matrixCore.wrapper.u_backend.u_lsu")
    req_valid = resolve_literal_child(lsu, "o_mem_req_valid")
    req_ready = resolve_literal_child(lsu, "i_mem_req_ready")
    req_addr = resolve_literal_child(lsu, "o_mem_req_addr")
    req_last = resolve_literal_child(lsu, "o_mem_req_last")
    resp_valid = resolve_literal_child(lsu, "i_lsu_valid")
    resp_last = resolve_literal_child(lsu, "i_lsu_last")
    mem_fault_valid = resolve_literal_child(lsu, "i_mem_fault_valid")
    za_valid = resolve_literal_child(lsu, "o_lsu_za_valid")
    za_write = resolve_literal_child(lsu, "o_lsu_za_write")
    za_ready = resolve_literal_child(lsu, "i_lsu_za_ready")
    za_hold = resolve_literal_child(lsu, "i_lsu_arb_hold")
    za_uop = resolve_literal_child(lsu, "o_lsu_za_uop")
    za_wdata = resolve_literal_child(lsu, "o_lsu_za_wdata")
    za_p_mask = resolve_literal_child(lsu, "o_lsu_za_p_mask")

    case_index = 0
    request_index = 0
    response_index = 0
    events = []
    expected_za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    pending_readback = None

    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)

        # Check one cycle after the write handshake so the PE register update
        # has settled. This prevents later overlapping tile views from hiding
        # an earlier /Z error.
        if pending_readback is not None:
            assert_za_matches(
                read_za_matrix(dut),
                expected_za,
                f"readback after {pending_readback}",
            )
            pending_readback = None

        if case_index >= len(LOAD_CASES) and pending_readback is None:
            return events

        case = LOAD_CASES[case_index]
        expected_offsets = case["expected_request_offsets"]
        beat_count = len(expected_offsets)

        assert int(mem_fault_valid.value) == 0, (
            f"{case['name']} raised matrix memory fault; an inactive address "
            f"must not be accessed"
        )

        if int(req_valid.value) == 1:
            assert request_index < beat_count, (
                f"{case['name']} attempted an extra/inactive memory request "
                f"to 0x{int(req_addr.value):08x}"
            )
            observed_addr = int(req_addr.value)
            observed_last = int(req_last.value)
            request_base = case.get("request_base", case["address"])
            expected_addr = request_base + expected_offsets[request_index]
            expected_last = int(request_index == beat_count - 1)
            assert observed_addr == expected_addr, (
                f"{case['name']} request[{request_index}] address "
                f"0x{observed_addr:08x}, expected 0x{expected_addr:08x}"
            )
            assert observed_last == expected_last, (
                f"{case['name']} request[{request_index}] last={observed_last}, "
                f"expected {expected_last}"
            )
            if int(req_ready.value) == 1:
                dut._log.info(
                    "%s request[%d/%d] cycle=%d addr=0x%08x last=%d",
                    case["name"],
                    request_index,
                    beat_count,
                    cycle,
                    observed_addr,
                    observed_last,
                )
                request_index += 1

        if int(resp_valid.value) == 1:
            assert response_index < beat_count, (
                f"{case['name']} produced an extra memory response"
            )
            observed_last = int(resp_last.value)
            expected_last = int(response_index == beat_count - 1)
            assert observed_last == expected_last, (
                f"{case['name']} response[{response_index}] last={observed_last}, "
                f"expected {expected_last}"
            )
            response_index += 1

        if (
            int(za_valid.value) == 1
            and int(za_write.value) == 1
            and int(za_ready.value) == 1
            and int(za_hold.value) == 0
        ):
            assert request_index == beat_count, (
                f"{case['name']} wrote ZA after {request_index}/{beat_count} requests"
            )
            assert response_index == beat_count, (
                f"{case['name']} wrote ZA after {response_index}/{beat_count} responses"
            )
            uop = int(za_uop.value)
            observed_fields = {
                "funct": (uop >> 64) & 0x7F,
                "rd": (uop >> 48) & 0x1F,
                "vertical": (uop >> 42) & 1,
                "vector_num": (uop >> 35) & 3,
                "base_slice": (uop >> 29) & 0x3F,
            }
            expected_fields = {
                "funct": case["funct"],
                "rd": case["da"],
                "vertical": case["vertical"],
                "vector_num": case["vector_num"],
                "base_slice": case["base_slice"],
            }
            assert observed_fields == expected_fields, (
                f"{case['name']} uop mismatch: observed={observed_fields}, "
                f"expected={expected_fields}"
            )

            observed_data = int(za_wdata.value)
            observed_bytes = observed_data.to_bytes(256, byteorder="little")
            expected_bytes = bytes(patterns[case_index])
            for byte_index, expected_byte in enumerate(expected_bytes):
                if byte_is_active(case, byte_index):
                    assert observed_bytes[byte_index] == expected_byte, (
                        f"{case['name']} active byte[{byte_index}] is "
                        f"0x{observed_bytes[byte_index]:02x}, expected "
                        f"0x{expected_byte:02x}"
                    )
                elif case["predicated"]:
                    assert observed_bytes[byte_index] == 0, (
                        f"{case['name']} inactive byte[{byte_index}] is "
                        f"0x{observed_bytes[byte_index]:02x}, expected zero"
                    )
            data_bits = case["size"] * 8
            if case["size"] < 256:
                assert observed_data >> data_bits == 0, (
                    f"{case['name']} populated data above its 1V payload"
                )
            expected_za_p_mask = (
                0xFFFF_FFFF_FFFF_FFFF if case["predicated"] else case["p_mask"]
            )
            assert int(za_p_mask.value) == expected_za_p_mask, (
                f"{case['name']} predicate mask 0x{int(za_p_mask.value):016x}, "
                f"expected 0x{expected_za_p_mask:016x}"
            )

            apply_load_to_expected_za(expected_za, case, patterns[case_index])
            events.append({"name": case["name"], "cycle": cycle})
            dut._log.info("%s ZA write completed at cycle %d", case["name"], cycle)
            pending_readback = case["name"]
            case_index += 1
            request_index = 0
            response_index = 0

    raise AssertionError(
        f"LOAD ZA sequence timeout after {case_index}/{len(LOAD_CASES)} instructions"
    )


async def observe_load_za_completion_path(dut, expected_loads, timeout_cycles):
    """Check the normal LOAD ZA completion route without injecting stalls."""
    lsu = resolve_dut_path(dut, "core.matrixCore.wrapper.u_backend.u_lsu")
    backend = resolve_dut_path(dut, "core.matrixCore.wrapper.u_backend")
    done_valid = resolve_literal_child(lsu, "o_lsu_rob_done_valid")
    done_ready = resolve_literal_child(lsu, "i_lsu_rob_done_ready")
    done_rob_idx = resolve_literal_child(lsu, "o_lsu_rob_done_rob_idx")
    lsu_wb_valid = resolve_literal_child(lsu, "o_lsu_arb_wb_valid")
    za_commit = resolve_literal_child(backend, "retire_za_commit_valid")

    done_indices = []
    commit_count = 0
    seen_load_done = False

    for _ in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)
        assert int(lsu_wb_valid.value) == 0, (
            "normal LOAD ZA incorrectly used LSU Arb data writeback"
        )

        if int(done_valid.value) == 1 and int(done_ready.value) == 1:
            done_indices.append(int(done_rob_idx.value))
            seen_load_done = True
            assert len(done_indices) <= expected_loads, (
                "observed duplicate/extra LOAD ZA ROB done"
            )

        # XZEROT also produces za_commit, but it retires before the first LOAD
        # ZA done. Count commits only after the first LSU completion appears.
        if seen_load_done and int(za_commit.value) == 1:
            commit_count += 1
            assert commit_count <= expected_loads

        if len(done_indices) == expected_loads and commit_count == expected_loads:
            return {
                "done_indices": done_indices,
                "commit_count": commit_count,
            }

    raise AssertionError(
        "LOAD ZA completion path timeout: "
        f"done={len(done_indices)}/{expected_loads} "
        f"commit={commit_count}/{expected_loads}"
    )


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
async def core_mini_matrix_lsu_load_za_sequence_dtc(dut):
    dut._log.info(
        "LOAD ZA predicated sequence start: address_seed=0x%x "
        "mask_seed=0x%x data_seed=0x%x",
        ADDRESS_LAYOUT_SEED,
        MASK_LAYOUT_SEED,
        DATA_SEED,
    )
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
    assert np.array_equal(actual_elf, expected_elf), "ELF load readback mismatch"

    patterns = make_patterns()
    for case_index, case in enumerate(LOAD_CASES):
        pattern = patterns[case_index]
        write_data = pattern[: case["write_size"]]
        if case["write_size"]:
            await fixture.core_mini_axi.write(case["address"], write_data)
        dut._log.info(
            "prepared %s: %d/%d bytes at 0x%08x mask=0x%016x",
            case["name"],
            case["write_size"],
            case["size"],
            case["address"],
            case["p_mask"],
        )

    protocol_task = cocotb.start_soon(
        observe_load_sequence(dut, patterns, PROTOCOL_TIMEOUT_CYCLES)
    )
    completion_task = cocotb.start_soon(
        observe_load_za_completion_path(
            dut, len(LOAD_CASES), PROTOCOL_TIMEOUT_CYCLES
        )
    )
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(
        fixture, EXEC_TIMEOUT_CYCLES
    )
    events = await protocol_task
    completion = await completion_task
    status = await read_status(fixture)

    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles; status=0x{status:08x} "
        f"completed={len(events)}/{len(LOAD_CASES)}"
    )
    assert status == 0x2000, f"LOAD ZA sequence status=0x{status:08x}"
    assert len(events) == len(LOAD_CASES)
    assert len(completion["done_indices"]) == len(LOAD_CASES)
    assert completion["commit_count"] == len(LOAD_CASES)

    await ClockCycles(dut.io_aclk, 2)
    expected_za = build_expected_za(patterns)
    observed_za = read_za_matrix(dut)
    assert_za_matches(observed_za, expected_za, "final ZA readback")

    dut._log.info(
        "LOAD ZA sequence passed: %d instructions, PSET patterns 0/3, "
        "unaligned LD1B/LD1W, nonzero Ws/Wv routing, /Z masking, inactive-beat "
        "fault suppression, and full 64x64-byte ZA readback",
        len(LOAD_CASES),
    )
