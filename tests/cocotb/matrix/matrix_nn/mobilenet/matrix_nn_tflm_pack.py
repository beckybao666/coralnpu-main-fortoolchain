"""Pack MobileNet TFLM tiles into MatrixCore ZRF/PRF operands."""

from matrix.matrix_nn.mobilenet.matrix_nn_tflm_descriptor import compute_padding


MATRIX_NN_WORD_SMOPA = 0x162F462B


def int8_byte(value):
    return int(value) & 0xFF


def int8_value(value):
    value = int(value) & 0xFF
    return value - 0x100 if value & 0x80 else value


def zrf_word_from_bytes(data):
    if len(data) != 64:
        raise ValueError(f"ZRF register requires 64 bytes, got {len(data)}")
    return int.from_bytes(bytes(int(byte) & 0xFF for byte in data), "little")


def nhwc_get(tensor, h, w, c, pad_value):
    _, in_h, in_w, in_c = tensor.shape
    if h < 0 or h >= in_h or w < 0 or w >= in_w or c < 0 or c >= in_c:
        return int(pad_value)
    return int(tensor[0, h, w, c])


def output_channel_for_col(layer, tile, col):
    if layer.op == "DEPTHWISE_CONV_2D":
        return tile.depthwise_channel
    return tile.tile_n * 16 + col


def input_value_for_k(layer, tile, input_tensor, input_zp, m_index, k_index):
    if m_index >= layer.m or k_index >= layer.k:
        return int(input_zp)

    _, in_h, in_w, in_c = layer.input_shape
    _, out_h, out_w, _ = layer.output_shape
    oh = m_index // out_w
    ow = m_index % out_w

    if layer.op == "DEPTHWISE_CONV_2D":
        _, kh_size, kw_size, _ = layer.weight_shape
        depth_multiplier = layer.options.get("depth_multiplier", 1)
        in_channel = tile.depthwise_channel // depth_multiplier
        kh = k_index // kw_size
        kw = k_index % kw_size
    else:
        _, kh_size, kw_size, _ = layer.weight_shape
        if kh_size == 1 and kw_size == 1:
            kh = 0
            kw = 0
            in_channel = k_index
        else:
            kh = k_index // (kw_size * in_c)
            rem = k_index % (kw_size * in_c)
            kw = rem // in_c
            in_channel = rem % in_c

    _, pad_top = compute_padding(
        in_h,
        kh_size,
        layer.options.get("stride_h", 1),
        layer.options.get("dilation_h", 1),
        layer.options.get("padding", "SAME"),
    )
    _, pad_left = compute_padding(
        in_w,
        kw_size,
        layer.options.get("stride_w", 1),
        layer.options.get("dilation_w", 1),
        layer.options.get("padding", "SAME"),
    )
    ih = oh * layer.options.get("stride_h", 1) + kh * layer.options.get("dilation_h", 1) - pad_top
    iw = ow * layer.options.get("stride_w", 1) + kw * layer.options.get("dilation_w", 1) - pad_left
    return nhwc_get(input_tensor, ih, iw, in_channel, input_zp)


def weight_value_for_k(layer, tile, weight_tensor, out_channel, k_index):
    if k_index >= layer.k or out_channel is None or out_channel >= layer.n:
        return 0
    if layer.op == "DEPTHWISE_CONV_2D":
        _, kh_size, kw_size, _ = layer.weight_shape
        kh = k_index // kw_size
        kw = k_index % kw_size
        return int(weight_tensor[0, kh, kw, out_channel])

    _, kh_size, kw_size, in_c = layer.weight_shape
    if kh_size == 1 and kw_size == 1:
        return int(weight_tensor[out_channel, 0, 0, k_index])
    kh = k_index // (kw_size * in_c)
    rem = k_index % (kw_size * in_c)
    kw = rem // in_c
    ic = rem % in_c
    return int(weight_tensor[out_channel, kh, kw, ic])


def make_predicates(layer, tile):
    p5 = 0
    p7 = 0
    for row in range(16):
        m_index = tile.tile_m * 16 + row
        for lane in range(4):
            k_index = tile.k_block * 4 + lane
            if m_index < layer.m and k_index < layer.k:
                p5 |= 1 << (row * 4 + lane)

    if layer.op == "DEPTHWISE_CONV_2D":
        for lane in range(4):
            k_index = tile.k_block * 4 + lane
            if tile.depthwise_channel < layer.n and k_index < layer.k:
                p7 |= 1 << lane
    else:
        for col in range(16):
            out_channel = tile.tile_n * 16 + col
            for lane in range(4):
                k_index = tile.k_block * 4 + lane
                if out_channel < layer.n and k_index < layer.k:
                    p7 |= 1 << (col * 4 + lane)
    return p5, p7


def pack_z2(layer, tile, input_tensor, input_zp):
    data = [0] * 64
    for row in range(16):
        m_index = tile.tile_m * 16 + row
        for lane in range(4):
            k_index = tile.k_block * 4 + lane
            data[row * 4 + lane] = int8_byte(
                input_value_for_k(layer, tile, input_tensor, input_zp, m_index, k_index)
            )
    return zrf_word_from_bytes(data)


def pack_z3(layer, tile, weight_tensor):
    data = [0] * 64
    for col in range(16):
        out_channel = output_channel_for_col(layer, tile, col)
        if layer.op == "DEPTHWISE_CONV_2D" and col != 0:
            continue
        for lane in range(4):
            k_index = tile.k_block * 4 + lane
            data[col * 4 + lane] = int8_byte(
                weight_value_for_k(layer, tile, weight_tensor, out_channel, k_index)
            )
    return zrf_word_from_bytes(data)


def pack_smopa_inputs(layer, tile, input_tensor, weight_tensor, input_zp):
    p5, p7 = make_predicates(layer, tile)
    return {
        "word": MATRIX_NN_WORD_SMOPA,
        "z2": pack_z2(layer, tile, input_tensor, input_zp),
        "z3": pack_z3(layer, tile, weight_tensor),
        "p5": p5,
        "p7": p7,
    }
