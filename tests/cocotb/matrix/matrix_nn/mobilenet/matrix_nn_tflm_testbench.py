"""TFLM-driven MobileNet MatrixCore host service.

In this flow SCore owns the TFLM interpreter and tensor_arena.  Cocotb only
services explicit host requests: preload MatrixCore operands through backdoor,
read ZA raw accumulators through backdoor, and write the raw tile to an SCore
buffer for scalar requantization.
"""

from dataclasses import dataclass
import os
from pathlib import Path
import time

import cocotb
from cocotb.triggers import ClockCycles
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles

from coralnpu_test_utils.sim_test_fixture import Fixture
from matrix.matrix_nn.mobilenet.matrix_nn_tflm_backdoor import (
    find_matrix_handles,
    read_za_s32_tile_plane0,
    write_mobile_smopa_operands,
)
from matrix.matrix_nn.mobilenet.matrix_nn_tflm_descriptor import (
    TileCommand,
    build_layer_descs,
    iter_tiles,
    matrix_layers,
    validate_mobilenet_descriptors,
)
from matrix.matrix_nn.mobilenet.matrix_nn_tflm_golden import (
    build_golden_trace,
    compare_bytes,
    compare_raw_tile,
)
from matrix.matrix_nn.mobilenet.matrix_nn_tflm_manifest import parse_tflite
from matrix.matrix_nn.mobilenet.matrix_nn_tflm_pack import pack_smopa_inputs


MATRIX_NN_TFLM_ELF = "coralnpu_hw/tests/cocotb/matrix_nn_mobilenet_tflm_runner.elf"
MOBILENET_TFLITE = (
    "coralnpu_hw/tests/cocotb/tutorial/tfmicro/models/"
    "mobilenet_v1_0.25_224_int8_dummy.tflite"
)

REQ_NONE = 0
REQ_PRELOAD_OPERANDS = 1
REQ_DUMP_RAW_TILE = 2

REQ_NAMES = {
    REQ_NONE: "NONE",
    REQ_PRELOAD_OPERANDS: "PRELOAD_OPERANDS",
    REQ_DUMP_RAW_TILE: "DUMP_RAW_TILE",
}

STATUS_ALLOCATED = 0x4D540010
STATUS_READY_ALLOCATE = 0x4D540008
STATUS_LIMIT_STOP = 0x4D542100
STATUS_DONE = 0x4D542000
STATUS_ERROR = 0x4D54DEAD
ALLOC_PHASE_DONE = 2
NO_LIMIT = 0xFFFFFFFF

STATUS_NAMES = {
    0x4D540000: "BOOT",
    STATUS_READY_ALLOCATE: "READY_ALLOCATE",
    STATUS_ALLOCATED: "ALLOCATED",
    0x4D541000: "RUNNING",
    0x4D541100: "WAIT_HOST",
    STATUS_LIMIT_STOP: "LIMIT_STOP",
    STATUS_DONE: "DONE",
    STATUS_ERROR: "ERROR",
}

OP_NAMES = {
    0: "NONE",
    1: "CONV_2D",
    2: "DEPTHWISE_CONV_2D",
    3: "RESHAPE",
    4: "AVERAGE_POOL_2D",
    5: "SOFTMAX",
    6: "STRIDED_SLICE",
    7: "PAD",
    8: "MEAN",
    9: "SHAPE",
    10: "PACK",
}

ALLOC_PHASE_NAMES = {
    0: "IDLE",
    1: "BEGIN",
    2: "DONE",
    3: "ERROR",
}

PREPARE_PHASE_NAMES = {
    0: "IDLE",
    1: "BEGIN",
    2: "DONE",
    3: "ERROR",
}

MAIN_STAGE_NAMES = {
    1: "BOOT",
    2: "MODEL_READY",
    3: "REGISTER_BEGIN",
    4: "REGISTER_DONE",
    5: "INTERPRETER_BEGIN",
    6: "INTERPRETER_DONE",
    7: "READY_ALLOCATE",
    8: "ALLOCATE_BEGIN",
    9: "ALLOCATE_DONE",
    10: "INPUT_COPY_BEGIN",
    11: "INPUT_COPY_DONE",
    12: "INVOKE_BEGIN",
    13: "INVOKE_DONE",
    14: "OUTPUT_COPY_BEGIN",
    15: "DONE",
    0xDEAD: "ERROR",
}

EVAL_PHASE_NAMES = {
    0: "IDLE",
    1: "BEGIN",
    2: "BUILD_PARAMS",
    3: "PRELOAD_REQUEST",
    4: "WAIT_HOST",
    5: "SMOPA",
    6: "DUMP_REQUEST",
    7: "POSTPROCESS",
    8: "DONE",
    9: "ERROR",
    10: "ZERO_TILE",
}

REQUEST_FIELDS = [
    "abi_version",
    "seq",
    "kind",
    "op_type",
    "matrix_op_index",
    "tile_m",
    "tile_n",
    "k_block",
    "k_blocks",
    "m",
    "n",
    "k",
    "m_valid",
    "n_valid",
    "k_valid",
    "input_addr",
    "filter_addr",
    "bias_addr",
    "output_addr",
    "raw_addr",
    "input_h",
    "input_w",
    "input_c",
    "output_h",
    "output_w",
    "output_c",
    "filter_h",
    "filter_w",
    "stride_h",
    "stride_w",
    "dilation_h",
    "dilation_w",
    "pad_h",
    "pad_w",
    "input_offset",
    "weights_offset",
    "output_offset",
    "activation_min",
    "activation_max",
    "output_multiplier_addr",
    "output_shift_addr",
]

