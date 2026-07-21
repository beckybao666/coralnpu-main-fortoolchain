"""Mixed LOAD dependency test for PRF, ZRF, ZA, LSU, Arb and ROB ordering."""

import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


SEQUENCE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_mixed_load_hazard_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_mixed_load_hazard_status"
START_SYMBOL = "matrix_lsu_mixed_load_hazard_start"
START_MAGIC = 0xC0DEC0DE
STARTUP_TIMEOUT_CYCLES = 5000
TIMEOUT_CYCLES = 20000
BEAT_BYTES = 32
VL_BYTES = 64
PREDICATE_BYTES = 8
ZA_DIM_BYTES = 64
PE_DIM = 16
CELL_BYTES = 4
MEM_BASE = 0x00014000
MEM_SIZE = 0x00001A00

P0_MASK = 0xA55A_A55A_A55A_A55A
P1_MASK = 0x0101_0101_0101_0101
P7_MASK = 0x8000_0001_8000_0001
P2_OLD_MASK = 0x3333_3333_3333_3333
P2_NEW_MASK = 0x1111_1111_1111_1111
P3_OLD_MASK = 0xFFFF_0000_FFFF_0000
P3_NEW_MASK = 0x0F0F_0F0F_0F0F_0F0F
P5_MASK = 0x9249_2492_4924_9249
P6_MASK = 0x8181_1818_4242_2424

RN_ADDR = {
    1: 0x00014018,
    2: 0x00014100,
    3: 0x0001421C,
    4: 0x00014300,
    5: 0x00014408,
    6: 0x00014500,
    7: 0x00014600,
    8: 0x0001471C,
    9: 0x00014800,
    10: 0x00014908,
    11: 0x00014A18,
    13: 0x00014B00,
    14: 0x00014C00,
    15: 0x00014D00,
    16: 0x00014E00,
    17: 0x00014F00,
    18: 0x00015000,
    19: 0x00015100,
    20: 0x00015200,
    21: 0x00015300,
    22: 0x00015400,
    23: 0x00015500,
    24: 0x00015600,
    25: 0x0001571C,
    26: 0x00015800,
    27: 0x00015900,
}

_INDEXED_CHILD_RE = re.compile(r"^(.+)\[(\d+)\]$")


