#!/usr/bin/env python3
"""把裸机二进制程序转换成 Vivado/Verilog $readmemh 可读的 vmem 文件。"""

from __future__ import annotations

import argparse
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "把 objcopy 生成的 raw binary 转成 32-bit ROM 初始化文件。"
            "每一行是一个 32-bit 机器字，字节序与原工程 srec_cat "
            "'-byte-swap 4 -vmem 32' 的效果一致。"
        )
    )
    parser.add_argument("--input", required=True, type=Path, help="输入 .bin 文件")
    parser.add_argument("--output", required=True, type=Path, help="输出 .vmem 文件")
    parser.add_argument(
        "--depth-words",
        required=True,
        type=int,
        help="ROM 深度，单位是 32-bit word。VU9P 当前 ROM 是 8192。",
    )
    parser.add_argument(
        "--fill-word",
        default="ffffffff",
        help="未使用 ROM 字的填充值，默认 ffffffff，对应非法/空指令填充。",
    )
    return parser.parse_args()


def parse_fill_word(text: str) -> int:
    value = int(text, 16)
    if value < 0 or value > 0xFFFFFFFF:
        raise ValueError("--fill-word 必须是 32-bit 十六进制数")
    return value


def main() -> None:
    args = parse_args()
    fill_word = parse_fill_word(args.fill_word)

    data = args.input.read_bytes()
    max_bytes = args.depth_words * 4
    if len(data) > max_bytes:
        raise SystemExit(
            f"输入文件 {args.input} 大小为 {len(data)} 字节，超过 ROM 容量 {max_bytes} 字节"
        )

    args.output.parent.mkdir(parents=True, exist_ok=True)

    with args.output.open("w", encoding="ascii", newline="\n") as out:
        # $readmemh 支持 @地址 标记；这里的地址单位是 32-bit word，不是字节。
        out.write("@00000000\n")

        for word_index in range(args.depth_words):
            byte_index = word_index * 4
            chunk = data[byte_index : byte_index + 4]
            if not chunk:
                word = fill_word
            else:
                chunk = chunk.ljust(4, b"\xff")
                word = int.from_bytes(chunk, byteorder="little", signed=False)
            out.write(f"{word:08x}\n")


if __name__ == "__main__":
    main()