SYMBOLS = [
    "inference_status",
    "inference_status_message",
    "inference_input",
    "inference_output",
    "matrix_nn_tflm_request",
    "matrix_nn_tflm_request_seq",
    "matrix_nn_tflm_ack_seq",
    "matrix_nn_tflm_status",
    "matrix_nn_tflm_error",
    "matrix_nn_tflm_expected_word",
    "matrix_nn_tflm_retired_smopa",
    "matrix_nn_tflm_matrix_op_counter",
    "matrix_nn_tflm_completed_output_tiles",
    "matrix_nn_tflm_stop_before_allocate",
    "matrix_nn_tflm_stop_after_allocate",
    "matrix_nn_tflm_stop_after_matrix_ops",
    "matrix_nn_tflm_stop_after_output_tiles",
    "matrix_nn_tflm_allocate_phase",
    "matrix_nn_tflm_main_stage",
    "matrix_nn_tflm_main_heartbeat",
    "matrix_nn_tflm_prepare_counter",
    "matrix_nn_tflm_prepare_op_type",
    "matrix_nn_tflm_prepare_phase",
    "matrix_nn_tflm_prepare_result",
    "matrix_nn_tflm_eval_op_type",
    "matrix_nn_tflm_eval_phase",
    "matrix_nn_tflm_eval_matrix_op_index",
    "matrix_nn_tflm_eval_tile_m",
    "matrix_nn_tflm_eval_tile_n",
    "matrix_nn_tflm_eval_k_block",
    "matrix_nn_tflm_eval_progress_counter",
    "matrix_nn_tflm_raw_tile",
]


@dataclass(frozen=True)
class MatrixNNTflmRunConfig:
    stop_before_allocate: bool = False
    stop_after_allocate: bool = False
    stop_after_matrix_ops: int | None = None
    stop_after_output_tiles: int | None = None
    timeout_cycles: int = 130_000_000
    # Service polling affects how quickly cocotb observes and services SCore requests.
    poll_cycles: int = 1024
    # Allocate polling only checks AllocateTensors progress; it is not a log interval.
    allocate_poll_cycles: int = 65_536
    # Progress log settings only control monitoring cadence and do not cap ClockCycles steps.
    progress_log_cycles: int = 262_144
    progress_log_seconds: float = 30.0
    progress_poll_cycles: int = 1024
    log_host_events: bool = True
    log_matrix_instr_events: bool = True
    log_golden_raw_pass: bool = False
    log_golden_raw_values: bool = False
    backdoor_verify_writes: bool = True
    golden_compare_every_tiles: int = 1
    seed: int = 0


@dataclass(frozen=True)
class MatrixNNTflmGoldenConfig:
    stop_after_matrix_ops: int | None = None
    stop_after_output_tiles: int | None = None


def _effective_timeout_cycles(config):
    value = os.getenv("MATRIX_NN_TFLM_TIMEOUT_CYCLES")
    return config.timeout_cycles if not value else int(value, 0)


def _effective_poll_cycles(config):
    value = os.getenv("MATRIX_NN_TFLM_POLL_CYCLES")
    return config.poll_cycles if not value else int(value, 0)


def _effective_allocate_poll_cycles(config):
    value = os.getenv("MATRIX_NN_TFLM_ALLOC_POLL_CYCLES")
    return config.allocate_poll_cycles if not value else int(value, 0)


def _effective_progress_log_cycles(config):
    value = os.getenv("MATRIX_NN_TFLM_PROGRESS_LOG_CYCLES")
    return config.progress_log_cycles if not value else int(value, 0)


def _effective_progress_log_seconds(config):
    value = os.getenv("MATRIX_NN_TFLM_PROGRESS_LOG_SECONDS")
    return config.progress_log_seconds if not value else float(value)


def _effective_progress_poll_cycles(config):
    value = os.getenv("MATRIX_NN_TFLM_PROGRESS_POLL_CYCLES")
    return config.progress_poll_cycles if not value else int(value, 0)


def _env_bool(name, default):
    value = os.getenv(name)
    if value is None:
        return default
    return value.strip().lower() not in ("0", "false", "no", "off")


def _env_optional_limit(name, default):
    value = os.getenv(name)
    if value is None or value.strip() == "":
        return default
    text = value.strip().lower()
    if text in ("none", "no_limit", "nolimit", "off", "disable", "disabled"):
        return None
    parsed = int(text, 0)
    return None if parsed < 0 else parsed


def _effective_golden_compare_every_tiles(config):
    value = os.getenv("MATRIX_NN_TFLM_GOLDEN_COMPARE_EVERY_TILES")
    if value is None or value.strip() == "":
        parsed = int(config.golden_compare_every_tiles)
    else:
        text = value.strip().lower()
        if text in ("layer", "layer_only", "per_layer"):
            parsed = 0
        else:
            parsed = int(text, 0)
    if parsed < 0:
        raise ValueError(
            "MATRIX_NN_TFLM_GOLDEN_COMPARE_EVERY_TILES must be >= 0; "
            "use 0 or 'layer' for layer-only raw-tile compare"
        )
    return parsed


def _product(shape):
    out = 1
    for dim in shape:
        out *= int(dim)
    return out


def _signed32(value):
    value = int(value) & 0xFFFFFFFF
    return value - 0x100000000 if value & 0x80000000 else value


async def _read_symbol_u32(fixture, symbol):
    return int((await fixture.read_word(symbol)).view(np.uint32)[0])


async def _write_symbol_u32(fixture, symbol, value):
    await fixture.write_word(symbol, int(value) & 0xFFFFFFFF)


async def _read_status_message(fixture):
    raw = bytes(await fixture.read("inference_status_message", 64))
    return raw.split(b"\x00", 1)[0].decode(errors="replace")


async def _read_allocate_debug(fixture):
    fields = (
        "matrix_nn_tflm_allocate_phase",
        "matrix_nn_tflm_main_stage",
        "matrix_nn_tflm_main_heartbeat",
        "matrix_nn_tflm_prepare_counter",
        "matrix_nn_tflm_prepare_op_type",
        "matrix_nn_tflm_prepare_phase",
        "matrix_nn_tflm_prepare_result",
        "matrix_nn_tflm_eval_op_type",
        "matrix_nn_tflm_eval_phase",
        "matrix_nn_tflm_eval_matrix_op_index",
        "matrix_nn_tflm_eval_tile_m",
        "matrix_nn_tflm_eval_tile_n",
        "matrix_nn_tflm_eval_k_block",
        "matrix_nn_tflm_eval_progress_counter",
        "matrix_nn_tflm_matrix_op_counter",
        "matrix_nn_tflm_completed_output_tiles",
        "matrix_nn_tflm_retired_smopa",
        "matrix_nn_tflm_request_seq",
        "matrix_nn_tflm_ack_seq",
    )
    return {field: await _read_symbol_u32(fixture, field) for field in fields}


