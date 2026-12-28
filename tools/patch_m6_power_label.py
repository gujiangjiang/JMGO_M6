#!/usr/bin/env python3
"""在已拆电池的 M6 1.0.53 上将官方桌面 2/0% 的电量显示改为「电源」。仅处理离线文件。"""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import struct
import tempfile


LIB = '/app/JmGoOS/lib/arm/libcocos2dlua.so'
SIZE = 18423544
ORIGINAL = '2b6b5e8a954975003a070c0780673030f10dc12604cf8192f1955586cc5771dc'
PATCHED = 'd0e562d03df2951fbb69cf1f968f92631212bb9d3927919acc9d136bc8a054a0'

# JGBatteryProgressBar::updateUI(float)，Thumb，文件偏移与虚拟地址相同。
# r7=this，r4=供电状态，[sp+16]=电量。复用两条原本重复的换肤路径之一，
# 在另一条腾出的空间中控制电池父节点的可见性，继续使用原有的文本控件。
DISPLAY = bytes.fromhex('''
    0021 654d 012c 01d1 0121 624d 9847 18e0
    d7f8 cc03 0125 022c 03d1 049a 002a 00d1 0025
    2946 0368 d3f8 b030 9847 0198 002d c5d1 00a1 c8e7
''') + '电源'.encode('utf-8').ljust(12, b'\0')

EDITS = (
    # 先跳到 0x83a38a，根据状态选择原来的百分比格式或「电源」。
    (0x83a336, '0198', bytes.fromhex('28e0')),
    # 0x83a37a 选择充电标志及填充图，0x83a38a 设置电池框，0x83a3b0 是文本。
    (0x83a37a, '''012c 1cd1 211c 9847 059b fb58 0693 9df6 72fa 6049 0bac
                  061c 7944 201c 039a 7df1 a2f6 0cad 281c 311c 221c 9cf6
                  82fd 281c d9f1 93fc 011c 0698 d5f1 31f9 1be0 0021 9847''', DISPLAY),
    # 共用 0x83a3bc 的纹理加载逻辑。r5 保存选中的路径相对 0x83a3d0 的偏移。
    (0x83a3c6, '5349', bytes.fromhex('2946')),
    (0x83a510, '4bb46800', struct.pack('<I', 0xec57e1 - 0x83a3d0)),
)


def transform(data, restore=False):
    before, after = (PATCHED, ORIGINAL) if restore else (ORIGINAL, PATCHED)
    if hashlib.sha256(data).hexdigest() != before:
        raise ValueError(f'库文件版本或补丁状态不符，需要 SHA-256 {before}')
    result = bytearray(data)
    for offset, old_hex, new in EDITS:
        old = bytes.fromhex(old_hex)
        if restore:
            old, new = new, old
        if len(old) != len(new) or data[offset:offset + len(old)] != old:
            raise ValueError(f'补丁数据不匹配：0x{offset:x}')
        result[offset:offset + len(old)] = new
    if hashlib.sha256(result).hexdigest() != after:
        raise ValueError('输出库校验失败')
    return bytes(result)


def image_library(path):
    """返回完整库和包含全部修改的单个 4 KiB 数据块在 raw 镜像中的偏移。"""
    from ext4 import Ext4

    with path.open('rb') as src:
        src.seek(1024 + 56)
        if src.read(2) != b'\x53\xef':
            raise ValueError('需要 raw ext4 system.img')
        src.seek(1024 + 24)
        if src.read(4) != struct.pack('<I', 2):
            raise ValueError('仅支持 4 KiB 块镜像')
    fs = Ext4(path)
    with fs.f:
        ino = fs.resolve(LIB)
        if ino is None:
            raise ValueError(f'镜像内找不到 {LIB}')
        info = fs.inode_info(ino)
        if info['ft'] != 8 or info['size'] != SIZE or not info['flags'] & 0x80000:
            raise ValueError('库文件类型、长度或 extents 不符合预期')
        block = EDITS[0][0] // fs.block_size
        offsets = [(physical + block - start) * fs.block_size
                   for start, physical, count in fs.file_blocks(ino)
                   if start <= block < start + count]
        if len(offsets) != 1:
            raise ValueError('无法唯一定位桌面显示代码块')
        return fs.read_file(ino), offsets[0]


def write_copy(src, dst, image, restore):
    if dst.exists():
        raise FileExistsError(f'拒绝覆盖已有文件：{dst}')
    if image:
        data, physical = image_library(src)
    else:
        if src.stat().st_size != SIZE:
            raise ValueError('请提供 M6 原始库或本工具的输出库；raw 镜像需加 --image')
        data = src.read_bytes()
    result = transform(data, restore)
    # 生成并回读临时副本后才创建目标文件，避免中断时留下看似可用的镜像。
    with tempfile.NamedTemporaryFile(dir=dst.parent) as out:
        if image:
            with src.open('rb') as original:
                shutil.copyfileobj(original, out)
            page = EDITS[0][0] & ~4095
            out.seek(physical)
            if out.read(4096) != data[page:page + 4096]:
                raise ValueError('镜像代码块与原始库不符')
            out.seek(physical)
            out.write(result[page:page + 4096])
        else:
            out.write(result)
        out.flush()
        tmp = Path(out.name)
        check = image_library(tmp)[0] if image else tmp.read_bytes()
        if check != result:
            raise ValueError('回读失败')
        os.link(tmp, dst)
    print(f'输出：{dst}，桌面库 SHA-256：{hashlib.sha256(check).hexdigest()}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--image', action='store_true', help='输入与输出均为 raw ext4 system.img')
    parser.add_argument('--restore', action='store_true', help='将本工具修改的库恢复为原版')
    parser.add_argument('src', type=Path, help='原始库或镜像')
    parser.add_argument('dst', type=Path, help='新文件，禁止覆盖')
    args = parser.parse_args()
    try:
        write_copy(args.src, args.dst, args.image, args.restore)
    except (OSError, ValueError, struct.error) as exc:
        parser.exit(1, f'失败：{exc}\n')


if __name__ == '__main__':
    main()
