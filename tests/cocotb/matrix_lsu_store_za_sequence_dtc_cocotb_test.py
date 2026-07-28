"""STORE ZA sequence coverage through the real ZA read port and DTCM."""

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
    "matrix_lsu_store_za_sequence_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_store_za_sequence_status"
EXEC_TIMEOUT_CYCLES = 30000
PROTOCOL_TIMEOUT_CYCLES = 30000
DATA_SEED = int(os.environ.get("MATRIX_ZA_STORE_DATA_SEED", "0x57a05a"), 0)
SENTINEL_SEED = DATA_SEED ^ 0x5E471E1

PSET_MASKS = {
    0: 0x0000_0000_0000_0000,
    1: 0xFFFF_FFFF_FFFF_FFFF,
    2: 0x0000_0000_FFFF_FFFF,
    3: 0x5555_5555_5555_5555,
    4: 0x00FF_00FF_00FF_00FF,
    5: 0xA5A5_A5A5_A5A5_A5A5,
}

STORE_CASES = (
    {
        "name": "ST1B aligned all-active horizontal",
        "funct": 0x07,
        "source": 0x14000,
        "target": 0x16040,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[1],
        "rd": 0,
        "vertical": 0,
        "base_slice": 2,
        "predicated": True,
    },
    {
        "name": "ST1H mixed predicate unaligned",
        "funct": 0x09,
        "source": 0x14080,
        "target": 0x16102,
        "element_bytes": 2,
        "p_mask": PSET_MASKS[4],
        "rd": 1,
        "vertical": 0,
        "base_slice": 3,
        "predicated": True,
    },
    {
        "name": "ST1W mixed predicate unaligned",
        "funct": 0x0B,
        "source": 0x14100,
        "target": 0x16204,
        "element_bytes": 4,
        "p_mask": PSET_MASKS[5],
        "rd": 2,
        "vertical": 0,
        "base_slice": 1,
        "predicated": True,
    },
    {
        "name": "ST1D mixed predicate unaligned",
        "funct": 0x08,
        "source": 0x14180,
        "target": 0x16308,
        "element_bytes": 8,
        "p_mask": PSET_MASKS[4],
        "rd": 1,
        "vertical": 0,
        "base_slice": 1,
        "predicated": True,
    },
    {
        "name": "ST1Q inactive trailing beat",
        "funct": 0x0A,
        "source": 0x14200,
        "target": 0x16410,
        "element_bytes": 16,
        "p_mask": PSET_MASKS[2],
        "rd": 2,
        "vertical": 0,
        "base_slice": 0,
        "predicated": True,
    },
    {
        "name": "ST1W mixed predicate vertical",
        "funct": 0x0B,
        "source": 0x14280,
        "target": 0x16500,
        "element_bytes": 4,
        "p_mask": PSET_MASKS[5],
        "rd": 1,
        "vertical": 1,
        "base_slice": 3,
        "predicated": True,
    },
    {
        "name": "ST1B nonzero Ws unaligned",
        "funct": 0x07,
        "source": 0x14300,
        "target": 0x16603,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[1],
        "rd": 0,
        "vertical": 0,
        "encoded_base_slice": 3,
        "base_slice": 20,
        "predicated": True,
    },
    {
        "name": "ST1B all-inactive",
        "funct": 0x07,
        "source": 0x14380,
        "target": 0x16705,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[0],
        "rd": 0,
        "vertical": 0,
        "base_slice": 13,
        "predicated": True,
    },
    {
        "name": "ST1B inactive upper-beat fault suppression",
        "funct": 0x07,
        "source": 0x14400,
        "target": 0x17FE0,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[2],
        "rd": 0,
        "vertical": 0,
        "base_slice": 14,
        "predicated": True,
        "read_limit": 32,
    },
    {
        "name": "STR nonzero Wv array vector",
        "funct": 0x0C,
        "source": 0x140C0,
        "target": 0x160C0,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[1],
        "rd": 0,
        "vertical": 0,
        "encoded_base_slice": 3,
        "base_slice": 8,
        "predicated": False,
    },
)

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