def _name(names, value):
    return names.get(int(value), f"UNKNOWN_{int(value)}")


def _status_text(status):
    return f"{_name(STATUS_NAMES, status)}(0x{int(status):08x})"


def _status_name(status):
    return _name(STATUS_NAMES, status)


def _compact_index(value):
    if value is None:
        return "-"
    value = int(value)
    return "-" if value == NO_LIMIT else str(value)


def _sanitize_log_text(text):
    return str(text).replace("\n", " ").replace("\r", " ")


def _format_allocate_debug(debug):
    return (
        "stage={matrix_nn_tflm_main_stage}("
        f"{_name(MAIN_STAGE_NAMES, debug['matrix_nn_tflm_main_stage'])}), "
        "heartbeat={matrix_nn_tflm_main_heartbeat}, "
        "allocate_phase={matrix_nn_tflm_allocate_phase}("
        f"{_name(ALLOC_PHASE_NAMES, debug['matrix_nn_tflm_allocate_phase'])}), "
        "prepare_counter={matrix_nn_tflm_prepare_counter}, "
        "prepare_op_type={matrix_nn_tflm_prepare_op_type}("
        f"{_name(OP_NAMES, debug['matrix_nn_tflm_prepare_op_type'])}), "
        "prepare_phase={matrix_nn_tflm_prepare_phase}("
        f"{_name(PREPARE_PHASE_NAMES, debug['matrix_nn_tflm_prepare_phase'])}), "
        "prepare_result={matrix_nn_tflm_prepare_result}, "
        "eval_op={matrix_nn_tflm_eval_op_type}("
        f"{_name(OP_NAMES, debug['matrix_nn_tflm_eval_op_type'])}), "
        "eval_phase={matrix_nn_tflm_eval_phase}("
        f"{_name(EVAL_PHASE_NAMES, debug['matrix_nn_tflm_eval_phase'])}), "
        "eval_matrix_op={matrix_nn_tflm_eval_matrix_op_index}, "
        "eval_tile=({matrix_nn_tflm_eval_tile_m},"
        "{matrix_nn_tflm_eval_tile_n},{matrix_nn_tflm_eval_k_block}), "
        "eval_progress={matrix_nn_tflm_eval_progress_counter}, "
        "matrix_ops={matrix_nn_tflm_matrix_op_counter}, "
        "output_tiles={matrix_nn_tflm_completed_output_tiles}, "
        "smopa={matrix_nn_tflm_retired_smopa}, "
        "req/ack={matrix_nn_tflm_request_seq}/{matrix_nn_tflm_ack_seq}"
    ).format(**debug)


def _progress_key(debug):
    return tuple(
        debug[field]
        for field in (
            "matrix_nn_tflm_main_stage",
            "matrix_nn_tflm_main_heartbeat",
            "matrix_nn_tflm_allocate_phase",
            "matrix_nn_tflm_prepare_counter",
            "matrix_nn_tflm_prepare_op_type",
            "matrix_nn_tflm_prepare_phase",
            "matrix_nn_tflm_eval_op_type",
            "matrix_nn_tflm_eval_phase",
            "matrix_nn_tflm_eval_matrix_op_index",
            "matrix_nn_tflm_eval_tile_m",
            "matrix_nn_tflm_eval_tile_n",
            "matrix_nn_tflm_eval_k_block",
            "matrix_nn_tflm_eval_progress_counter",
            "matrix_nn_tflm_matrix_op_counter",
            "matrix_nn_tflm_completed_output_tiles",
            "matrix_nn_tflm_retired_smopa",
            "matrix_nn_tflm_request_seq",
            "matrix_nn_tflm_ack_seq",
        )
    )


def _progress_change_text(debug, last_key, last_change_cycles, cycles):
    key = _progress_key(debug)
    if last_key is None:
        return key, cycles, "initial ABI snapshot"
    if key != last_key:
        return key, cycles, "ABI progress changed"
    return key, last_change_cycles, (
        f"no ABI progress for {cycles - last_change_cycles} cycles"
    )


def _format_request_summary(req):
    return (
        f"seq={req['seq']} kind={_name(REQ_NAMES, req['kind'])} "
        f"op={_name(OP_NAMES, req['op_type'])} matrix_op={req['matrix_op_index']} "
        f"tile=({req['tile_m']},{req['tile_n']},k={req['k_block']}/{req['k_blocks']}) "
        f"M/N/K={req['m']}/{req['n']}/{req['k']} "
        f"valid={req['m_valid']}/{req['n_valid']}/{req['k_valid']}"
    )


def _format_request_addrs(req):
    return (
        f"input=0x{req['input_addr']:08x} filter=0x{req['filter_addr']:08x} "
        f"bias=0x{req['bias_addr']:08x} output=0x{req['output_addr']:08x} "
        f"raw=0x{req['raw_addr']:08x}"
    )


def _format_request_params(req):
    return (
        f"in_shape={req['input_h']}x{req['input_w']}x{req['input_c']} "
        f"out_shape={req['output_h']}x{req['output_w']}x{req['output_c']} "
        f"filter={req['filter_h']}x{req['filter_w']} "
        f"stride={req['stride_h']}x{req['stride_w']} "
        f"dilation={req['dilation_h']}x{req['dilation_w']} "
        f"pad={req['pad_h']}x{req['pad_w']} "
        f"offsets={req['input_offset']}/{req['weights_offset']}/{req['output_offset']} "
        f"act=[{req['activation_min']},{req['activation_max']}]"
    )


def _format_int_row(values):
    flat = np.asarray(values).reshape(-1)
    return "[" + ", ".join(str(int(value)) for value in flat) + "]"


def _format_i8_values(values):
    return _format_int_row(np.asarray(values, dtype=np.int8).reshape(-1))


def _checksum_s32(values):
    raw_u32 = np.asarray(values, dtype=np.int32).reshape(-1).view(np.uint32)
    return int(np.bitwise_xor.reduce(raw_u32, initial=np.uint32(0)))


