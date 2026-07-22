"""Minimal TFLite FlatBuffer reader for the TFLM-driven MobileNet matrix test.

The cocotb environment only needs a small subset of the TFLite schema:
tensors, buffers, operator list, quantization parameters, and options for the
ops present in mobilenet_v1_0.25_224_int8_dummy.tflite. Keeping this parser
local avoids a dependency on generated tflite Python bindings.
"""

import struct
from dataclasses import dataclass

import numpy as np


TENSOR_TYPES = {
    0: ("FLOAT32", np.float32),
    1: ("FLOAT16", np.float16),
    2: ("INT32", np.int32),
    3: ("UINT8", np.uint8),
    4: ("INT64", np.int64),
    6: ("BOOL", np.bool_),
    7: ("INT16", np.int16),
    9: ("INT8", np.int8),
    15: ("UINT32", np.uint32),
    16: ("UINT16", np.uint16),
}

BUILTIN_OPS = {
    3: "CONV_2D",
    4: "DEPTHWISE_CONV_2D",
    22: "RESHAPE",
    25: "SOFTMAX",
    34: "PAD",
    40: "MEAN",
    45: "STRIDED_SLICE",
    77: "SHAPE",
    83: "PACK",
}

PADDING = {
    0: "SAME",
    1: "VALID",
}

ACTIVATION = {
    0: "NONE",
    1: "RELU",
    2: "RELU_N1_TO_1",
    3: "RELU6",
    4: "TANH",
    5: "SIGN_BIT",
}


@dataclass(frozen=True)
class TensorInfo:
    idx: int
    name: str
    shape: tuple[int, ...]
    dtype: str
    np_dtype: object | None
    buffer_index: int
    quant: dict


@dataclass(frozen=True)
class BufferInfo:
    idx: int
    data: bytes


@dataclass(frozen=True)
class OperatorInfo:
    layer_id: int
    op: str
    inputs: tuple[int, ...]
    outputs: tuple[int, ...]
    options: dict


@dataclass(frozen=True)
class ModelManifest:
    tensors: tuple[TensorInfo, ...]
    buffers: tuple[BufferInfo, ...]
    ops: tuple[OperatorInfo, ...]
    inputs: tuple[int, ...]
    outputs: tuple[int, ...]


class FlatBufferReader:
    def __init__(self, data: bytes):
        self.data = data

    def u8(self, off):
        return self.data[off]

    def i32(self, off):
        return struct.unpack_from("<i", self.data, off)[0]

    def u32(self, off):
        return struct.unpack_from("<I", self.data, off)[0]

    def i64(self, off):
        return struct.unpack_from("<q", self.data, off)[0]

    def f32(self, off):
        return struct.unpack_from("<f", self.data, off)[0]

    def root(self):
        return self.u32(0)

    def field(self, table, field_id):
        vtable = table - self.i32(table)
        vtable_size = struct.unpack_from("<H", self.data, vtable)[0]
        field_offset_pos = vtable + 4 + field_id * 2
        if field_offset_pos + 2 > vtable + vtable_size:
            return 0
        rel = struct.unpack_from("<H", self.data, field_offset_pos)[0]
        return table + rel if rel else 0

    def indirect(self, off):
        return off + self.u32(off)

    def string(self, off):
        if not off:
            return ""
        start = self.indirect(off)
        size = self.u32(start)
        return self.data[start + 4 : start + 4 + size].decode("utf-8")

    def vector_start(self, off):
        vec = self.indirect(off)
        return vec + 4

    def vector_len(self, off):
        return self.u32(self.indirect(off)) if off else 0

    def vector_i32(self, off):
        if not off:
            return []
        start = self.vector_start(off)
        return [self.i32(start + i * 4) for i in range(self.vector_len(off))]

    def vector_i64(self, off):
        if not off:
            return []
        start = self.vector_start(off)
        return [self.i64(start + i * 8) for i in range(self.vector_len(off))]

    def vector_f32(self, off):
        if not off:
            return []
        start = self.vector_start(off)
        return [self.f32(start + i * 4) for i in range(self.vector_len(off))]

    def vector_u8_bytes(self, off):
        if not off:
            return b""
        start = self.vector_start(off)
        return bytes(self.data[start : start + self.vector_len(off)])

    def vector_table(self, off, index):
        start = self.vector_start(off)
        return self.indirect(start + index * 4)


