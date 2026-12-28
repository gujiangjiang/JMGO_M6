#!/usr/bin/env python3
"""离线对比 M6 桌面补丁前后的 Thumb 分支。需要 Unicorn 和原版桌面库。"""

import argparse
import hashlib
import json
from pathlib import Path
import struct

from unicorn import Uc, UC_ARCH_ARM, UC_HOOK_CODE, UC_MODE_THUMB
from unicorn.arm_const import (UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_R0,
                               UC_ARM_REG_R1, UC_ARM_REG_SP)

from patch_m6_power_label import LIB, MARKER, transform


START, END = 0x83a2ec, 0x83a4cc
WIDGET, BAR, LABEL, FRAME, BOLT = 0x20000, 0x21000, 0x22000, 0x23000, 0x24000
STOP, STACK = 0x30000, 0x40000


def simulate(lib, switchable=False):
    """只执行 updateUI；用替身接收 JNI、字符串格式化和 Cocos2d 调用。"""
    cpu = Uc(UC_ARCH_ARM, UC_MODE_THUMB)
    cpu.mem_map(WIDGET, STACK - WIDGET)
    cpu.mem_map(0x500000, 0xd00000)
    cpu.mem_write(START, lib[START:0x83a524])
    cpu.mem_write(0xeb7000, lib[0xeb7000:0xec6000])
    cpu.mem_write(WIDGET + 0x3c4, struct.pack('<4I', BAR, LABEL, FRAME, BOLT))
    # Sprite 虚表在第二个 LOAD 段，文件偏移比地址小 0x1000。
    vtable = 0x1164c88 + 8
    cpu.mem_write(vtable, lib[vtable - 0x1000:vtable - 0x1000 + 0x300])
    for sprite in (FRAME, BOLT):
        cpu.mem_write(sprite, struct.pack('<I', vtable))
    display = {'frame': True}

    def on_code(uc, pc, size, _):
        if START <= pc < END:
            return
        obj = uc.reg_read(UC_ARM_REG_R0)
        arg = uc.reg_read(UC_ARM_REG_R1)
        if pc == 0x517cc8:  # access@plt
            path = uc.mem_read(obj, 32).split(b'\0')[0]
            if path != (MARKER + '/').encode() or arg != 0:
                raise RuntimeError(f'access 参数错误：{path!r}, {arg}')
            display['access'] = display.get('access', 0) + 1
            uc.reg_write(UC_ARM_REG_R0, 0 if enabled else 0xffffffff)
        elif pc == 0x69cfa4:  # getBatteryLevel
            uc.reg_write(UC_ARM_REG_R0, level)
        elif pc == 0x69cfdc:  # getAcDcState
            uc.reg_write(UC_ARM_REG_R0, state)
        elif pc == 0xd9efac:
            display['text'] = ''
        elif pc == 0xd9afcc:
            display['text'] += str(arg)
        elif pc in (0xd9ad8c, 0xdb80e0):
            value = uc.mem_read(arg, 64).split(b'\0')[0].decode('utf-8')
            if pc == 0xd9ad8c:
                display['text'] += value
            else:
                display['texture'] = value
        elif pc == 0x99cd0c and obj == LABEL:
            display['label'] = display['text']
        elif pc == 0xa13f6c:  # Sprite::setVisible
            display[{FRAME: 'frame', BOLT: 'bolt'}[obj]] = bool(arg)
        elif pc == 0xa12b50 and obj == FRAME:
            display['background'] = display['texture']
        elif pc == 0xa0f618 and obj == BAR:
            display.setdefault('fills', []).append(display['texture'])
        uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR))

    cpu.hook_add(UC_HOOK_CODE, on_code)
    for state in range(6):
        for level in range(101):
            # 同一个控件连续开、关，检查状态读数不变时能否恢复电池框。
            for enabled in ((True, False) if switchable else (True,)):
                display = {'frame': display['frame']}
                cpu.reg_write(UC_ARM_REG_SP, STACK)
                cpu.reg_write(UC_ARM_REG_LR, STOP | 1)
                cpu.reg_write(UC_ARM_REG_R0, WIDGET)
                cpu.emu_start(START | 1, STOP, count=500)
                if cpu.reg_read(UC_ARM_REG_PC) != STOP or cpu.reg_read(UC_ARM_REG_SP) != STACK:
                    raise RuntimeError('updateUI 未正常返回')
                if display.pop('access', 0) != int(switchable and (state, level) == (2, 0)):
                    raise RuntimeError('标记目录检查次数不符')
                yield (state, level, enabled), display


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('library', type=Path, help='原版 libcocos2dlua.so')
    original = parser.parse_args().library.read_bytes()
    before = dict(simulate(original))
    for (state, level, _), expected in before.items():
        background = 'battery_low_frame' if level < 10 else 'prgs_background'
        if (expected.get('label') != f'{level}%' or expected.get('bolt') != (state == 1)
                or expected.get('background') != f'topInfo/battery/{background}.png'
                or not expected.get('fills')):
            raise RuntimeError(f'原版显示不符合预期：{state}/{level}: {expected}')
    for switchable in (False, True):
        patched = transform(original, switchable=switchable)
        if transform(patched, restore=True) != original:
            raise RuntimeError('还原失败')
        if switchable:
            path = Path(__file__).resolve().parents[1] / 'remote/shared/spec/settings.json'
            spec = json.loads(path.read_text())['m6PowerLabel']
            start = spec['block'] * 4096
            if (spec['marker'] != MARKER or spec['library'] != '/system' + LIB
                    or spec['size'] != len(patched)
                    or hashlib.sha256(patched[start:start + 4096]).hexdigest() != spec['blockSha256']):
                raise RuntimeError('开关版与 App 检测规格不一致')
        after = dict(simulate(patched, switchable))
        for case, observed in after.items():
            state, level, enabled = case
            expected = before[state, level, True].copy()
            if case == (2, 0, True):
                expected.update(frame=False, text='电源', label='电源')
            if observed != expected:
                raise RuntimeError(f'{case}: {observed} != {expected}')
        print('开关版' if switchable else '固定版', f'{len(after)} 组对照通过，还原逐字节一致。')


if __name__ == '__main__':
    main()