class ProgressMonitor:
    def __init__(
        self,
        dut,
        fixture,
        heartbeat_seconds,
        heartbeat_cycles,
        progress_poll_cycles,
        log_host_events,
        log_matrix_instr_events,
    ):
        self.dut = dut
        self.fixture = fixture
        self.heartbeat_seconds = heartbeat_seconds
        self.heartbeat_cycles = heartbeat_cycles
        self.progress_poll_cycles = progress_poll_cycles
        self.log_host_events = log_host_events
        self.log_matrix_instr_events = log_matrix_instr_events
        self.start_time = time.monotonic()
        self.last_heartbeat_time = self.start_time
        self.last_heartbeat_cycles = 0
        self.cycles = 0
        self.last_key = None
        self.last_change_cycles = 0

    def advance(self, cycles):
        self.cycles += int(cycles)
        return self.cycles

    def step_limit(self, requested, remaining):
        return min(int(requested), int(remaining))

    def _prefix(self):
        return f"real={time.monotonic() - self.start_time:.1f}s cyc={self.cycles}"

    def event(self, name, detail):
        suffix = f" {_sanitize_log_text(detail)}" if detail else ""
        self.dut._log.info("NNMON EVENT %s %s%s", name, self._prefix(), suffix)

    def host_event(self, name, detail):
        if self.log_host_events:
            self.event(name, detail)

    def matrix_instr_event(self, name, detail):
        if self.log_matrix_instr_events:
            self.event(name, detail)

    def _verdict(self, debug, change):
        if int(debug["matrix_nn_tflm_request_seq"]) != int(debug["matrix_nn_tflm_ack_seq"]):
            return "WAIT_COCOTB"
        if change != "no_change":
            return "RUNNING"
        stalled_cycles = self.cycles - self.last_change_cycles
        if stalled_cycles >= max(self.heartbeat_cycles * 4, 1_000_000):
            return "MAYBE_STUCK"
        return "SLOW"

    def _record_progress(self, debug):
        key = _progress_key(debug)
        if self.last_key is None:
            self.last_key = key
            self.last_change_cycles = self.cycles
            return "initial"
        if key != self.last_key:
            self.last_key = key
            self.last_change_cycles = self.cycles
            return "changed"
        return "no_change"

    async def heartbeat(self, tb_state, force=False):
        now = time.monotonic()
        due_by_time = (
            self.heartbeat_seconds > 0
            and now - self.last_heartbeat_time >= self.heartbeat_seconds
        )
        due_by_cycles = (
            self.heartbeat_cycles > 0
            and self.cycles - self.last_heartbeat_cycles >= self.heartbeat_cycles
        )
        monitor_sample_due = (
            self.progress_poll_cycles <= 0
            or self.cycles - self.last_heartbeat_cycles >= self.progress_poll_cycles
        )
        if not force and not due_by_time and not due_by_cycles:
            return
        if not force and not due_by_time and not monitor_sample_due:
            return

        status = await _read_symbol_u32(self.fixture, "matrix_nn_tflm_status")
        message = await _read_status_message(self.fixture)
        debug = await _read_allocate_debug(self.fixture)
        change = self._record_progress(debug)
        verdict = self._verdict(debug, change)
        halted = int(self.dut.io_halted.value)
        self.last_heartbeat_time = now
        self.last_heartbeat_cycles = self.cycles
        no_change = max(0, self.cycles - self.last_change_cycles)
        progress_text = (
            f"progress={change}"
            if change != "no_change"
            else f"no_change={no_change}cyc"
        )
        self.dut._log.info(
            "NNMON HB %s tb=%s verdict=%s %s | dut=%s halt=%d msg=\"%s\" | "
            "score=%s hb=%d | tflm alloc=%s prep=%d:%s:%s r=%d | "
            "matrix=%s:%s mop=%s tile=%d,%d,k%d prog=%d | "
            "cnt ops=%d tiles=%d smopa=%d req/ack=%d/%d",
            self._prefix(),
            tb_state,
            verdict,
            progress_text,
            _status_name(status),
            halted,
            _sanitize_log_text(message),
            _name(MAIN_STAGE_NAMES, debug["matrix_nn_tflm_main_stage"]),
            debug["matrix_nn_tflm_main_heartbeat"],
            _name(ALLOC_PHASE_NAMES, debug["matrix_nn_tflm_allocate_phase"]),
            debug["matrix_nn_tflm_prepare_counter"],
            _name(OP_NAMES, debug["matrix_nn_tflm_prepare_op_type"]),
            _name(PREPARE_PHASE_NAMES, debug["matrix_nn_tflm_prepare_phase"]),
            debug["matrix_nn_tflm_prepare_result"],
            _name(OP_NAMES, debug["matrix_nn_tflm_eval_op_type"]),
            _name(EVAL_PHASE_NAMES, debug["matrix_nn_tflm_eval_phase"]),
            _compact_index(debug["matrix_nn_tflm_eval_matrix_op_index"]),
            debug["matrix_nn_tflm_eval_tile_m"],
            debug["matrix_nn_tflm_eval_tile_n"],
            debug["matrix_nn_tflm_eval_k_block"],
            debug["matrix_nn_tflm_eval_progress_counter"],
            debug["matrix_nn_tflm_matrix_op_counter"],
            debug["matrix_nn_tflm_completed_output_tiles"],
            debug["matrix_nn_tflm_retired_smopa"],
            debug["matrix_nn_tflm_request_seq"],
            debug["matrix_nn_tflm_ack_seq"],
        )


async def _read_request(fixture):
    addr = fixture.symbols["matrix_nn_tflm_request"]
    data = await fixture.core_mini_axi.read(addr, len(REQUEST_FIELDS) * 4)
    words = np.asarray(data, dtype=np.uint8).view(np.uint32)
    req = {field: int(words[idx]) for idx, field in enumerate(REQUEST_FIELDS)}
    for field in (
        "input_offset",
        "weights_offset",
        "output_offset",
        "activation_min",
        "activation_max",
    ):
        req[field] = _signed32(req[field])
    return req


async def _read_tensor(fixture, addr, shape):
    data = await fixture.core_mini_axi.read(int(addr), _product(shape))
    return np.asarray(data, dtype=np.uint8).view(np.int8).reshape(shape).copy()


