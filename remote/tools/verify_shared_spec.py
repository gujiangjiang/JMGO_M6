#!/usr/bin/env python3
"""校验共享 JSON 规格与 Android Kotlin 常量一致（单一数据真相）。

跨端共享 JSON 位于 shared/spec/，作为 Android ↔ iOS 的数据真相。本脚本解析
Android 端 Kotlin 源文件里的硬编码常量，逐一与 JSON 对比，不一致即报错退出，
用于 CI 或本地确保两端不会跑偏。

用法：
    python3 remote/tools/verify_shared_spec.py
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "shared" / "spec"
JAVA = ROOT / "android" / "app" / "src" / "main" / "java" / "com" / "gujiangjiang" / "jmgocontrol"


CLIENT = JAVA.parents[4] / "client" / JAVA.relative_to(JAVA.parents[3])
SERVER = JAVA.parents[4] / "server" / JAVA.relative_to(JAVA.parents[3])


def read_kotlin_constants(path: Path) -> dict:
    """从 Kotlin 文件提取 `const val NAME = value` 字典（字符串值去掉引号，便于与 JSON 对比）。"""
    out = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        m = re.match(r"\s*const val (\w+)\s*=\s*(.+)", line)
        if m:
            v = m.group(2).strip()
            # 字符串字面量去掉外层引号，数值保持不变
            if len(v) >= 2 and v[0] == '"' and v[-1] == '"':
                v = v[1:-1]
            out[m.group(1)] = v
    return out


def main() -> int:
    errors = []
    settings = json.loads((SPEC / 'settings.json').read_text(encoding='utf-8'))
    kotlin = (SERVER / 'settings/spec/SettingsPages.kt').read_text(encoding='utf-8')
    choices = {}
    choices_block = kotlin.split('val displayChoices = mapOf(', 1)[1].split('\n    )', 1)[0]
    for key, low, high, values in re.findall(r'"(\w+)" to (?:\((-?\d+)\.\.(-?\d+)\)\.toList\(\)|listOf\(([\d, ]+)\))', choices_block):
        choices[key] = {'min': int(low), 'max': int(high)} if low else list(map(int, values.split(',')))
    if choices != settings['m6DisplayChoices']:
        errors.append(f'SettingsPages.displayChoices 与 M6 规格不一致：{choices}')
    phones = [CLIENT / 'remote/toolbox/AdvancedSettingsActivity.kt', ROOT / 'ios/App/JMGOControl/Views/ToolboxView.swift']
    for page, ids in settings['shortcuts'].items():
        if f'"{page}" to listOf({json.dumps(ids)[1:-1]})' not in kotlin:
            errors.append(f'SettingsPages 缺少 {page} 或顺序不一致')
        for phone in phones:
            source = phone.read_text(encoding='utf-8')
            for key in set(ids) & choices.keys():
                if f'"{page}&focus={key}"' not in source:
                    errors.append(f'{phone.name} 缺少 {page}/{key}')
    preview = json.loads((SPEC / 'preview.json').read_text(encoding='utf-8'))
    for transport, view in [
        (CLIENT / 'remote/adb/DirectAdb.kt', CLIENT / 'remote/pad/ScreenPreview.kt'),
        (ROOT / 'ios/Sources/JmgoRemoteCore/ADB/DirectADB.swift', ROOT / 'ios/App/JMGOControl/Views/ScreenPreview.swift')
    ]:
        source = transport.read_text(encoding='utf-8')
        for key in ('port', 'capture', 'video', 'videoHD', 'status', 'maxFrameBytes'):
            value = json.dumps(preview[key])
            if not re.search(r'(?<!\d)' + re.escape(value) + r'(?!\d)', source):
                errors.append(f'{transport.name} 与 preview.json {key}={value} 不一致')
        panel = view.read_text(encoding='utf-8')
        if 'AgentClient' in panel or not re.search(r'\.(video|frames|pixelBuffers)\(', panel):
            errors.append(f'{view.name} 应直接使用 ADB 视频流')
        mode = re.escape(preview['defaultMode'])
        delay = preview['captureDelayMs']
        if (not re.search(rf'var mode = Mode\.{mode}\b', panel, re.I) or
                'captureFrame(' not in panel or not re.search(rf'\b{delay}L?\)', panel)):
            errors.append(f'{view.name} 默认取帧模式或间隔与 preview.json 不一致')
    mouse = json.loads((SPEC / 'mouse.json').read_text(encoding='utf-8'))
    if read_kotlin_constants(CLIENT / 'remote/protocol/Anymote.kt').get('BTN_MOUSE') != str(mouse['button']):
        errors.append('mouse.json 与 Android BTN_MOUSE 不一致')

    # ---- commands.json vs HolatekCmd ----
    cmd_path = JAVA / "holatek" / "HolatekCmd.kt"
    kc = read_kotlin_constants(cmd_path)
    spec = json.loads((SPEC / "commands.json").read_text(encoding="utf-8"))

    # services
    for svc in spec["services"]:
        k = svc["name"]
        v = str(svc["id"])
        if kc.get(k) != v:
            errors.append(f"commands.json service {k}={v} 与 Kotlin {kc.get(k)} 不一致")
    # commands
    for c in spec["commands"]:
        k = c["name"]
        v = str(c["code"])
        if kc.get(k) != v:
            errors.append(f"commands.json command {k}={v} 与 Kotlin {kc.get(k)} 不一致")
    # actions
    for a in spec["actions"]:
        if kc.get(a["name"]) != a["value"]:
            errors.append(f"commands.json action {a['name']} 与 Kotlin {kc.get(a['name'])} 不一致")

    # ---- txcodes.json vs SettingApi ----
    tx_path = SERVER / "systemapi" / "SettingApi.kt"
    kt = read_kotlin_constants(tx_path)
    tx = json.loads((SPEC / "txcodes.json").read_text(encoding="utf-8"))
    for t in tx["txcodes"]:
        if kt.get(t["name"]) != str(t["code"]):
            errors.append(f"txcodes.json {t['name']}={t['code']} 与 Kotlin {kt.get(t['name'])} 不一致")

    if errors:
        print("共享 JSON 与 Android 常量存在不一致：")
        for e in errors:
            print("  -", e)
        return 1

    print("OK：shared/spec/*.json 与 Android Kotlin 常量全部一致。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
