"""End-to-end ZST1B/H/W/D, ZSTR and PSTR sequence coverage."""

import os
import random
import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


SEQUENCE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_store_zrf_prf_sequence_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_store_zrf_prf_sequence_status"
EXEC_TIMEOUT_CYCLES = 30000
PROTOCOL_TIMEOUT_CYCLES = 30000
DATA_SEED = int(os.environ.get("MATRIX_REG_STORE_DATA_SEED", "0x5a17e"), 0)
SENTINEL_SEED = DATA_SEED ^ 0x5E471E1

P0_ALL = 0xFFFF_FFFF_FFFF_FFFF
P1_MIXED_H = 0x00FF_00FF_00FF_00FF
P2_MIXED_W = 0xA5A5_A5A5_A5A5_A5A5
P3_MIXED_D = 0x0001_0001_0001_0001
P4_PAYLOAD = 0x0123_4567_89AB_CDEF

STORE_CASES = (
    {
        "name": "ZST1B aligned-source unaligned-target all-active",
        "funct": 0x13,
        "target": 0x16003,
        "length": 64,
        "element_bytes": 1,
        "p_mask": P0_ALL,
        "preg": 0,
        "zreg": 1,
        "vector_num": 1,
    },
    {
        "name": "ZST1H loaded mixed predicate",
        "funct": 0x14,
        "target": 0x16086,
        "length": 64,
        "element_bytes": 2,
        "p_mask": P1_MIXED_H,
        "preg": 1,
        "zreg": 2,
        "vector_num": 1,
    },
    {
        "name": "ZST1W PSET mixed predicate",
        "funct": 0x15,
        "target": 0x16108,
        "length": 64,
        "element_bytes": 4,
        "p_mask": P2_MIXED_W,
        "preg": 2,
        "zreg": 3,
        "vector_num": 1,
    },
    {
        "name": "ZST1D loaded alternating predicate",
        "funct": 0x16,
        "target": 0x16188,
        "length": 64,
        "element_bytes": 8,
        "p_mask": P3_MIXED_D,
        "preg": 3,
        "zreg": 4,
        "vector_num": 1,
    },
    {
        "name": "ZSTR full-vector unaligned",
        "funct": 0x17,
        "target": 0x1645B,
        "length": 64,
        "element_bytes": 1,
        "p_mask": P0_ALL,
        "preg": None,
        "zreg": 5,
        "vector_num": 1,
    },
    {
        "name": "PSTR cross-beat predicate",
        "funct": 0x18,
        "target": 0x1661F,
        "length": 8,
        "element_bytes": 1,
        "p_mask": P4_PAYLOAD,
        "preg": 4,
        "zreg": None,
        "vector_num": 0,
    },
    {
        "name": "ZST1B all-inactive zero-request completion",
        "funct": 0x13,
        "target": 0x16225,
        "length": 64,
        "element_bytes": 1,
        "p_mask": 0,
        "preg": 5,
        "zreg": 1,
        "vector_num": 1,
    },
)

ZRF_SOURCE_ADDRS = {
    zreg: 0x14000 + (zreg - 1) * 64 for zreg in range(1, 6)
}
PRF_SOURCE_ADDRS = {1: 0x14200, 3: 0x14208, 4: 0x14210}
PRF_SOURCE_VALUES = {1: P1_MIXED_H, 3: P3_MIXED_D, 4: P4_PAYLOAD}

_INDEXED_CHILD_RE = re.compile(r"^(.+)\[(\d+)\]$")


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
        try:
            return resolve_literal_child(handle, match.group(1))[int(match.group(2))]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
    return resolve_literal_child(handle, name)


def resolve_dut_path(dut, candidates, description):
    errors = []
    for path in candidates:
        handle = dut
        try:
            for name in path.split("."):
                handle = resolve_child(handle, name)
            return handle
        except (AttributeError, RuntimeError) as exc:
            errors.append(f"{path}: {exc}")
    raise RuntimeError(f"cannot resolve {description}: {'; '.join(errors)}")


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


def make_zrf_patterns():
    rng = random.Random(DATA_SEED)
    return {
        zreg: np.array([rng.randrange(1, 256) for _ in range(64)], dtype=np.uint8)
        for zreg in range(1, 6)
    }