async def _write_raw_tile(fixture, addr, raw):
    payload = np.asarray(raw, dtype=np.int32).reshape(-1).view(np.uint8)
    await fixture.core_mini_axi.write(int(addr), payload)


def _initial_input(manifest, seed):
    input_id = manifest.inputs[0]
    shape = manifest.tensors[input_id].shape
    rng = np.random.default_rng(seed)
    return rng.integers(-128, 128, size=shape, dtype=np.int16).astype(np.int8)


def _tile_from_request(layer, req):
    if layer.op == "DEPTHWISE_CONV_2D":
        return TileCommand(
            layer.layer_id,
            req["tile_m"],
            req["tile_n"],
            req["k_block"],
            depthwise_channel=req["tile_n"],
        )
    return TileCommand(layer.layer_id, req["tile_m"], req["tile_n"], req["k_block"])


class MatrixNNTflmHostService:
    def __init__(
        self,
        dut,
        fixture,
        manifest,
        layers,
        monitor,
        golden,
        log_golden_raw_pass=False,
        log_golden_raw_values=False,
        backdoor_verify_writes=True,
        golden_compare_every_tiles=1,
    ):
        self.dut = dut
        self.fixture = fixture
        self.handles = None
        self.manifest = manifest
        self.layers = layers
        self.matrix_layers = matrix_layers(layers)
        self.monitor = monitor
        self.golden = golden
        self.log_golden_raw_pass = bool(log_golden_raw_pass)
        self.log_golden_raw_values = bool(log_golden_raw_values)
        self.backdoor_verify_writes = bool(backdoor_verify_writes)
        self.golden_compare_every_tiles = int(golden_compare_every_tiles)
        self.output_info_by_matrix_op = {}
        self.active_matrix_op_index = None
        self.layer_tensor_cache = {}
        self.layer_packed_cache = {}
        self.pending_raw_compares = []

    def matrix_handles(self):
        if self.handles is None:
            self.monitor.host_event(
                "TB_MATRIX_HANDLE_RESOLVE_BEGIN",
                "action=locate MatrixCore ZRF/PRF/MSRF/ZA backdoor handles",
            )
            self.handles = find_matrix_handles(self.dut)
            self.monitor.host_event("TB_MATRIX_HANDLE_RESOLVE_DONE", "result=ok")
        return self.handles

    def _switch_active_layer(self, matrix_op_index):
        matrix_op_index = int(matrix_op_index)
        if self.active_matrix_op_index == matrix_op_index:
            return
        if self.active_matrix_op_index is not None:
            self.monitor.host_event(
                "TB_LAYER_CACHE_EVICT",
                f"matrix_op={self.active_matrix_op_index} "
                f"tensors={len(self.layer_tensor_cache)} "
                f"packed={len(self.layer_packed_cache)}",
            )
        self.active_matrix_op_index = matrix_op_index
        self.layer_tensor_cache = {}
        self.layer_packed_cache = {}

    async def cached_layer_tensor(self, matrix_op_index, role, addr, shape):
        self._switch_active_layer(matrix_op_index)
        key = (int(matrix_op_index), str(role), int(addr), tuple(int(x) for x in shape))
        if key not in self.layer_tensor_cache:
            tensor = await _read_tensor(self.fixture, addr, shape)
            self.layer_tensor_cache[key] = tensor
            self.monitor.host_event(
                "TB_TENSOR_CACHE_LOAD",
                f"matrix_op={matrix_op_index} role={role} "
                f"addr=0x{int(addr):08x} shape={list(shape)} bytes={tensor.size}",
            )
        return self.layer_tensor_cache[key]

    @staticmethod
    def _packed_key(tile):
        return (int(tile.tile_m), int(tile.tile_n), int(tile.k_block))

    async def ensure_layer_prepacked(self, req):
        matrix_op_index = int(req["matrix_op_index"])
        self._switch_active_layer(matrix_op_index)
        if self.layer_packed_cache:
            return

        layer = self.matrix_layers[matrix_op_index]
        total = layer.m_tiles * layer.n_tiles * layer.k_blocks
        self.monitor.host_event(
            "TB_LAYER_PREPACK_BEGIN",
            f"matrix_op={matrix_op_index} layer_id={layer.layer_id} op={layer.op} "
            f"tiles={layer.m_tiles}x{layer.n_tiles} k_blocks={layer.k_blocks} "
            f"packed_records={total}",
        )
        input_tensor = await self.cached_layer_tensor(
            matrix_op_index, "input", req["input_addr"], layer.input_shape
        )
        weight_tensor = await self.cached_layer_tensor(
            matrix_op_index, "weight", req["filter_addr"], layer.weight_shape
        )
        input_zp = -int(req["input_offset"])
        start = time.monotonic()
        packed = {}
        for tile in iter_tiles(layer):
            packed[self._packed_key(tile)] = pack_smopa_inputs(
                layer, tile, input_tensor, weight_tensor, input_zp
            )
        self.layer_packed_cache = packed
        self.monitor.host_event(
            "TB_LAYER_PREPACK_DONE",
            f"matrix_op={matrix_op_index} layer_id={layer.layer_id} "
            f"records={len(packed)} elapsed={time.monotonic() - start:.3f}s",
        )

    async def service_preload(self, req):
        layer = self.matrix_layers[req["matrix_op_index"]]
        tile = _tile_from_request(layer, req)
        self.output_info_by_matrix_op.setdefault(
            req["matrix_op_index"],
            (req["output_addr"], layer.output_shape, layer.layer_id, layer.op),
        )
        self.monitor.host_event(
            "TB_PRELOAD_BEGIN",
            f"{_format_request_summary(req)}; action=lookup_prepacked_write_regs",
        )
        if req["k_block"] == 0:
            self.monitor.matrix_instr_event(
                "MATRIX_ZERO_TILE_CONTEXT",
                "instr=ZERO_TILES word=0x7600002b source=SCore_custom_kernel "
                f"op={layer.op} output_tile=({tile.tile_m},{tile.tile_n})",
            )
        handles = self.matrix_handles()

        await self.ensure_layer_prepacked(req)
        packed = self.layer_packed_cache[self._packed_key(tile)]
        sentinel = (
            ((layer.layer_id & 0xFF) << 24)
            ^ ((tile.tile_m & 0xFF) << 16)
            ^ ((tile.tile_n & 0xFF) << 8)
            ^ (tile.k_block & 0xFF)
        )
        write_mobile_smopa_operands(
            handles, packed, sentinel, verify=self.backdoor_verify_writes
        )
        self.monitor.host_event(
            "TB_PRELOAD_DONE",
            "write=Z2,Z3,P5,P7,MSRF[0:15] "
            f"verify={int(self.backdoor_verify_writes)} "
            f"sentinel=0x{sentinel:08x}; {_format_request_addrs(req)}",
        )
        self.monitor.matrix_instr_event(
            "MATRIX_SMOPA_CONTEXT",
            "instr=SMOPA word=0x162f462b source=SCore_custom_kernel "
            f"op={layer.op} tile=({tile.tile_m},{tile.tile_n},k={tile.k_block})",
        )

    @staticmethod
    def _is_layer_last_output_tile(layer, req):
        return (
            int(req["tile_m"]) == layer.m_tiles - 1
            and int(req["tile_n"]) == layer.n_tiles - 1
        )

    def _queue_raw_compare(self, raw, golden_tile, context):
        self.pending_raw_compares.append((raw.copy(), golden_tile, dict(context)))

    def _raw_compare_due(self, layer, req):
        if self.golden_compare_every_tiles == 1:
            return True
        if self._is_layer_last_output_tile(layer, req):
            return True
        return (
            self.golden_compare_every_tiles > 1
            and len(self.pending_raw_compares) >= self.golden_compare_every_tiles
        )

    def flush_pending_raw_compares(self, reason):
        count = len(self.pending_raw_compares)
        if count == 0:
            return
        first = self.pending_raw_compares[0][2]
        last = self.pending_raw_compares[-1][2]
        for raw, golden_tile, context in self.pending_raw_compares:
            compare_raw_tile(raw, golden_tile.raw, context)
        self.pending_raw_compares = []
        self.monitor.host_event(
            "TB_GOLDEN_RAW_COMPARE_DONE",
            f"reason={reason} count={count} "
            f"first=matrix_op{first['matrix_op_index']}:tile"
            f"({first['tile_m']},{first['tile_n']}) "
            f"last=matrix_op{last['matrix_op_index']}:tile"
            f"({last['tile_m']},{last['tile_n']})",
        )

    async def service_dump_raw(self, req):
        layer = self.matrix_layers[req["matrix_op_index"]]
        self.monitor.host_event(
            "TB_DUMP_BEGIN",
            f"{_format_request_summary(req)}; action=read_ZA_write_raw_tile",
        )
        raw = read_za_s32_tile_plane0(self.matrix_handles())
        golden_tile = self.golden.tile_record(
            req["matrix_op_index"], req["tile_m"], req["tile_n"]
        )
        observed_checksum = _checksum_s32(raw)
        expected_checksum = _checksum_s32(golden_tile.raw)
        context = {
            "matrix_op_index": req["matrix_op_index"],
            "layer_id": layer.layer_id,
            "op_type": req["op_type"],
            "op_name": layer.op,
            "tile_m": req["tile_m"],
            "tile_n": req["tile_n"],
        }
        self._queue_raw_compare(raw, golden_tile, context)
        if self._raw_compare_due(layer, req):
            reason = (
                "layer_end"
                if self._is_layer_last_output_tile(layer, req)
                else f"every_{self.golden_compare_every_tiles}_tiles"
            )
            self.flush_pending_raw_compares(reason)
        if self.log_golden_raw_pass or self.log_golden_raw_values:
            self.monitor.event(
                "TB_GOLDEN_RAW_TILE_OBSERVED",
                f"matrix_op={req['matrix_op_index']} layer_id={layer.layer_id} "
                f"op={layer.op} tile=({req['tile_m']},{req['tile_n']}) "
                f"shape=16x16 dtype=int32 "
                f"observed_checksum=0x{observed_checksum:08x} "
                f"expected_checksum=0x{expected_checksum:08x} "
                f"observed_min={int(raw.min())} observed_max={int(raw.max())} "
                f"expected_min={int(golden_tile.raw.min())} "
                f"expected_max={int(golden_tile.raw.max())}",
            )
        if self.log_golden_raw_values:
            for row in range(16):
                self.monitor.event(
                    "TB_GOLDEN_RAW_TILE_ROW",
                    f"matrix_op={req['matrix_op_index']} layer_id={layer.layer_id} "
                    f"op={layer.op} tile=({req['tile_m']},{req['tile_n']}) "
                    f"row={row:02d} observed={_format_int_row(raw[row])} "
                    f"expected={_format_int_row(golden_tile.raw[row])}",
                )
        await _write_raw_tile(self.fixture, req["raw_addr"], raw)
        self.monitor.host_event(
            "TB_DUMP_DONE",
            f"read=ZA.S[16x16] write=raw_tile[256]int32 "
            f"checksum=0x{observed_checksum:08x} min={int(raw.min())} max={int(raw.max())} "
            f"raw=0x{req['raw_addr']:08x}",
        )

    async def service_request(self, req):
        if req["kind"] == REQ_PRELOAD_OPERANDS:
            await self.service_preload(req)
        elif req["kind"] == REQ_DUMP_RAW_TILE:
            await self.service_dump_raw(req)
        elif req["kind"] != REQ_NONE:
            raise AssertionError(f"unknown matrix_nn_tflm request kind {req['kind']}")
        await _write_symbol_u32(self.fixture, "matrix_nn_tflm_ack_seq", req["seq"])
        self.monitor.host_event(
            "TB_TO_HW_ACK",
            f"ack_seq={req['seq']} service={_name(REQ_NAMES, req['kind'])} result=ok",
        )

    async def compare_layer_outputs(self, matrix_op_count):
        self.flush_pending_raw_compares("before_layer_output_compare")
        for matrix_op_index in range(int(matrix_op_count)):
            if matrix_op_index not in self.output_info_by_matrix_op:
                continue
            addr, shape, layer_id, op_name = self.output_info_by_matrix_op[
                matrix_op_index
            ]
            expected = self.golden.layer_output(matrix_op_index)
            data = await self.fixture.core_mini_axi.read(int(addr), expected.size)
            observed = np.asarray(data, dtype=np.uint8).view(np.int8)
            compare_bytes(
                observed,
                expected,
                {
                    "matrix_op_index": matrix_op_index,
                    "layer_id": layer_id,
                    "op_name": op_name,
                },
            )
            self.monitor.host_event(
                "TB_GOLDEN_LAYER_DONE",
                f"matrix_op={matrix_op_index} layer_id={layer_id} "
                f"op={op_name} shape={list(shape)} bytes={expected.size}",
            )