def _builtin_code(reader, op_code_table):
    builtin_code_field = reader.field(op_code_table, 3)
    if builtin_code_field:
        return reader.i32(builtin_code_field)
    deprecated_field = reader.field(op_code_table, 0)
    return reader.u8(deprecated_field) if deprecated_field else 0


def parse_options(reader, op_name, opt):
    if op_name == "CONV_2D":
        return {
            "padding": PADDING.get(
                reader.u8(reader.field(opt, 0)) if opt and reader.field(opt, 0) else 0,
                "SAME",
            ),
            "stride_w": reader.i32(reader.field(opt, 1)) if opt and reader.field(opt, 1) else 1,
            "stride_h": reader.i32(reader.field(opt, 2)) if opt and reader.field(opt, 2) else 1,
            "fused_activation": ACTIVATION.get(
                reader.u8(reader.field(opt, 3)) if opt and reader.field(opt, 3) else 0,
                "NONE",
            ),
            "dilation_w": reader.i32(reader.field(opt, 4)) if opt and reader.field(opt, 4) else 1,
            "dilation_h": reader.i32(reader.field(opt, 5)) if opt and reader.field(opt, 5) else 1,
        }
    if op_name == "DEPTHWISE_CONV_2D":
        return {
            "padding": PADDING.get(
                reader.u8(reader.field(opt, 0)) if opt and reader.field(opt, 0) else 0,
                "SAME",
            ),
            "stride_w": reader.i32(reader.field(opt, 1)) if opt and reader.field(opt, 1) else 1,
            "stride_h": reader.i32(reader.field(opt, 2)) if opt and reader.field(opt, 2) else 1,
            "depth_multiplier": reader.i32(reader.field(opt, 3)) if opt and reader.field(opt, 3) else 1,
            "fused_activation": ACTIVATION.get(
                reader.u8(reader.field(opt, 4)) if opt and reader.field(opt, 4) else 0,
                "NONE",
            ),
            "dilation_w": reader.i32(reader.field(opt, 5)) if opt and reader.field(opt, 5) else 1,
            "dilation_h": reader.i32(reader.field(opt, 6)) if opt and reader.field(opt, 6) else 1,
        }
    if op_name == "SOFTMAX":
        return {"beta": reader.f32(reader.field(opt, 0)) if opt and reader.field(opt, 0) else 1.0}
    if op_name == "MEAN":
        return {"keep_dims": bool(reader.u8(reader.field(opt, 0))) if opt and reader.field(opt, 0) else False}
    if op_name == "STRIDED_SLICE":
        return {
            "begin_mask": reader.i32(reader.field(opt, 0)) if opt and reader.field(opt, 0) else 0,
            "end_mask": reader.i32(reader.field(opt, 1)) if opt and reader.field(opt, 1) else 0,
            "ellipsis_mask": reader.i32(reader.field(opt, 2)) if opt and reader.field(opt, 2) else 0,
            "new_axis_mask": reader.i32(reader.field(opt, 3)) if opt and reader.field(opt, 3) else 0,
            "shrink_axis_mask": reader.i32(reader.field(opt, 4)) if opt and reader.field(opt, 4) else 0,
        }
    if op_name == "PACK":
        return {
            "values_count": reader.i32(reader.field(opt, 0)) if opt and reader.field(opt, 0) else 0,
            "axis": reader.i32(reader.field(opt, 1)) if opt and reader.field(opt, 1) else 0,
        }
    if op_name == "RESHAPE":
        new_shape_field = reader.field(opt, 0) if opt else 0
        return {"new_shape": tuple(reader.vector_i32(new_shape_field)) if new_shape_field else ()}
    if op_name == "SHAPE":
        return {"out_type": "INT32"}
    return {}