def encode_pldr(rn, imm9, preg):
    return (
        (0x12 << 27)
        | ((imm9 & 0x1FF) << 18)
        | ((preg & 0xF) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_zldr(rn, imm9, zreg):
    return (
        (0x11 << 27)
        | ((imm9 & 0x1FF) << 18)
        | ((zreg & 0x1F) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_zld1(funct5, rn, preg, zreg):
    return (
        ((funct5 & 0x1F) << 27)
        | ((zreg & 0x1F) << 17)
        | ((preg & 0x7) << 13)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_ld1b(rn, preg, base_slice):
    return (
        (0x01 << 27)
        | ((base_slice & 0xF) << 18)
        | ((preg & 0x7) << 15)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def pldr(name, rn, preg, value):
    return {
        "name": name,
        "kind": "pldr",
        "word": encode_pldr(rn, 0, preg),
        "rn": rn,
        "address": RN_ADDR[rn],
        "dest_kind": "prf",
        "dest": preg,
        "source": np.frombuffer(value.to_bytes(8, "little"), dtype=np.uint8),
        "expected": np.frombuffer(value.to_bytes(8, "little"), dtype=np.uint8),
    }


def vector_pattern(index):
    seed = (0x31 + 0x19 * index) & 0xFF
    step = 5 + 2 * (index % 7)
    return np.array(
        [(seed + step * byte_index) & 0xFF for byte_index in range(VL_BYTES)],
        dtype=np.uint8,
    )


def apply_zeroing_predicate(source, element_bytes, predicate):
    result = np.zeros_like(source)
    for byte_index, byte_value in enumerate(source):
        predicate_bit = (byte_index // element_bytes) * element_bytes
        if (predicate >> predicate_bit) & 1:
            result[byte_index] = byte_value
    return result


def vector_load(name, kind, rn, dest_kind, dest, word, predicate=None,
                element_bytes=1, za_slice=None):
    source = vector_pattern(len(_OPS_BUILD))
    expected = (
        source.copy()
        if predicate is None
        else apply_zeroing_predicate(source, element_bytes, predicate)
    )
    return {
        "name": name,
        "kind": kind,
        "word": word,
        "rn": rn,
        "address": RN_ADDR[rn],
        "dest_kind": dest_kind,
        "dest": dest,
        "predicate": predicate,
        "element_bytes": element_bytes,
        "za_slice": za_slice,
        "source": source,
        "expected": expected,
    }


_OPS_BUILD = []


def add(op):
    _OPS_BUILD.append(op)


# Three direct PRF RAW chains, including P7 and a cross-beat PLDR.
add(pldr("RAW PLDR P0", 1, 0, P0_MASK))
add(vector_load(
    "RAW P0 -> LD1B ZA slice 1", "ld1b", 2, "za", 1,
    encode_ld1b(2, 0, 1), P0_MASK, 1, 1,
))
add(pldr("RAW cross-beat PLDR P1", 3, 1, P1_MASK))
add(vector_load(
    "RAW P1 -> ZLD1W z4", "zld1w", 4, "zrf", 4,
    encode_zld1(0x0F, 4, 1, 4), P1_MASK, 4,
))
add(pldr("RAW PLDR P7", 5, 7, P7_MASK))
add(vector_load(
    "RAW P7 -> ZLD1B z5", "zld1b", 6, "zrf", 5,
    encode_zld1(0x0D, 6, 7, 5), P7_MASK, 1,
))

# Two PRF WAW chains. Each younger PLDR is followed by a true consumer.
add(pldr("WAW PLDR P2 old", 7, 2, P2_OLD_MASK))
add(pldr("WAW PLDR P2 new cross-beat", 8, 2, P2_NEW_MASK))
add(vector_load(
    "RAW newest P2 -> ZLD1H z6", "zld1h", 9, "zrf", 6,
    encode_zld1(0x0E, 9, 2, 6), P2_NEW_MASK, 2,
))
add(pldr("WAW PLDR P3 old", 10, 3, P3_OLD_MASK))
add(pldr("WAW PLDR P3 new", 11, 3, P3_NEW_MASK))
add(vector_load(
    "RAW newest P3 -> LD1B ZA slice 2", "ld1b", 13, "za", 2,
    encode_ld1b(13, 3, 2), P3_NEW_MASK, 1, 2,
))

# Same-type and cross-type ZRF WAW chains.
add(vector_load(
    "WAW ZLDR z8 old", "zldr", 14, "zrf", 8,
    encode_zldr(14, 0, 8),
))
add(vector_load(
    "WAW ZLDR z8 new", "zldr", 15, "zrf", 8,
    encode_zldr(15, 0, 8),
))
add(vector_load(
    "WAW ZLD1B z9 old", "zld1b", 16, "zrf", 9,
    encode_zld1(0x0D, 16, 0, 9), P0_MASK, 1,
))
add(vector_load(
    "WAW ZLDR z9 new", "zldr", 17, "zrf", 9,
    encode_zldr(17, 0, 9),
))
add(vector_load(
    "WAW ZLDR z10 old", "zldr", 18, "zrf", 10,
    encode_zldr(18, 0, 10),
))
add(vector_load(
    "WAW ZLD1W z10 new", "zld1w", 19, "zrf", 10,
    encode_zld1(0x0F, 19, 1, 10), P1_MASK, 4,
))

# Two writes to the same physical ZA row/slice.
add(vector_load(
    "WAW LD1B ZA slice 5 old", "ld1b", 20, "za", 5,
    encode_ld1b(20, 0, 5), P0_MASK, 1, 5,
))
add(vector_load(
    "WAW LD1B ZA slice 5 new", "ld1b", 21, "za", 5,
    encode_ld1b(21, 1, 5), P1_MASK, 1, 5,
))

# Independent destinations ensure that dependency checks do not deadlock.
add(pldr("Independent PLDR P5", 22, 5, P5_MASK))
add(vector_load(
    "Independent ZLDR z15", "zldr", 23, "zrf", 15,
    encode_zldr(23, 0, 15),
))
add(vector_load(
    "Independent LD1B ZA slice 7", "ld1b", 24, "za", 7,
    encode_ld1b(24, 0, 7), P0_MASK, 1, 7,
))

# Producer -> independent LOAD -> dependent consumer. The middle ZLDR must
# dispatch while P6 is still busy; only the final ZLD1B may be held by P6.
add(pldr("Selective producer PLDR P6", 25, 6, P6_MASK))
add(vector_load(
    "Selective independent ZLDR z20", "zldr", 26, "zrf", 20,
    encode_zldr(26, 0, 20),
))
add(vector_load(
    "Selective dependent P6 -> ZLD1B z21", "zld1b", 27, "zrf", 21,
    encode_zld1(0x0D, 27, 6, 21), P6_MASK, 1,
))

OPS = tuple(_OPS_BUILD)

HAZARDS = (
    {"name": "PRF RAW P0->LD1B", "producer": 0, "consumer": 1},
    {"name": "PRF RAW P1->ZLD1W", "producer": 2, "consumer": 3},
    {"name": "PRF RAW P7->ZLD1B", "producer": 4, "consumer": 5},
    {"name": "PRF WAW P2", "producer": 6, "consumer": 7},
    {"name": "PRF RAW newest P2", "producer": 7, "consumer": 8},
    {"name": "PRF WAW P3", "producer": 9, "consumer": 10},
    {"name": "PRF RAW newest P3", "producer": 10, "consumer": 11},
    {"name": "ZRF WAW z8", "producer": 12, "consumer": 13},
    {"name": "ZRF WAW z9 cross-type", "producer": 14, "consumer": 15},
    {"name": "ZRF WAW z10 cross-type", "producer": 16, "consumer": 17},
    {"name": "ZA WAW slice 5", "producer": 18, "consumer": 19},
    {"name": "PRF RAW selective P6", "producer": 23, "consumer": 25},
)

SELECTIVITY_CASES = (
    {
        "name": "P6 allows independent ZLDR",
        "producer": 23,
        "independent": 24,
        "consumer": 25,
    },
)


def bytes_to_le_int(data):
    return int.from_bytes(bytes(data), byteorder="little")


def build_memory_and_beats():
    memory = np.array(
        [(0xD3 + 13 * byte_index) & 0xFF for byte_index in range(MEM_SIZE)],
        dtype=np.uint8,
    )
    for op in OPS:
        offset = op["address"] - MEM_BASE
        source = op["source"]
        assert 0 <= offset and offset + len(source) <= MEM_SIZE
        memory[offset : offset + len(source)] = source

    beats = []
    for op_index, op in enumerate(OPS):
        address = op["address"]
        size = len(op["source"])
        aligned = address & ~(BEAT_BYTES - 1)
        count = ((address - aligned) + size + BEAT_BYTES - 1) // BEAT_BYTES
        for beat_index in range(count):
            beat_address = aligned + beat_index * BEAT_BYTES
            begin = beat_address - MEM_BASE
            data = memory[begin : begin + BEAT_BYTES]
            beats.append({
                "op_index": op_index,
                "beat_index": beat_index,
                "address": beat_address,
                "last": beat_index == count - 1,
                "data": bytes_to_le_int(data),
            })
    return memory, tuple(beats)


MEMORY, EXPECTED_BEATS = build_memory_and_beats()
ARB_OPS = tuple(op for op in OPS if op["dest_kind"] in ("prf", "zrf"))
ZA_OPS = tuple(op for op in OPS if op["dest_kind"] == "za")


def final_register_values():
    prf = {}
    zrf = {}
    za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    for op in OPS:
        if op["dest_kind"] == "prf":
            prf[op["dest"]] = bytes_to_le_int(op["expected"])
        elif op["dest_kind"] == "zrf":
            zrf[op["dest"]] = bytes_to_le_int(op["expected"])
        else:
            za[op["za_slice"], :] = op["expected"]
    return prf, zrf, za


EXPECTED_PRF, EXPECTED_ZRF, EXPECTED_ZA = final_register_values()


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
    return resolve_literal_child(handle, name)


def resolve_dut_path(dut, candidates, label):
    for path in candidates:
        handle = dut
        try:
            for name in path.split("."):
                handle = resolve_child(handle, name)
            dut._log.info("resolved %s at dut.%s", label, path)
            return handle
        except AttributeError:
            continue
    raise RuntimeError(f"cannot resolve {label}; checked: {candidates}")


def backend_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
            "matrixCore.wrapper.u_backend",
        ],
        "Matrix backend",
    )


def lsu_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_lsu",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_lsu",
            "matrixCore.wrapper.u_backend.u_lsu",
        ],
        "Matrix LSU",
    )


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


def read_za_matrix(dut):
    pe_array = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
            "matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
        ],
        "PE ZA array",
    )
    za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    for pe_row in range(PE_DIM):
        for pe_col in range(PE_DIM):
            for local_row in range(CELL_BYTES):
                flat_name = f"ROW[{pe_row}].COL[{pe_col}].pe_za_{local_row}"
                try:
                    handle = resolve_literal_child(pe_array, flat_name)
                except AttributeError:
                    cell = resolve_dut_path(
                        dut,
                        [
                            "core.matrixCore.wrapper.u_backend.u_compute."
                            "u_pe_za_array.u_pe_array."
                            f"ROW[{pe_row}].COL[{pe_col}].u_PE_Node.u_ZA_Mem"
                        ],
                        "ZA cell",
                    )
                    handle = resolve_literal_child(cell, f"o_za_val_{local_row}")
                word = int(handle.value) & 0xFFFF_FFFF
                row = pe_row * CELL_BYTES + local_row
                col = pe_col * CELL_BYTES
                za[row, col : col + CELL_BYTES] = np.frombuffer(
                    word.to_bytes(CELL_BYTES, "little"), dtype=np.uint8
                )
    return za


async def load_and_check_elf(dut, fixture, elf_path):
    await fixture.load_elf_and_lookup_symbols(
        elf_path, [STATUS_SYMBOL, START_SYMBOL]
    )
    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        text_segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(text_segment["p_paddr"])
        expected = np.frombuffer(text_segment.data()[:16], dtype=np.uint8)
    actual = await fixture.core_mini_axi.read(load_addr, len(expected))
    assert np.array_equal(actual, expected), "ELF load readback mismatch"
    dut._log.info("ELF readback PASS at 0x%08x", load_addr)


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


async def wait_for_status(dut, fixture, expected):
    """Wait until CRT startup has finished and main() reaches the start gate."""
    last_status = None
    for cycle in range(STARTUP_TIMEOUT_CYCLES):
        if cycle % 16 == 0:
            last_status = await read_status(fixture)
            if last_status == expected:
                dut._log.info(
                    "CPU reached start gate after %d cycles, status=0x%08x",
                    cycle, last_status,
                )
                return
        await RisingEdge(dut.io_aclk)
    raise AssertionError(
        f"CPU did not reach start gate; status=0x{last_status:08x}, "
        f"expected 0x{expected:08x}"
    )


async def initialize_registers(dut):
    msrf = msrf_mem_handle(dut)
    prf = prf_mem_handle(dut)
    zrf = zrf_mem_handle(dut)

    msrf[0].value = 0
    msrf[12].value = 0
    for rn, address in RN_ADDR.items():
        msrf[rn].value = address

    for preg, expected in EXPECTED_PRF.items():
        prf[preg].value = expected ^ 0xFFFF_FFFF_FFFF_FFFF
    zrf_poison = int.from_bytes(bytes([0xC7]) * VL_BYTES, "little")
    for zreg in EXPECTED_ZRF:
        zrf[zreg].value = zrf_poison

    await RisingEdge(dut.io_aclk)
    for rn, address in RN_ADDR.items():
        assert int(msrf[rn].value) == address, (
            f"MSRF R{rn} initialization mismatch"
        )
    assert int(msrf[12].value) == 0, "MSRF R12 ZA slice bias must be zero"


async def observe_memory_protocol(dut):
    backend = backend_handle(dut)
    req_valid = backend.o_mem_req_valid
    req_ready = backend.i_mem_req_ready
    req_write = backend.o_mem_req_write
    req_addr = backend.o_mem_req_addr
    req_wstrb = backend.o_mem_req_wstrb
    req_last = backend.o_mem_req_last
    rsp_valid = backend.i_lsu_valid
    rsp_data = backend.i_lsu_data
    rsp_last = backend.i_lsu_last
    fault_valid = backend.i_mem_fault_valid
    fault_cause = backend.i_mem_fault_cause

    request_index = 0
    response_index = 0
    for cycle in range(TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()
        assert int(fault_valid.value) == 0, (
            f"unexpected memory fault cause=0x{int(fault_cause.value):08x}"
        )

        if int(req_valid.value):
            assert request_index < len(EXPECTED_BEATS), "extra memory request"
            expected = EXPECTED_BEATS[request_index]
            op = OPS[expected["op_index"]]
            assert int(req_write.value) == 0, f"{op['name']} issued a store"
            assert int(req_addr.value) == expected["address"], (
                f"{op['name']} request address 0x{int(req_addr.value):08x}, "
                f"expected 0x{expected['address']:08x}"
            )
            assert int(req_last.value) == int(expected["last"])
            assert int(req_wstrb.value) == 0xFFFF_FFFF
            if int(req_ready.value):
                dut._log.info(
                    "REQ[%d] cycle=%d %s beat=%d addr=0x%08x last=%d",
                    request_index, cycle, op["name"], expected["beat_index"],
                    expected["address"], expected["last"],
                )
                request_index += 1

        if int(rsp_valid.value):
            assert response_index < len(EXPECTED_BEATS), "extra memory response"
            expected = EXPECTED_BEATS[response_index]
            op = OPS[expected["op_index"]]
            assert int(rsp_data.value) == expected["data"], (
                f"{op['name']} response data mismatch at beat "
                f"{expected['beat_index']}"
            )
            assert int(rsp_last.value) == int(expected["last"])
            response_index += 1

        if (
            request_index == len(EXPECTED_BEATS)
            and response_index == len(EXPECTED_BEATS)
        ):
            return {"requests": request_index, "responses": response_index}

    raise AssertionError(
        f"memory protocol timeout: requests={request_index}/{len(EXPECTED_BEATS)} "
        f"responses={response_index}/{len(EXPECTED_BEATS)}"
    )


async def observe_writeback_paths(dut):
    backend = backend_handle(dut)
    lsu = lsu_handle(dut)

    wb_valid = backend.lsu_wb_we
    wb_ack = backend.lsu_wb_ack
    wb_hold = backend.lsu_hold
    wb_rob_idx = backend.lsu_wb_rob_idx
    wb_waddr = backend.lsu_wb_waddr
    wb_wdata = backend.lsu_wb_wdata
    wb_we_byte = backend.lsu_wb_we_byte
    wb_exception = backend.lsu_wb_exception
    wb_cause = backend.lsu_wb_cause

    za_valid = lsu.o_lsu_za_valid
    za_write = lsu.o_lsu_za_write
    za_ready = lsu.i_lsu_za_ready
    za_hold = lsu.i_lsu_arb_hold
    za_uop = lsu.o_lsu_za_uop
    za_wdata = lsu.o_lsu_za_wdata
    za_p_mask = lsu.o_lsu_za_p_mask

    arb_index = 0
    za_index = 0
    active_wb_payload = None
    rob_indices = []

    for cycle in range(TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()

        if int(wb_valid.value):
            assert arb_index < len(ARB_OPS), "extra LSU Arb writeback"
            op = ARB_OPS[arb_index]
            payload = (
                int(wb_rob_idx.value),
                int(wb_waddr.value),
                int(wb_wdata.value),
                int(wb_we_byte.value),
                int(wb_exception.value),
                int(wb_cause.value),
            )
            if active_wb_payload is None:
                active_wb_payload = payload
            else:
                assert payload == active_wb_payload, (
                    f"{op['name']} Arb payload changed before acknowledge"
                )

            width_bytes = PREDICATE_BYTES if op["dest_kind"] == "prf" else VL_BYTES
            data_mask = (1 << (width_bytes * 8)) - 1
            assert payload[1] == op["dest"]
            assert payload[2] & data_mask == bytes_to_le_int(op["expected"])
            assert payload[3] == (1 << width_bytes) - 1
            assert payload[4] == 0 and payload[5] == 0

            if int(wb_ack.value) and not int(wb_hold.value):
                rob_indices.append(payload[0])
                dut._log.info(
                    "ARB[%d] cycle=%d rob=%d %s PASS",
                    arb_index, cycle, payload[0], op["name"],
                )
                arb_index += 1
                active_wb_payload = None
        elif active_wb_payload is not None:
            raise AssertionError("LSU Arb valid dropped before acknowledge")

        if (
            int(za_valid.value)
            and int(za_write.value)
            and int(za_ready.value)
            and not int(za_hold.value)
        ):
            assert za_index < len(ZA_OPS), "extra LOAD ZA write"
            op = ZA_OPS[za_index]
            uop = int(za_uop.value)
            assert ((uop >> 64) & 0x7F) == 0x01
            assert ((uop >> 29) & 0x3F) == op["za_slice"]
            observed = int(za_wdata.value).to_bytes(256, "little")
            assert observed[:VL_BYTES] == bytes(op["expected"]), (
                f"{op['name']} ZA payload mismatch"
            )
            assert observed[VL_BYTES:] == bytes(256 - VL_BYTES), (
                f"{op['name']} populated data above its 1V payload"
            )
            assert int(za_p_mask.value) == 0xFFFF_FFFF_FFFF_FFFF, (
                f"{op['name']} must send an all-one mask after LSU /Z processing"
            )
            assert int(wb_valid.value) == 0, (
                f"{op['name']} incorrectly used Arb data writeback"
            )
            dut._log.info(
                "ZA[%d] cycle=%d slice=%d %s PASS",
                za_index, cycle, op["za_slice"], op["name"],
            )
            za_index += 1

        if arb_index == len(ARB_OPS) and za_index == len(ZA_OPS):
            return {
                "arb_count": arb_index,
                "za_count": za_index,
                "rob_indices": rob_indices,
            }

    raise AssertionError(
        f"writeback timeout: arb={arb_index}/{len(ARB_OPS)} "
        f"za={za_index}/{len(ZA_OPS)}"
    )


async def observe_scoreboard_and_retire(dut):
    backend = backend_handle(dut)
    inst_valid = backend.i_inst_valid
    inst_word = backend.i_inst_inst
    dispatch_ready = backend.dispatch_ready
    lsu_disp_valid = backend.lsu_disp_valid
    lsu_disp_ready = backend.lsu_disp_ready
    alloc_ready = backend.alloc_ready

    prf_we = backend.retire_prf_we
    prf_waddr = backend.retire_prf_waddr
    prf_wdata = backend.retire_prf_wdata
    zrf_we = backend.retire_zrf_we
    zrf_we_byte = backend.retire_zrf_we_byte
    zrf_waddr = backend.retire_zrf_waddr
    zrf_wdata = backend.retire_zrf_wdata
    za_commit = backend.retire_za_commit_valid

    runtime_hazards = [
        dict(item, producer_dispatched=False, released=False,
             stall_cycles=0, scoreboard_stall_cycles=0,
             consumer_dispatched=False)
        for item in HAZARDS
    ]
    runtime_selectivity = [
        dict(item, producer_dispatched=False, producer_retire_cycle=None,
             independent_dispatch_cycle=None, ready_window_seen=False)
        for item in SELECTIVITY_CASES
    ]
    dispatch_index = 0
    retire_index = 0
    zero_commit_seen = False
    dispatch_cycles = []
    retire_cycles = []

    for cycle in range(TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()

        presented_word = int(inst_word.value) if int(inst_valid.value) else None
        ready = int(dispatch_ready.value)

        for hazard in runtime_hazards:
            consumer_word = OPS[hazard["consumer"]]["word"]
            if (
                hazard["producer_dispatched"]
                and not hazard["released"]
                and presented_word == consumer_word
            ):
                assert ready == 0, (
                    f"{hazard['name']} consumer became dispatch-ready before "
                    "the producer retired"
                )
                assert int(lsu_disp_valid.value) == 0
                hazard["stall_cycles"] += 1
                if int(lsu_disp_ready.value) and int(alloc_ready.value):
                    hazard["scoreboard_stall_cycles"] += 1

        for case in runtime_selectivity:
            independent_word = OPS[case["independent"]]["word"]
            if (
                case["producer_dispatched"]
                and case["producer_retire_cycle"] is None
                and presented_word == independent_word
                and int(lsu_disp_ready.value)
                and int(alloc_ready.value)
            ):
                case["ready_window_seen"] = True
                assert ready == 1, (
                    f"{case['name']} independent LOAD was blocked despite "
                    "LSU and ROB being ready"
                )
                assert int(lsu_disp_valid.value) == 1, (
                    f"{case['name']} independent LOAD did not reach LSU_RS"
                )

        if presented_word is not None and ready:
            if presented_word == 0x7600002B:
                dut._log.info("dispatch cycle=%d XZEROT", cycle)
            elif dispatch_index < len(OPS):
                op = OPS[dispatch_index]
                assert presented_word == op["word"], (
                    f"LOAD dispatch order mismatch at index {dispatch_index}: "
                    f"got 0x{presented_word:08x}, expected "
                    f"0x{op['word']:08x} ({op['name']})"
                )
                assert int(lsu_disp_valid.value) == 1, (
                    f"{op['name']} frontend handshake did not dispatch to LSU"
                )
                for hazard in runtime_hazards:
                    if hazard["consumer"] == dispatch_index:
                        assert hazard["released"], (
                            f"{hazard['name']} consumer dispatched before release"
                        )
                        hazard["consumer_dispatched"] = True
                    if hazard["producer"] == dispatch_index:
                        hazard["producer_dispatched"] = True
                for case in runtime_selectivity:
                    if case["producer"] == dispatch_index:
                        case["producer_dispatched"] = True
                    if case["independent"] == dispatch_index:
                        assert case["producer_dispatched"], (
                            f"{case['name']} independent LOAD dispatched before "
                            "its producer"
                        )
                        assert case["producer_retire_cycle"] is None, (
                            f"{case['name']} did not overlap the producer"
                        )
                        case["independent_dispatch_cycle"] = cycle
                dispatch_cycles.append(cycle)
                dut._log.info(
                    "DISPATCH[%d] cycle=%d %s", dispatch_index, cycle, op["name"]
                )
                dispatch_index += 1

        events = []
        if int(prf_we.value):
            events.append("prf")
        if int(zrf_we.value):
            events.append("zrf")
        if int(za_commit.value):
            events.append("za")
        assert len(events) <= 1, f"multiple retire classes in cycle {cycle}: {events}"

        if events:
            kind = events[0]
            if kind == "za" and not zero_commit_seen and retire_index == 0:
                zero_commit_seen = True
                dut._log.info("retire cycle=%d XZEROT ZA commit", cycle)
            else:
                assert retire_index < len(OPS), f"extra {kind} retire event"
                op = OPS[retire_index]
                assert kind == op["dest_kind"], (
                    f"retire order mismatch at index {retire_index}: got {kind}, "
                    f"expected {op['dest_kind']} for {op['name']}"
                )
                if kind == "prf":
                    assert int(prf_waddr.value) == op["dest"]
                    assert int(prf_wdata.value) == bytes_to_le_int(op["expected"])
                elif kind == "zrf":
                    assert int(zrf_waddr.value) == op["dest"]
                    assert int(zrf_we_byte.value) == (1 << VL_BYTES) - 1
                    data_mask = (1 << (VL_BYTES * 8)) - 1
                    assert int(zrf_wdata.value) & data_mask == bytes_to_le_int(
                        op["expected"]
                    )

                for hazard in runtime_hazards:
                    if hazard["producer"] == retire_index:
                        hazard["released"] = True
                for case in runtime_selectivity:
                    if case["producer"] == retire_index:
                        case["producer_retire_cycle"] = cycle
                retire_cycles.append(cycle)
                dut._log.info(
                    "RETIRE[%d] cycle=%d %s", retire_index, cycle, op["name"]
                )
                retire_index += 1

        if dispatch_index == len(OPS) and retire_index == len(OPS):
            for hazard in runtime_hazards:
                assert hazard["released"]
                assert hazard["consumer_dispatched"]
                assert hazard["stall_cycles"] > 0, (
                    f"{hazard['name']} was never visibly stalled; this run did "
                    "not exercise the intended scoreboard dependency"
                )
                assert hazard["scoreboard_stall_cycles"] > 0, (
                    f"{hazard['name']} only stalled while LSU/ROB was unavailable; "
                    "the run did not isolate a scoreboard-caused stall"
                )
                dut._log.info(
                    "HAZARD PASS %-28s stalled=%d scoreboard_only=%d cycles",
                    hazard["name"], hazard["stall_cycles"],
                    hazard["scoreboard_stall_cycles"],
                )
            for case in runtime_selectivity:
                assert case["ready_window_seen"], (
                    f"{case['name']} never observed LSU and ROB ready while the "
                    "independent LOAD was presented"
                )
                assert case["independent_dispatch_cycle"] is not None
                assert case["producer_retire_cycle"] is not None
                assert (
                    case["independent_dispatch_cycle"]
                    < case["producer_retire_cycle"]
                ), (
                    f"{case['name']} independent LOAD did not dispatch before "
                    "producer retire"
                )
                dut._log.info(
                    "SELECTIVITY PASS %-25s independent_dispatch=%d "
                    "producer_retire=%d",
                    case["name"], case["independent_dispatch_cycle"],
                    case["producer_retire_cycle"],
                )
            return {
                "dispatch_cycles": dispatch_cycles,
                "retire_cycles": retire_cycles,
                "hazards": runtime_hazards,
                "selectivity": runtime_selectivity,
            }

    raise AssertionError(
        f"scoreboard timeout: dispatch={dispatch_index}/{len(OPS)} "
        f"retire={retire_index}/{len(OPS)}"
    )


async def wait_until_halt_or_fault(dut):
    for cycle in range(1, TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", TIMEOUT_CYCLES


def assert_za_matches(observed, expected):
    if np.array_equal(observed, expected):
        return
    mismatches = np.argwhere(observed != expected)
    details = [
        (int(row), int(col), int(observed[row, col]), int(expected[row, col]))
        for row, col in mismatches[:16]
    ]
    raise AssertionError(
        f"final ZA has {len(mismatches)} byte mismatches; "
        f"first (row,col,observed,expected)={details}"
    )


@cocotb.test()
async def core_mini_matrix_lsu_mixed_load_hazard_dtc(dut):
    dut._log.info(
        "mixed LOAD hazard test start: loads=%d beats=%d hazards=%d "
        "selectivity=%d",
        len(OPS), len(EXPECTED_BEATS), len(HAZARDS), len(SELECTIVITY_CASES),
    )
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(SEQUENCE_ELF)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {SEQUENCE_ELF}"
    await load_and_check_elf(dut, fixture, elf_path)

    await fixture.core_mini_axi.write(MEM_BASE, MEMORY)
    memory_readback = await fixture.core_mini_axi.read(MEM_BASE, MEM_SIZE)
    assert np.array_equal(memory_readback, MEMORY), "DTCM source image mismatch"

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_for_status(dut, fixture, 0x1000)
    await initialize_registers(dut)

    # Start observers only after CRT/main startup. The CPU is still held in
    # the C start-gate loop, so no Matrix event can be missed here.
    memory_task = cocotb.start_soon(observe_memory_protocol(dut))
    writeback_task = cocotb.start_soon(observe_writeback_paths(dut))
    scoreboard_task = cocotb.start_soon(observe_scoreboard_and_retire(dut))

    await fixture.write_word(START_SYMBOL, START_MAGIC)
    dut._log.info("released CPU start gate")

    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(dut)
    memory_result = await memory_task
    writeback_result = await writeback_task
    scoreboard_result = await scoreboard_task

    status = await read_status(fixture)
    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"status=0x{status:08x}, expected 0x00002000"

    await ClockCycles(dut.io_aclk, 2)
    await ReadOnly()
    prf = prf_mem_handle(dut)
    for preg, expected in EXPECTED_PRF.items():
        observed = int(prf[preg].value)
        assert observed == expected, (
            f"final PRF P{preg}=0x{observed:016x}, expected 0x{expected:016x}"
        )

    zrf = zrf_mem_handle(dut)
    for zreg, expected in EXPECTED_ZRF.items():
        observed = int(zrf[zreg].value)
        assert observed == expected, f"final ZRF z{zreg} mismatch"

    assert_za_matches(read_za_matrix(dut), EXPECTED_ZA)

    dut._log.info(
        "mixed LOAD hazard PASS: %d loads, %d request/response beats, "
        "%d Arb writebacks, %d ZA writes, %d directed RAW/WAW hazards; "
        "%d producer/independent/consumer selectivity cases; "
        "memory=%s writeback=%s dispatches=%d retires=%d",
        len(OPS), len(EXPECTED_BEATS), len(ARB_OPS), len(ZA_OPS), len(HAZARDS),
        len(SELECTIVITY_CASES), memory_result, writeback_result,
        len(scoreboard_result["dispatch_cycles"]),
        len(scoreboard_result["retire_cycles"]),
    )