async def _wait_for_halted_chunked(
    dut, fixture, timeout_cycles, poll_cycles, monitor
):
    cycles = 0
    while int(dut.io_halted.value) != 1:
        step = monitor.step_limit(poll_cycles, timeout_cycles - cycles)
        if step <= 0:
            status = await _read_symbol_u32(fixture, "matrix_nn_tflm_status")
            message = await _read_status_message(fixture)
            debug = await _read_allocate_debug(fixture)
            raise TimeoutError(
                "Matrix TFLM MobileNet did not halt after "
                f"{timeout_cycles} cycles; status=0x{status:08x}, "
                f"message='{message}', {_format_allocate_debug(debug)}"
            )
        await ClockCycles(dut.io_aclk, step)
        cycles += step
        monitor.advance(step)
        await monitor.heartbeat("WAIT_BOOT_STOP")
    return cycles


async def _wait_for_allocate_done_or_halt(
    dut, fixture, timeout_cycles, poll_cycles, monitor
):
    cycles = 0
    while int(dut.io_halted.value) != 1:
        phase = await _read_symbol_u32(fixture, "matrix_nn_tflm_allocate_phase")
        if phase == ALLOC_PHASE_DONE:
            monitor.event(
                "TB_ALLOCATE_DONE",
                f"phase=DONE local_cycles={cycles} total_cycles={monitor.cycles}",
            )
            return cycles
        step = monitor.step_limit(poll_cycles, timeout_cycles - cycles)
        if step <= 0:
            status = await _read_symbol_u32(fixture, "matrix_nn_tflm_status")
            message = await _read_status_message(fixture)
            debug = await _read_allocate_debug(fixture)
            raise TimeoutError(
                "Matrix TFLM MobileNet did not finish AllocateTensors after "
                f"{timeout_cycles} cycles; status=0x{status:08x}, "
                f"message='{message}', {_format_allocate_debug(debug)}"
            )
        await ClockCycles(dut.io_aclk, step)
        cycles += step
        monitor.advance(step)
        await monitor.heartbeat("WAIT_ALLOC")
    return cycles