def parse_tflite(path) -> ModelManifest:
    with open(path, "rb") as f:
        data = f.read()
    reader = FlatBufferReader(data)
    model = reader.root()

    opcode_vec = reader.field(model, 1)
    opcodes = []
    for i in range(reader.vector_len(opcode_vec)):
        op_code_table = reader.vector_table(opcode_vec, i)
        opcodes.append(_builtin_code(reader, op_code_table))

    subgraphs_vec = reader.field(model, 2)
    if reader.vector_len(subgraphs_vec) != 1:
        raise ValueError("MobileNet test expects exactly one TFLite subgraph")
    subgraph = reader.vector_table(subgraphs_vec, 0)

    buffers_vec = reader.field(model, 4)
    buffers = []
    for i in range(reader.vector_len(buffers_vec)):
        buffer_table = reader.vector_table(buffers_vec, i)
        data_field = reader.field(buffer_table, 0)
        buffers.append(BufferInfo(i, reader.vector_u8_bytes(data_field)))

    tensor_vec = reader.field(subgraph, 0)
    tensors = []
    for i in range(reader.vector_len(tensor_vec)):
        tensor = reader.vector_table(tensor_vec, i)
        type_field = reader.field(tensor, 1)
        type_id = reader.u8(type_field) if type_field else 0
        dtype, np_dtype = TENSOR_TYPES.get(type_id, (f"TYPE_{type_id}", None))
        quant = {"scale": [], "zero_point": [], "quantized_dimension": 0}
        quant_field = reader.field(tensor, 4)
        if quant_field:
            quant_table = reader.indirect(quant_field)
            quant = {
                "scale": reader.vector_f32(reader.field(quant_table, 1)),
                "zero_point": reader.vector_i64(reader.field(quant_table, 3)),
                "quantized_dimension": (
                    reader.i32(reader.field(quant_table, 6))
                    if reader.field(quant_table, 6)
                    else 0
                ),
            }
        tensors.append(
            TensorInfo(
                idx=i,
                name=reader.string(reader.field(tensor, 3)),
                shape=tuple(reader.vector_i32(reader.field(tensor, 0))),
                dtype=dtype,
                np_dtype=np_dtype,
                buffer_index=(
                    reader.i32(reader.field(tensor, 2)) if reader.field(tensor, 2) else 0
                ),
                quant=quant,
            )
        )

    op_vec = reader.field(subgraph, 3)
    ops = []
    for i in range(reader.vector_len(op_vec)):
        op = reader.vector_table(op_vec, i)
        opcode_index = reader.i32(reader.field(op, 0)) if reader.field(op, 0) else 0
        builtin_code = opcodes[opcode_index]
        op_name = BUILTIN_OPS.get(builtin_code, f"BUILTIN_{builtin_code}")
        options_field = reader.field(op, 4)
        options_table = reader.indirect(options_field) if options_field else 0
        ops.append(
            OperatorInfo(
                layer_id=i,
                op=op_name,
                inputs=tuple(reader.vector_i32(reader.field(op, 1))),
                outputs=tuple(reader.vector_i32(reader.field(op, 2))),
                options=parse_options(reader, op_name, options_table),
            )
        )

    return ModelManifest(
        tensors=tuple(tensors),
        buffers=tuple(buffers),
        ops=tuple(ops),
        inputs=tuple(reader.vector_i32(reader.field(subgraph, 1))),
        outputs=tuple(reader.vector_i32(reader.field(subgraph, 2))),
    )


def tensor_constant_array(manifest: ModelManifest, tensor_id: int):
    tensor = manifest.tensors[tensor_id]
    if tensor.np_dtype is None:
        return None
    raw = manifest.buffers[tensor.buffer_index].data
    if not raw:
        return None
    array = np.frombuffer(raw, dtype=tensor.np_dtype)
    return np.array(array.reshape(tensor.shape), copy=True)