def make_patterns():
    rng = random.Random(DATA_SEED)
    return tuple(
        np.array([rng.randrange(1, 256) for _ in range(64)], dtype=np.uint8)
        for _ in STORE_CASES
    )


def byte_is_active(case, byte_index):
    if not case["predicated"]:
        return True
    predicate_bit = (byte_index // case["element_bytes"]) * case["element_bytes"]
    return ((case["p_mask"] >> predicate_bit) & 1) == 1


def memory_window(case):
    base = case["target"] & ~0x1F
    byte_offset = case["target"] - base
    full_size = ((byte_offset + 64 + 31) // 32) * 32
    return base, min(full_size, case.get("read_limit", full_size))


def expected_store_beats(case, pattern):
    request_base = case["target"] & ~0x1F
    byte_offset = case["target"] - request_base
    physical_beats = (byte_offset + 64 + 31) // 32
    beats = []

    for beat_index in range(physical_beats):
        data = bytearray(32)
        wstrb = 0
        for byte_lane in range(32):
            architectural_byte = beat_index * 32 + byte_lane - byte_offset
            if 0 <= architectural_byte < 64:
                data[byte_lane] = int(pattern[architectural_byte])
                if byte_is_active(case, architectural_byte):
                    wstrb |= 1 << byte_lane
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


def build_expected_window(case, pattern, initial):
    window_base, window_size = memory_window(case)
    expected = bytearray(initial)
    assert len(expected) == window_size
    for byte_index, value in enumerate(pattern):
        address = case["target"] + byte_index
        relative = address - window_base
        if 0 <= relative < window_size and byte_is_active(case, byte_index):
            expected[relative] = int(value)
    return np.frombuffer(bytes(expected), dtype=np.uint8)


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


async def observe_store_sequence(dut, patterns, timeout_cycles):
    backend = resolve_dut_path(dut, "core.matrixCore.wrapper.u_backend")
    lsu = resolve_literal_child(backend, "u_lsu")

    disp_valid = resolve_literal_child(backend, "lsu_disp_valid")
    disp_ready = resolve_literal_child(backend, "lsu_disp_ready")
    disp_uop = resolve_literal_child(backend, "lsu_disp_uop_data")
    disp_rob_idx = resolve_literal_child(backend, "lsu_disp_rob_idx")
    req_valid = resolve_literal_child(lsu, "o_mem_req_valid")
    req_ready = resolve_literal_child(lsu, "i_mem_req_ready")
    req_write = resolve_literal_child(lsu, "o_mem_req_write")
    req_addr = resolve_literal_child(lsu, "o_mem_req_addr")
    req_data = resolve_literal_child(lsu, "o_mem_req_data")
    req_wstrb = resolve_literal_child(lsu, "o_mem_req_wstrb")
    req_last = resolve_literal_child(lsu, "o_mem_req_last")
    mem_fault = resolve_literal_child(lsu, "i_mem_fault_valid")
    za_valid = resolve_literal_child(lsu, "o_lsu_za_valid")
    za_write = resolve_literal_child(lsu, "o_lsu_za_write")
    za_ready = resolve_literal_child(lsu, "i_lsu_za_ready")
    za_hold = resolve_literal_child(lsu, "i_lsu_arb_hold")
    za_uop = resolve_literal_child(lsu, "o_lsu_za_uop")
    za_rdata = resolve_literal_child(lsu, "i_lsu_za_rdata")
    done_valid = resolve_literal_child(lsu, "o_lsu_rob_done_valid")
    done_ready = resolve_literal_child(lsu, "i_lsu_rob_done_ready")
    done_rob_idx = resolve_literal_child(lsu, "o_lsu_rob_done_rob_idx")
    arb_wb_valid = resolve_literal_child(lsu, "o_lsu_arb_wb_valid")
    za_commit = resolve_literal_child(backend, "retire_za_commit_valid")

    store_queue = []
    dispatched = 0
    completed = []
    za_commit_count = 0
    expected_za_commits = 1 + 2 * len(STORE_CASES)  # XZEROT + LOAD/STORE pairs.

    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)

        assert int(mem_fault.value) == 0, "STORE ZA raised an unexpected memory fault"
        assert int(arb_wb_valid.value) == 0, (
            "normal STORE ZA incorrectly used the LSU Arb data-writeback path"
        )

        if int(za_commit.value) == 1:
            za_commit_count += 1
            assert za_commit_count <= expected_za_commits, "extra ZA retirement"

        if int(disp_valid.value) == 1 and int(disp_ready.value) == 1:
            uop = int(disp_uop.value)
            funct = (uop >> 64) & 0x7F
            is_load = (uop >> 37) & 1
            if not is_load and 0x07 <= funct <= 0x0C:
                assert dispatched < len(STORE_CASES), "extra STORE ZA dispatch"
                case = STORE_CASES[dispatched]
                observed_fields = {
                    "funct": funct,
                    "rd": (uop >> 48) & 0x1F,
                    "vertical": (uop >> 42) & 1,
                    "vector_num": (uop >> 35) & 3,
                    "base_slice": (uop >> 29) & 0x3F,
                }
                expected_fields = {
                    "funct": case["funct"],
                    "rd": case["rd"],
                    "vertical": case["vertical"],
                    "vector_num": 1,
                    "base_slice": case.get(
                        "encoded_base_slice", case["base_slice"]
                    ),
                }
                assert observed_fields == expected_fields, (
                    f"{case['name']} dispatch uop mismatch: "
                    f"observed={observed_fields}, expected={expected_fields}"
                )
                store_queue.append(
                    {
                        "index": dispatched,
                        "rob_idx": int(disp_rob_idx.value),
                        "request_index": 0,
                        "za_reads": 0,
                    }
                )
                dispatched += 1

        if (
            int(za_valid.value) == 1
            and int(za_write.value) == 0
            and int(za_ready.value) == 1
            and int(za_hold.value) == 0
        ):
            assert store_queue, "ZA read occurred before a STORE ZA dispatch"
            active = store_queue[0]
            case = STORE_CASES[active["index"]]
            assert case["p_mask"] != 0, (
                f"{case['name']} is all-inactive but still read ZA"
            )
            active["za_reads"] += 1
            assert active["za_reads"] == 1, f"{case['name']} read ZA more than once"
            observed_za_uop = int(za_uop.value)
            assert ((observed_za_uop >> 29) & 0x3F) == case["base_slice"], (
                f"{case['name']} effective ZA slice "
                f"{(observed_za_uop >> 29) & 0x3F}, "
                f"expected {case['base_slice']}"
            )
            observed = int(za_rdata.value).to_bytes(256, byteorder="little")[:64]
            expected = bytes(patterns[active["index"]])
            assert observed == expected, f"{case['name']} ZA read data mismatch"

        if int(req_valid.value) == 1 and int(req_write.value) == 1:
            assert store_queue, "store request occurred before STORE ZA dispatch"
            active = store_queue[0]
            case = STORE_CASES[active["index"]]
            expected_beats = expected_store_beats(
                case, patterns[active["index"]]
            )
            request_index = active["request_index"]
            assert request_index < len(expected_beats), (
                f"{case['name']} produced an extra/inactive store beat"
            )
            expected = expected_beats[request_index]
            observed_data = int(req_data.value).to_bytes(32, byteorder="little")
            assert int(req_addr.value) == expected["address"], (
                f"{case['name']} beat[{request_index}] address "
                f"0x{int(req_addr.value):08x}, expected 0x{expected['address']:08x}"
            )
            assert int(req_wstrb.value) == expected["wstrb"], (
                f"{case['name']} beat[{request_index}] wstrb "
                f"0x{int(req_wstrb.value):08x}, expected 0x{expected['wstrb']:08x}"
            )
            assert observed_data == expected["data"], (
                f"{case['name']} beat[{request_index}] data placement mismatch"
            )
            assert int(req_last.value) == expected["last"], (
                f"{case['name']} beat[{request_index}] last={int(req_last.value)}, "
                f"expected {expected['last']}"
            )
            if int(req_ready.value) == 1:
                dut._log.info(
                    "%s store beat[%d/%d] cycle=%d addr=0x%08x "
                    "wstrb=0x%08x last=%d",
                    case["name"],
                    request_index,
                    len(expected_beats),
                    cycle,
                    expected["address"],
                    expected["wstrb"],
                    expected["last"],
                )
                active["request_index"] += 1

        if int(done_valid.value) == 1 and int(done_ready.value) == 1:
            observed_rob_idx = int(done_rob_idx.value)
            if store_queue and observed_rob_idx == store_queue[0]["rob_idx"]:
                active = store_queue.pop(0)
                case = STORE_CASES[active["index"]]
                expected_beats = expected_store_beats(
                    case, patterns[active["index"]]
                )
                assert active["request_index"] == len(expected_beats), (
                    f"{case['name']} completed after "
                    f"{active['request_index']}/{len(expected_beats)} store beats"
                )
                expected_za_reads = int(bool(expected_beats))
                assert active["za_reads"] == expected_za_reads, (
                    f"{case['name']} ZA read count={active['za_reads']}, "
                    f"expected {expected_za_reads}"
                )
                completed.append(
                    {
                        "name": case["name"],
                        "cycle": cycle,
                        "beats": len(expected_beats),
                    }
                )
                dut._log.info("%s completed at cycle %d", case["name"], cycle)

        if (
            len(completed) == len(STORE_CASES)
            and za_commit_count == expected_za_commits
        ):
            assert dispatched == len(STORE_CASES)
            assert not store_queue
            return {
                "completed": completed,
                "za_commit_count": za_commit_count,
            }

    raise AssertionError(
        f"STORE ZA timeout: dispatched={dispatched}/{len(STORE_CASES)} "
        f"completed={len(completed)}/{len(STORE_CASES)} "
        f"za_commits={za_commit_count}/{expected_za_commits}"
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
async def core_mini_matrix_lsu_store_za_sequence_dtc(dut):
    dut._log.info(
        "STORE ZA sequence start: cases=%d data_seed=0x%x sentinel_seed=0x%x",
        len(STORE_CASES),
        DATA_SEED,
        SENTINEL_SEED,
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
    sentinel_rng = random.Random(SENTINEL_SEED)
    initial_windows = []
    for case, pattern in zip(STORE_CASES, patterns):
        await fixture.core_mini_axi.write(case["source"], pattern)
        window_base, window_size = memory_window(case)
        initial = np.array(
            [sentinel_rng.randrange(1, 256) for _ in range(window_size)],
            dtype=np.uint8,
        )
        await fixture.core_mini_axi.write(window_base, initial)
        initial_windows.append(initial)
        dut._log.info(
            "prepared %s source=0x%08x target=0x%08x mask=0x%016x",
            case["name"],
            case["source"],
            case["target"],
            case["p_mask"],
        )

    protocol_task = cocotb.start_soon(
        observe_store_sequence(dut, patterns, PROTOCOL_TIMEOUT_CYCLES)
    )
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(
        fixture, EXEC_TIMEOUT_CYCLES
    )
    protocol = await protocol_task
    status = await read_status(fixture)

    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles; status=0x{status:08x}"
    )
    assert status == 0x2000, f"STORE ZA sequence status=0x{status:08x}"

    for case, pattern, initial in zip(STORE_CASES, patterns, initial_windows):
        window_base, window_size = memory_window(case)
        observed = await fixture.core_mini_axi.read(window_base, window_size)
        expected = build_expected_window(case, pattern, initial)
        assert np.array_equal(observed, expected), (
            f"{case['name']} final DTCM readback mismatch at "
            f"0x{window_base:08x}"
        )

    await ClockCycles(dut.io_aclk, 2)
    total_beats = sum(
        len(expected_store_beats(case, pattern))
        for case, pattern in zip(STORE_CASES, patterns)
    )
    dut._log.info(
        "STORE ZA sequence passed: %d instructions, %d accepted store beats; "
        "ST1B/H/W/D/Q, STR, horizontal/vertical, P0-P7, nonzero Ws/Wv, "
        "unaligned three-beat placement, inactive-beat suppression, exact "
        "data/wstrb/last, ROB done, ZA retirement, and final DTCM readback",
        len(protocol["completed"]),
        total_beats,
    )