async def _run_until_halt_or_timeout(
    dut, fixture, host, timeout_cycles, poll_cycles, monitor
):
    cycles = 0
    while int(dut.io_halted.value) != 1:
        seq = await _read_symbol_u32(fixture, "matrix_nn_tflm_request_seq")
        ack = await _read_symbol_u32(fixture, "matrix_nn_tflm_ack_seq")
        if seq != ack:
            req = await _read_request(fixture)
            monitor.host_event(
                "HW_TO_TB_REQ",
                f"{_format_request_summary(req)}; {_format_request_addrs(req)}; "
                f"{_format_request_params(req)}",
            )
            await host.service_request(req)
            continue
        step = monitor.step_limit(poll_cycles, timeout_cycles - cycles)
        if step <= 0:
            status = await _read_symbol_u32(fixture, "matrix_nn_tflm_status")
            message = await _read_status_message(fixture)
            debug = await _read_allocate_debug(fixture)
            raise TimeoutError(
                "Matrix TFLM MobileNet did not halt after "
                f"{timeout_cycles} cycles; status=0x{status:08x}, "
                f"message='{message}', {_format_allocate_debug(debug)}"
            )
        await ClockCycles(dut.io_aclk, step)
        cycles += step
        monitor.advance(step)
        await monitor.heartbeat("WAIT_INVOKE")


