"""Layer descriptors and tiling for the TFLM-driven MobileNet MatrixCore flow."""

import math
from dataclasses import dataclass


@dataclass(frozen=True)
class LayerDesc:
    layer_id: int
    op: str
    kind: str
    inputs: tuple[int, ...]
    outputs: tuple[int, ...]
    input_shape: tuple[int, ...]
    output_shape: tuple[int, ...]
    weight_shape: tuple[int, ...] | None
    bias_shape: tuple[int, ...] | None
    options: dict
    m: int = 0
    n: int = 0
    k: int = 0
    m_tiles: int = 0
    n_tiles: int = 0
    k_blocks: int = 0


@dataclass(frozen=True)
class TileCommand:
    layer_id: int
    tile_m: int
    tile_n: int
    k_block: int
    depthwise_channel: int | None = None


def _tensor_shape(manifest, tensor_id):
    if tensor_id < 0:
        return ()
    return manifest.tensors[tensor_id].shape


def layer_kind(op, manifest):
    if op.op == "CONV_2D":
        weight_shape = _tensor_shape(manifest, op.inputs[1])
        if len(weight_shape) == 4 and weight_shape[1] == 1 and weight_shape[2] == 1:
            return "Classifier 1x1 Conv2D" if op.layer_id == 32 else "Pointwise Conv2D"
        return "Standard Conv2D"
    if op.op == "DEPTHWISE_CONV_2D":
        return "DepthwiseConv2D"
    return op.op


def build_layer_descs(manifest):
    descs = []
    for op in manifest.ops:
        output_shape = _tensor_shape(manifest, op.outputs[0]) if op.outputs else ()
        input_shape = _tensor_shape(manifest, op.inputs[0]) if op.inputs else ()
        kind = layer_kind(op, manifest)

        if op.op in ("CONV_2D", "DEPTHWISE_CONV_2D"):
            weight_shape = _tensor_shape(manifest, op.inputs[1])
            if len(output_shape) != 4:
                raise ValueError(f"matrix layer {op.layer_id} output shape must be NHWC")
            m = output_shape[1] * output_shape[2]
            n = output_shape[3]
            if op.op == "CONV_2D":
                k = (
                    input_shape[3]
                    if weight_shape[1] == 1 and weight_shape[2] == 1
                    else weight_shape[1] * weight_shape[2] * input_shape[3]
                )
                n_tiles = math.ceil(n / 16)
            else:
                k = weight_shape[1] * weight_shape[2]
                n_tiles = n
            bias_shape = (
                _tensor_shape(manifest, op.inputs[2])
                if len(op.inputs) > 2 and op.inputs[2] >= 0
                else None
            )
            descs.append(
                LayerDesc(
                    layer_id=op.layer_id,
                    op=op.op,
                    kind=kind,
                    inputs=op.inputs,
                    outputs=op.outputs,
                    input_shape=input_shape,
                    output_shape=output_shape,
                    weight_shape=weight_shape,
                    bias_shape=bias_shape,
                    options=op.options,
                    m=m,
                    n=n,
                    k=k,
                    m_tiles=math.ceil(m / 16),
                    n_tiles=n_tiles,
                    k_blocks=math.ceil(k / 4),
                )
            )
            continue

        descs.append(
            LayerDesc(
                layer_id=op.layer_id,
                op=op.op,
                kind=kind,
                inputs=op.inputs,
                outputs=op.outputs,
                input_shape=input_shape,
                output_shape=output_shape,
                weight_shape=None,
                bias_shape=None,
                options=op.options,
            )
        )
    return tuple(descs)


def iter_tiles(layer: LayerDesc):
    if layer.op == "DEPTHWISE_CONV_2D":
        for tile_m in range(layer.m_tiles):
            for channel in range(layer.n):
                for k_block in range(layer.k_blocks):
                    yield TileCommand(
                        layer.layer_id,
                        tile_m,
                        channel,
                        k_block,
                        depthwise_channel=channel,
                    )
        return

    for tile_m in range(layer.m_tiles):
        for tile_n in range(layer.n_tiles):
            for k_block in range(layer.k_blocks):
                yield TileCommand(layer.layer_id, tile_m, tile_n, k_block)


def output_tile_key(tile: TileCommand):
    return (tile.tile_m, tile.tile_n)


def matrix_layers(layers):
    return [layer for layer in layers if layer.op in ("CONV_2D", "DEPTHWISE_CONV_2D")]


def total_smopa_count(layers):
    return sum(layer.m_tiles * layer.n_tiles * layer.k_blocks for layer in matrix_layers(layers))


def compute_padding(input_size, filter_size, stride, dilation, padding):
    effective_filter = (filter_size - 1) * dilation + 1
    if padding == "VALID":
        out_size = (input_size - effective_filter + stride) // stride
        return max(out_size, 0), 0
    out_size = math.ceil(input_size / stride)
    total_padding = max((out_size - 1) * stride + effective_filter - input_size, 0)
    before = total_padding // 2
    return out_size, before


def validate_mobilenet_descriptors(layers):
    if len(layers) != 38:
        raise AssertionError(f"MobileNet layer count {len(layers)} != 38")
    matrix_count = len(matrix_layers(layers))
    if matrix_count != 28:
        raise AssertionError(f"MobileNet matrix layer count {matrix_count} != 28")
    smopa = total_smopa_count(layers)
    if smopa != 134192:
        raise AssertionError(f"MobileNet SMOPA count {smopa} != 134192")