def byte_is_active(case, byte_index):
    if case["funct"] >= 0x17:
        return True
    predicate_bit = (byte_index // case["element_bytes"]) * case["element_bytes"]
    return ((case["p_mask"] >> predicate_bit) & 1) == 1


def case_payload(case, zrf_patterns):
    if case["funct"] == 0x18:
        return int(case["p_mask"]).to_bytes(8, byteorder="little")
    return bytes(zrf_patterns[case["zreg"]])


def memory_window(case):
    base = case["target"] & ~0x1F
    byte_offset = case["target"] - base
    size = ((byte_offset + case["length"] + 31) // 32) * 32
    return base, size


def expected_store_beats(case, payload):
    request_base = case["target"] & ~0x1F
    byte_offset = case["target"] - request_base
    physical_beats = (byte_offset + case["length"] + 31) // 32
    beats = []

    for beat_index in range(physical_beats):
        data = bytearray(32)
        wstrb = 0
        for lane in range(32):
            byte_index = beat_index * 32 + lane - byte_offset
            if 0 <= byte_index < case["length"]:
                data[lane] = payload[byte_index]
                if byte_is_active(case, byte_index):
                    wstrb |= 1 << lane
        if wstrb:
            beats.append(
                {
                    "address": request_base + beat_index * 32,
                    "data": bytes(data),
                    "wstrb": wstrb,
                }
            )

    for index, beat in enumerate(beats):
        beat["last"] = int(index == len(beats) - 1)
    return beats


def expected_window(case, payload, initial):
    base, size = memory_window(case)
    result = bytearray(initial)
    assert len(result) == size
    for byte_index, value in enumerate(payload):
        if byte_is_active(case, byte_index):
            result[case["target"] - base + byte_index] = value
    return np.frombuffer(bytes(result), dtype=np.uint8)


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


async def observe_store_sequence(dut, zrf_patterns, timeout_cycles):
    backend = backend_handle(dut)
    lsu = resolve_literal_child(backend, "u_lsu")

    disp_valid = resolve_literal_child(backend, "lsu_disp_valid")
    disp_ready = resolve_literal_child(backend, "lsu_disp_ready")
    disp_uop = resolve_literal_child(backend, "lsu_disp_uop_data")
    disp_rob_idx = resolve_literal_child(backend, "lsu_disp_rob_idx")
    retire_zrf_we = resolve_literal_child(backend, "retire_zrf_we")
    retire_zrf_waddr = resolve_literal_child(backend, "retire_zrf_waddr")
    retire_prf_we = resolve_literal_child(backend, "retire_prf_we")
    retire_prf_waddr = resolve_literal_child(backend, "retire_prf_waddr")
    req_valid = resolve_literal_child(lsu, "o_mem_req_valid")
    req_ready = resolve_literal_child(lsu, "i_mem_req_ready")
    req_write = resolve_literal_child(lsu, "o_mem_req_write")
    req_addr = resolve_literal_child(lsu, "o_mem_req_addr")
    req_data = resolve_literal_child(lsu, "o_mem_req_data")
    req_wstrb = resolve_literal_child(lsu, "o_mem_req_wstrb")
    req_last = resolve_literal_child(lsu, "o_mem_req_last")
    mem_fault = resolve_literal_child(lsu, "i_mem_fault_valid")
    mem_fault_cause = resolve_literal_child(lsu, "i_mem_fault_cause")
    za_valid = resolve_literal_child(lsu, "o_lsu_za_valid")
    done_valid = resolve_literal_child(lsu, "o_lsu_rob_done_valid")
    done_ready = resolve_literal_child(lsu, "i_lsu_rob_done_ready")
    done_rob_idx = resolve_literal_child(lsu, "o_lsu_rob_done_rob_idx")
    arb_wb_valid = resolve_literal_child(lsu, "o_lsu_arb_wb_valid")

    retired_zrf = set()
    retired_prf = set()
    store_queue = []
    dispatched = 0
    completed = []

    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)

        if int(mem_fault.value):
            active_case = (
                STORE_CASES[store_queue[0]["index"]]["name"]
                if store_queue
                else "producer load or store before queue insertion"
            )
            raise AssertionError(
                "matrix memory fault: "
                f"cause={int(mem_fault_cause.value)} "
                f"req_valid={int(req_valid.value)} "
                f"req_write={int(req_write.value)} "
                f"req_addr=0x{int(req_addr.value):08x} "
                f"req_wstrb=0x{int(req_wstrb.value):08x} "
                f"req_last={int(req_last.value)} "
                f"active_case={active_case}"
            )
        assert int(za_valid.value) == 0, "STORE ZRF/PRF incorrectly entered the ZA path"

        if int(retire_zrf_we.value):
            retired_zrf.add(int(retire_zrf_waddr.value))
        if int(retire_prf_we.value):
            retired_prf.add(int(retire_prf_waddr.value))

        if store_queue:
            assert int(arb_wb_valid.value) == 0, (
                "normal STORE ZRF/PRF incorrectly used Arb data writeback"
            )

        if int(disp_valid.value) and int(disp_ready.value):
            uop = int(disp_uop.value)
            funct = (uop >> 64) & 0x7F
            if 0x13 <= funct <= 0x18:
                assert dispatched < len(STORE_CASES), "extra STORE ZRF/PRF dispatch"
                case = STORE_CASES[dispatched]
                observed = {
                    "funct": funct,
                    "source": (uop >> 48) & 0x1F,
                    "preg": (uop >> 7) & 0x7,
                    "is_load": (uop >> 37) & 1,
                    "vector_num": (uop >> 35) & 0x3,
                }
                expected = {
                    "funct": case["funct"],
                    "source": case["zreg"] or 0,
                    "preg": case["preg"] or 0,
                    "is_load": 0,
                    "vector_num": case["vector_num"],
                }
                assert observed == expected, (
                    f"{case['name']} dispatch mismatch: {observed} != {expected}"
                )
                if case["zreg"] is not None:
                    assert case["zreg"] in retired_zrf, (
                        f"{case['name']} dispatched before Z{case['zreg']} retired"
                    )
                if case["preg"] is not None:
                    assert case["preg"] in retired_prf, (
                        f"{case['name']} dispatched before P{case['preg']} retired"
                    )
                store_queue.append(
                    {
                        "index": dispatched,
                        "rob_idx": int(disp_rob_idx.value),
                        "request_index": 0,
                    }
                )
                dispatched += 1

        if int(req_valid.value) and int(req_write.value):
            assert store_queue, "store request occurred before store dispatch"
            active = store_queue[0]
            case = STORE_CASES[active["index"]]
            payload = case_payload(case, zrf_patterns)
            beats = expected_store_beats(case, payload)
            index = active["request_index"]
            assert index < len(beats), f"{case['name']} produced an extra store beat"
            expected = beats[index]
            observed_data = int(req_data.value).to_bytes(32, byteorder="little")
            assert int(req_addr.value) == expected["address"], (
                f"{case['name']} beat[{index}] address=0x{int(req_addr.value):08x}, "
                f"expected=0x{expected['address']:08x}"
            )
            assert observed_data == expected["data"], (
                f"{case['name']} beat[{index}] data placement mismatch"
            )
            assert int(req_wstrb.value) == expected["wstrb"], (
                f"{case['name']} beat[{index}] wstrb=0x{int(req_wstrb.value):08x}, "
                f"expected=0x{expected['wstrb']:08x}"
            )
            assert int(req_last.value) == expected["last"], (
                f"{case['name']} beat[{index}] last mismatch"
            )
            if int(req_ready.value):
                active["request_index"] += 1

        if int(done_valid.value) and int(done_ready.value):
            assert store_queue, "ROB done occurred without an active register store"
            active = store_queue.pop(0)
            case = STORE_CASES[active["index"]]
            beats = expected_store_beats(case, case_payload(case, zrf_patterns))
            assert int(done_rob_idx.value) == active["rob_idx"], (
                f"{case['name']} ROB done index mismatch"
            )
            assert active["request_index"] == len(beats), (
                f"{case['name']} completed after {active['request_index']}/{len(beats)} beats"
            )
            completed.append(case["name"])
            dut._log.info(
                "%s completed at cycle %d with %d store beats",
                case["name"],
                cycle,
                len(beats),
            )

        if len(completed) == len(STORE_CASES):
            assert dispatched == len(STORE_CASES)
            assert not store_queue
            return completed

    raise AssertionError(
        f"STORE ZRF/PRF timeout: dispatched={dispatched}/{len(STORE_CASES)} "
        f"completed={len(completed)}/{len(STORE_CASES)}"
    )


async def run_until_halt_or_fault(fixture, timeout_cycles, msrf_mem):
    dut = fixture.core_mini_axi.dut
    await fixture.core_mini_axi.execute_from(fixture.entry_point)

    # execute_from() releases the CPU/Matrix reset. Initialize bases that a
    # single MLIM cannot represent only after that reset is inactive; writing
    # them earlier lets matrix_backend_msrf's reset loop clear them again.
    msrf_mem[11].value = 0x1641B
    msrf_mem[12].value = 0x16617
    await RisingEdge(dut.io_aclk)
    await ReadOnly()
    assert int(msrf_mem[11].value) == 0x1641B
    assert int(msrf_mem[12].value) == 0x16617

    for cycle in range(1, timeout_cycles + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", timeout_cycles


@cocotb.test()
async def core_mini_matrix_lsu_store_zrf_prf_sequence_dtc(dut):
    dut._log.info(
        "STORE ZRF/PRF sequence start: cases=%d seed=0x%x",
        len(STORE_CASES),
        DATA_SEED,
    )
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(SEQUENCE_ELF)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {SEQUENCE_ELF}"

    await fixture.load_elf_and_lookup_symbols(elf_path, [STATUS_SYMBOL])
    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        text_segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(text_segment["p_paddr"])
        expected_elf = np.frombuffer(text_segment.data()[:16], dtype=np.uint8)
    actual_elf = await fixture.core_mini_axi.read(load_addr, len(expected_elf))
    assert np.array_equal(actual_elf, expected_elf), "ELF load readback mismatch"

    # MLIM writes either the high or low fragment as a complete value; it does
    # not merge two writes. Keep the handles here, but initialize them only
    # after execute_from() releases the CPU/Matrix reset.
    msrf_mem = msrf_mem_handle(dut)

    zrf_patterns = make_zrf_patterns()
    for zreg, address in ZRF_SOURCE_ADDRS.items():
        await fixture.core_mini_axi.write(address, zrf_patterns[zreg])
    for preg, address in PRF_SOURCE_ADDRS.items():
        value = np.frombuffer(
            PRF_SOURCE_VALUES[preg].to_bytes(8, byteorder="little"),
            dtype=np.uint8,
        )
        await fixture.core_mini_axi.write(address, value)

    sentinel_rng = random.Random(SENTINEL_SEED)
    initial_windows = []
    for case in STORE_CASES:
        base, size = memory_window(case)
        initial = np.array(
            [sentinel_rng.randrange(1, 256) for _ in range(size)],
            dtype=np.uint8,
        )
        await fixture.core_mini_axi.write(base, initial)
        initial_windows.append(initial)

    protocol_task = cocotb.start_soon(
        observe_store_sequence(dut, zrf_patterns, PROTOCOL_TIMEOUT_CYCLES)
    )
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(
        fixture, EXEC_TIMEOUT_CYCLES, msrf_mem
    )
    completed = await protocol_task
    status = await read_status(fixture)

    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles; status=0x{status:08x}"
    )
    assert status == 0x2000, f"STORE sequence status=0x{status:08x}"

    for case, initial in zip(STORE_CASES, initial_windows):
        base, size = memory_window(case)
        observed = await fixture.core_mini_axi.read(base, size)
        expected = expected_window(case, case_payload(case, zrf_patterns), initial)
        assert np.array_equal(observed, expected), (
            f"{case['name']} final DTCM readback mismatch at 0x{base:08x}"
        )

    await ReadOnly()
    zrf_mem = zrf_mem_handle(dut)
    for zreg, pattern in zrf_patterns.items():
        observed = int(zrf_mem[zreg].value).to_bytes(64, byteorder="little")
        assert observed == bytes(pattern), f"STORE modified source Z{zreg}"

    expected_prf = {0: P0_ALL, 1: P1_MIXED_H, 2: P2_MIXED_W,
                    3: P3_MIXED_D, 4: P4_PAYLOAD, 5: 0}
    prf_mem = prf_mem_handle(dut)
    for preg, expected in expected_prf.items():
        observed = int(prf_mem[preg].value)
        assert observed == expected, (
            f"STORE modified source P{preg}: 0x{observed:016x} != 0x{expected:016x}"
        )

    await ClockCycles(dut.io_aclk, 2)
    total_beats = sum(
        len(expected_store_beats(case, case_payload(case, zrf_patterns)))
        for case in STORE_CASES
    )
    dut._log.info(
        "STORE ZRF/PRF PASS: %d instructions, %d accepted store beats; "
        "ZST1B/H/W/D, ZSTR, PSTR, ZRF/PRF RAW, masks, unaligned and "
        "cross-beat writes, exact data/wstrb/last, ROB done, source preservation "
        "and final DTCM readback",
        len(completed),
        total_beats,
    )