async def run_matrix_nn_mobilenet_tflm(dut, config: MatrixNNTflmRunConfig):
    timeout_cycles = _effective_timeout_cycles(config)
    poll_cycles = _effective_poll_cycles(config)
    allocate_poll_cycles = _effective_allocate_poll_cycles(config)
    progress_log_cycles = _effective_progress_log_cycles(config)
    progress_log_seconds = _effective_progress_log_seconds(config)
    progress_poll_cycles = _effective_progress_poll_cycles(config)
    log_host_events = _env_bool("MATRIX_NN_TFLM_LOG_HOST_EVENTS", config.log_host_events)
    log_matrix_instr_events = _env_bool(
        "MATRIX_NN_TFLM_LOG_MATRIX_INSTR_EVENTS", config.log_matrix_instr_events
    )
    log_golden_raw_pass = _env_bool(
        "MATRIX_NN_TFLM_LOG_GOLDEN_RAW_PASS", config.log_golden_raw_pass
    )
    log_golden_raw_values = _env_bool(
        "MATRIX_NN_TFLM_LOG_GOLDEN_RAW_VALUES", config.log_golden_raw_values
    )
    log_golden_raw_pass = log_golden_raw_pass or log_golden_raw_values
    backdoor_verify_writes = _env_bool(
        "MATRIX_NN_TFLM_BACKDOOR_VERIFY_WRITES", config.backdoor_verify_writes
    )
    golden_compare_every_tiles = _effective_golden_compare_every_tiles(config)
    stop_after_matrix_ops = _env_optional_limit(
        "MATRIX_NN_TFLM_STOP_AFTER_MATRIX_OPS", config.stop_after_matrix_ops
    )
    stop_after_output_tiles = _env_optional_limit(
        "MATRIX_NN_TFLM_STOP_AFTER_OUTPUT_TILES", config.stop_after_output_tiles
    )
    fixture = await Fixture.Create(dut, highmem=True)
    monitor = ProgressMonitor(
        dut,
        fixture,
        progress_log_seconds,
        progress_log_cycles,
        progress_poll_cycles,
        log_host_events,
        log_matrix_instr_events,
    )
    monitor.event(
        "TB_INIT",
        f"timeout_cycles={timeout_cycles} service_poll_cycles={poll_cycles} "
        f"allocate_poll_cycles={allocate_poll_cycles} "
        f"heartbeat={progress_log_seconds}s/{progress_log_cycles}cyc "
        f"monitor_poll_cycles={progress_poll_cycles} "
        f"backdoor_verify_writes={int(backdoor_verify_writes)} "
        f"golden_compare_every_tiles={golden_compare_every_tiles} "
        f"log_golden_raw_pass={int(log_golden_raw_pass)} "
        f"log_golden_raw_values={int(log_golden_raw_values)}",
    )
    r = runfiles.Create()
    await fixture.load_elf_and_lookup_symbols(r.Rlocation(MATRIX_NN_TFLM_ELF), SYMBOLS)
    monitor.event("TB_LOAD_ELF_DONE", f"elf={MATRIX_NN_TFLM_ELF} symbols={len(SYMBOLS)}")

    model_path = Path(r.Rlocation(MOBILENET_TFLITE))
    manifest = parse_tflite(model_path)
    layers = build_layer_descs(manifest)
    validate_mobilenet_descriptors(layers)
    monitor.event(
        "TB_PARSE_MODEL_DONE",
        f"model={MOBILENET_TFLITE} tensors={len(manifest.tensors)} "
        f"operators={len(manifest.ops)} matrix_layers={len(matrix_layers(layers))}",
    )

    await _write_symbol_u32(
        fixture,
        "matrix_nn_tflm_stop_before_allocate",
        1 if config.stop_before_allocate else 0,
    )
    await _write_symbol_u32(
        fixture,
        "matrix_nn_tflm_stop_after_allocate",
        1 if config.stop_after_allocate else 0,
    )
    await _write_symbol_u32(
        fixture,
        "matrix_nn_tflm_stop_after_matrix_ops",
        NO_LIMIT if stop_after_matrix_ops is None else stop_after_matrix_ops,
    )
    await _write_symbol_u32(
        fixture,
        "matrix_nn_tflm_stop_after_output_tiles",
        NO_LIMIT if stop_after_output_tiles is None else stop_after_output_tiles,
    )
    monitor.event(
        "TB_WRITE_CONFIG_DONE",
        f"stop_before_allocate={int(config.stop_before_allocate)} "
        f"stop_after_allocate={int(config.stop_after_allocate)} "
        f"stop_after_matrix_ops={_compact_index(stop_after_matrix_ops)} "
        f"stop_after_output_tiles={_compact_index(stop_after_output_tiles)}",
    )

    input_tensor = _initial_input(manifest, config.seed)
    await fixture.write("inference_input", input_tensor.reshape(-1).view(np.uint8))
    monitor.event(
        "TB_INPUT_READY",
        f"seed={config.seed} input_shape={list(input_tensor.shape)} "
        f"bytes={input_tensor.size}",
    )

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    monitor.event("TB_START_SCORE", f"entry=0x{int(fixture.entry_point):08x}")
    await monitor.heartbeat("AFTER_START", force=True)
    if config.stop_before_allocate or config.stop_after_allocate:
        cycles = await _wait_for_halted_chunked(
            dut, fixture, timeout_cycles, poll_cycles, monitor
        )
        monitor.event("TB_BOOT_STOP", f"local_cycles={cycles} total_cycles={monitor.cycles}")
        status = await _read_symbol_u32(fixture, "matrix_nn_tflm_status")
        expected = STATUS_READY_ALLOCATE if config.stop_before_allocate else STATUS_ALLOCATED
        assert status == expected, f"expected boot stop 0x{expected:08x}, got 0x{status:08x}"
        return

    allocate_cycles = await _wait_for_allocate_done_or_halt(
        dut, fixture, timeout_cycles, allocate_poll_cycles, monitor
    )
    timeout_cycles = max(0, timeout_cycles - allocate_cycles)
    golden = build_golden_trace(
        input_tensor,
        MatrixNNTflmGoldenConfig(
            stop_after_matrix_ops=stop_after_matrix_ops,
            stop_after_output_tiles=stop_after_output_tiles,
        ),
        r,
    )
    monitor.event(
        "TB_GOLDEN_READY",
        f"tiles={len(golden.tiles)} layers={len(golden.layers)} "
        f"tile={golden.tile_m}x{golden.tile_n} k_lanes={golden.k_lanes}",
    )
    host = MatrixNNTflmHostService(
        dut,
        fixture,
        manifest,
        layers,
        monitor,
        golden,
        log_golden_raw_pass=log_golden_raw_pass,
        log_golden_raw_values=log_golden_raw_values,
        backdoor_verify_writes=backdoor_verify_writes,
        golden_compare_every_tiles=golden_compare_every_tiles,
    )
    monitor.event("TB_WAIT_INVOKE_BEGIN", f"remaining_timeout_cycles={timeout_cycles}")
    await _run_until_halt_or_timeout(
        dut, fixture, host, timeout_cycles, poll_cycles, monitor
    )

    status = await _read_symbol_u32(fixture, "matrix_nn_tflm_status")
    message = await _read_status_message(fixture)
    monitor.event("DUT_HALTED", f"status={_status_text(status)} message='{message}'")
    if status in (STATUS_LIMIT_STOP, STATUS_DONE):
        host.flush_pending_raw_compares("dut_halted")
    if stop_after_matrix_ops is not None or stop_after_output_tiles is not None:
        assert status == STATUS_LIMIT_STOP, f"expected limit stop, got 0x{status:08x}"
        if stop_after_matrix_ops is not None:
            await host.compare_layer_outputs(stop_after_matrix_ops)
        return
    assert status == STATUS_DONE, f"expected done, got 0x{status:08x}"
    inference_status = int((await fixture.read_word("inference_status")).view(np.int32)[0])
    assert inference_status == 0
    final_output = (await fixture.read("inference_output", 5)).view(np.int8)
    expected_final = golden.final_output()
    compare_bytes(final_output, expected_final, {"op_name": "FINAL_OUTPUT"})
    monitor.event(
        "TB_GOLDEN_FINAL_DONE",
        f"bytes={expected_final.size} dtype=int8 "
        f"observed={_format_i8_values(final_output)} "
        f"expected={_format_i8_values(expected_final)}",
    )
    monitor.event("TB_DONE", f"inference_status={inference_status}")
