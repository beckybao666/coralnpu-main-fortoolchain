"""Golden trace runner and comparators for MobileNet MatrixCore tests."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import struct
import subprocess
import tempfile

import numpy as np


GOLDEN_BINARY = "coralnpu_hw/tests/cocotb/matrix_nn_mobilenet_tflm_golden"
TRACE_MAGIC = 0x4D4E474D
TRACE_VERSION = 1
OP_NAMES = {
    1: "CONV_2D",
    2: "DEPTHWISE_CONV_2D",
}


@dataclass(frozen=True)
class GoldenTile:
    matrix_op_index: int
    layer_id: int
    op_type: int
    tile_m: int
    tile_n: int
    m_valid: int
    n_valid: int
    k: int
    raw: np.ndarray

    @property
    def op_name(self):
        return OP_NAMES.get(self.op_type, f"OP_{self.op_type}")


@dataclass(frozen=True)
class GoldenLayer:
    matrix_op_index: int
    layer_id: int
    op_type: int
    shape: tuple[int, ...]
    output: np.ndarray

    @property
    def op_name(self):
        return OP_NAMES.get(self.op_type, f"OP_{self.op_type}")


class GoldenTrace:
    def __init__(self, tile_m, tile_n, k_lanes, tiles, layers, final_output):
        self.tile_m = int(tile_m)
        self.tile_n = int(tile_n)
        self.k_lanes = int(k_lanes)
        self.tiles = list(tiles)
        self.layers = list(layers)
        self.final = np.asarray(final_output, dtype=np.int8).copy()
        self._tiles_by_key = {
            (tile.matrix_op_index, tile.tile_m, tile.tile_n): tile
            for tile in self.tiles
        }
        self._layers_by_op = {
            layer.matrix_op_index: layer for layer in self.layers
        }

    def raw_tile(self, matrix_op_index, tile_m, tile_n):
        key = (int(matrix_op_index), int(tile_m), int(tile_n))
        if key not in self._tiles_by_key:
            raise KeyError(f"golden raw tile not found for key={key}")
        return self._tiles_by_key[key].raw

    def tile_record(self, matrix_op_index, tile_m, tile_n):
        key = (int(matrix_op_index), int(tile_m), int(tile_n))
        if key not in self._tiles_by_key:
            raise KeyError(f"golden tile record not found for key={key}")
        return self._tiles_by_key[key]

    def layer_output(self, matrix_op_index):
        matrix_op_index = int(matrix_op_index)
        if matrix_op_index not in self._layers_by_op:
            raise KeyError(f"golden layer output not found for matrix_op={matrix_op_index}")
        return self._layers_by_op[matrix_op_index].output

    def layer_record(self, matrix_op_index):
        matrix_op_index = int(matrix_op_index)
        if matrix_op_index not in self._layers_by_op:
            raise KeyError(f"golden layer record not found for matrix_op={matrix_op_index}")
        return self._layers_by_op[matrix_op_index]

    def final_output(self):
        return self.final.copy()


def _read_u32(data, offset):
    return struct.unpack_from("<I", data, offset)[0], offset + 4


def _parse_trace(path):
    data = Path(path).read_bytes()
    offset = 0
    magic, offset = _read_u32(data, offset)
    version, offset = _read_u32(data, offset)
    if magic != TRACE_MAGIC:
        raise ValueError(f"bad golden trace magic 0x{magic:08x}")
    if version != TRACE_VERSION:
        raise ValueError(f"bad golden trace version {version}")
    tile_m, offset = _read_u32(data, offset)
    tile_n, offset = _read_u32(data, offset)
    k_lanes, offset = _read_u32(data, offset)
    tile_count, offset = _read_u32(data, offset)
    layer_count, offset = _read_u32(data, offset)
    final_count, offset = _read_u32(data, offset)
    tiles = []
    for _ in range(tile_count):
        matrix_op_index, offset = _read_u32(data, offset)
        layer_id, offset = _read_u32(data, offset)
        op_type, offset = _read_u32(data, offset)
        rec_tile_m, offset = _read_u32(data, offset)
        rec_tile_n, offset = _read_u32(data, offset)
        m_valid, offset = _read_u32(data, offset)
        n_valid, offset = _read_u32(data, offset)
        k, offset = _read_u32(data, offset)
        raw = np.frombuffer(data, dtype="<i4", count=256, offset=offset).copy()
        offset += 256 * 4
        tiles.append(
            GoldenTile(
                matrix_op_index,
                layer_id,
                op_type,
                rec_tile_m,
                rec_tile_n,
                m_valid,
                n_valid,
                k,
                raw.reshape(16, 16),
            )
        )
    layers = []
    for _ in range(layer_count):
        matrix_op_index, offset = _read_u32(data, offset)
        layer_id, offset = _read_u32(data, offset)
        op_type, offset = _read_u32(data, offset)
        rank, offset = _read_u32(data, offset)
        shape = []
        for _ in range(4):
            dim, offset = _read_u32(data, offset)
            shape.append(dim)
        output_count, offset = _read_u32(data, offset)
        output = np.frombuffer(data, dtype=np.int8, count=output_count, offset=offset).copy()
        offset += output_count
        layers.append(
            GoldenLayer(
                matrix_op_index,
                layer_id,
                op_type,
                tuple(shape[:rank]),
                output,
            )
        )
    final_output = np.frombuffer(data, dtype=np.int8, count=final_count, offset=offset).copy()
    return GoldenTrace(tile_m, tile_n, k_lanes, tiles, layers, final_output)


def build_golden_trace(input_tensor, config, runfiles):
    binary = runfiles.Rlocation(GOLDEN_BINARY)
    if not binary:
        raise FileNotFoundError(f"runfile not found: {GOLDEN_BINARY}")
    if not Path(binary).exists() and Path(binary + ".exe").exists():
        binary = binary + ".exe"
    input_array = np.asarray(input_tensor, dtype=np.int8).reshape(-1)
    with tempfile.TemporaryDirectory(prefix="matrix_nn_tflm_golden_") as tmp:
        tmp_path = Path(tmp)
        input_path = tmp_path / "input.bin"
        trace_path = tmp_path / "trace.bin"
        input_array.tofile(input_path)
        cmd = [
            binary,
            f"--input_bin={input_path}",
            f"--trace_bin={trace_path}",
            "--tile_m=16",
            "--tile_n=16",
            "--k_lanes=4",
        ]
        if config.stop_after_matrix_ops is not None:
            cmd.append(f"--stop_after_matrix_ops={int(config.stop_after_matrix_ops)}")
        if config.stop_after_output_tiles is not None:
            cmd.append(f"--stop_after_output_tiles={int(config.stop_after_output_tiles)}")
        completed = subprocess.run(
            cmd,
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        if completed.returncode != 0:
            raise RuntimeError(
                "golden runner failed "
                f"returncode={completed.returncode}\n"
                f"stdout:\n{completed.stdout}\n"
                f"stderr:\n{completed.stderr}"
            )
        return _parse_trace(trace_path)


def _context_text(context):
    parts = []
    for key in (
        "matrix_op_index",
        "layer_id",
        "op_type",
        "op_name",
        "tile_m",
        "tile_n",
    ):
        if key in context:
            parts.append(f"{key}={context[key]}")
    return " ".join(parts)


def compare_raw_tile(observed, expected, context):
    observed = np.asarray(observed, dtype=np.int32).reshape(16, 16)
    expected = np.asarray(expected, dtype=np.int32).reshape(16, 16)
    if np.array_equal(observed, expected):
        return
    rows, cols = np.where(observed != expected)
    details = []
    for row, col in zip(rows[:16], cols[:16]):
        obs = int(observed[row, col])
        exp = int(expected[row, col])
        details.append(
            f"row={int(row)} col={int(col)} observed={obs} expected={exp} diff={obs - exp}"
        )
    raise AssertionError(
        "golden raw tile mismatch "
        f"{_context_text(context)} mismatch_count={len(rows)}\n"
        + "\n".join(details)
    )


def compare_bytes(observed, expected, context):
    observed = np.asarray(observed, dtype=np.int8).reshape(-1)
    expected = np.asarray(expected, dtype=np.int8).reshape(-1)
    if observed.shape != expected.shape:
        raise AssertionError(
            "golden byte shape mismatch "
            f"{_context_text(context)} observed={observed.shape} expected={expected.shape}"
        )
    if np.array_equal(observed, expected):
        return
    idxs = np.where(observed != expected)[0]
    details = []
    for idx in idxs[:32]:
        obs = int(observed[idx])
        exp = int(expected[idx])
        details.append(
            f"byte_index={int(idx)} observed={obs} expected={exp} diff={obs - exp}"
        )
    raise AssertionError(
        "golden byte output mismatch "
        f"{_context_text(context)} mismatch_count={len(idxs)}\n"
        + "\n".join(details)
    )
