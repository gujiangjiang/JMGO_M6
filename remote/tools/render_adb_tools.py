"""生成两端内置 ADB 操作。参数只能由各端的类型化接口填入。"""
import json
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
directory = 'android/app/src/client/java/com/gujiangjiang/jmgocontrol/remote/adb'

# 路径为单引号转义后的 /sdcard 路径；包名、日志参数只接受白名单。
commands = {
    'listFiles': r'''cd @path@ || exit 1
for f in ./* ./.[!.]* ./..?*; do
  [ -e "$f" ] && [ ! -L "$f" ] || continue
  stat -c '%s %Y' "$f" 2>/dev/null || continue
  if [ -d "$f" ]; then printf d; else printf f; fi
  printf '%s\000' "${f#./}"
done
printf OK''',
    'createFolder': '''mkdir @path@ && printf OK''',
    'download': '''cat @path@ 2>/dev/null && printf OK''',
    'delete': '''[ -e @path@ ] && rm -rf @path@ && printf OK''',
    'rename': '''[ -e @src@ ] && [ ! -e @dst@ ] && mv -n @src@ @dst@ && printf OK''',
    'copy': '''[ -e @src@ ] && [ ! -e @dst@ ] && [ ! -L @dst@ ] && cp -r @src@ @dst@ && printf OK''',
    'upload': '''set -C
tmp=@temp@
trap 'rm -f "$tmp"' EXIT
if [ -x /system/bin/busybox ]; then /system/bin/busybox head -c @size@; else head -c @size@; fi > "$tmp" && [ "$(stat -c %s "$tmp")" = @size@ ] && mv -n "$tmp" @path@ && [ ! -e "$tmp" ] && printf OK''',
    'install': '''set -C
tmp=@temp@
trap 'rm -f "$tmp"' EXIT
if [ -x /system/bin/busybox ]; then /system/bin/busybox head -c @size@; else head -c @size@; fi > "$tmp" && [ "$(stat -c %s "$tmp")" = @size@ ] && pm install -r "$tmp"''',
    'resetInstaller': '''pm clear com.android.packageinstaller''',
    'packages': '''pm list packages -3 && echo :system && pm list packages -s && echo :disabled && pm list packages -d && echo :end''',
    'details': '''dumpsys package @package@ | grep -E '^[[:space:]]*(versionName|versionCode|firstInstallTime|lastUpdateTime)='
pm path @package@ | while IFS= read -r apk; do stat -c 'bytes=%s' "${apk#package:}"; done''',
    'change': '''pm list packages -3 @package@ | grep -Fxq 'package:@package@' && pm @action@ @package@ || echo FAILED''',
    'logs': '''logcat -v threadtime -b @buffer@ -T 150 '*:@level@' ''',
}


# 仅对已核对 Binder 接口的 M6 固件开放写入。操作名、参数、页面均由客户端限定。
spec = json.loads((root / 'shared/spec/commands.json').read_text())
codes = {item['name']: (item['service'], item['code']) for item in spec['commands']}
guard = '''[ "$(getprop ro.product.model)" = JmGO_M6 ] && [ "$(getprop ro.build.version.incremental)" = 1.0.53 ] || exit 1
'''
hardware = {'fan': 'FAN_SPEED', 'lamp': 'LUMINANCE', 'sound': 'TV_SOUND_MODE',
            'spdif': 'TV_SPDIF', 'output': 'TV_SOUND_OUTPUT', 'source': 'TV_INPUTSOURCE_BOOT'}
read = guard + '''get() { service call holatekos_mananger 1 i32 "$1" i32 "$2" | sed -n 's/^Result: Parcel(00000000 \\([0-9a-f]*\\) .*/\\1/p'; }
'''
queries = {}
for key, name in hardware.items():
    service, code = codes[name]
    queries[key] = f'get {service} {code}'
    # DlpProvider.set(112) returns 0 after dispatch, setLuminaceValue returns 1 on success.
    result = {'fan': '0000000[01] ', 'lamp': '00000001 '}.get(key, '')
    commands['set' + key.title()] = guard + f'''service call holatekos_mananger 2 i32 {service} i32 {code} i32 @value@ | grep -q '^Result: Parcel(00000000 {result}' && printf OK'''
dreams = {'dream': 'screensaver_enabled', 'sleep': 'screensaver_activate_on_sleep', 'dock': 'screensaver_activate_on_dock'}
for key, field in dreams.items():
    queries[key] = f'settings get secure {field}'
    commands['set' + key.title()] = guard + f'settings put secure {field} @value@ && printf OK'

# 只识别开关版桌面的指定代码块；读取和写入都核对，旧版或不可用时保持只读。
label = json.loads((root / 'shared/spec/settings.json').read_text())['m6PowerLabel']
assert label['marker'] == '/sdcard/.jmgo-power'
assert all(re.fullmatch(r'/system/app/JmGoOS/[\w./]+', label[key]) for key in ('apk', 'library'))
assert re.fullmatch('[0-9a-f]{64}', label['blockSha256']) and 0 < label['block'] * 4096 < label['size']
label_probe = '''lib={library}
dir={marker}
hash=$(dd if="$lib" bs=4096 skip={block} count=1 2>/dev/null | /system/bin/busybox sha256sum 2>/dev/null)
if [ "${{hash%% *}}" != {blockSha256} ] || [ "$(stat -c %s "$lib")" != {size} ] || [ "$(pm path com.jmgo.launcher)" != package:{apk} ]; then
  state=2
elif [ ! -r /sdcard ] || [ ! -w /sdcard ] || [ ! -x /sdcard ] || [ -L "$dir" ]; then
  state=3
elif [ -d "$dir" ]; then state=1
elif [ -e "$dir" ]; then state=3
else state=0
fi
'''.format(**label)
queries['label'] = label_probe + 'printf %s "$state"'
commands['setLabel'] = guard + label_probe + '''case "$state:@value@" in
  0:1) mkdir "$dir" && printf OK ;;
  1:0) rmdir "$dir" && printf OK ;;
  0:0|1:1) printf OK ;;
  *) exit 1 ;;
esac'''
commands['readPrefix'] = read
pages = {'update': 'com.jmgo.update/.HolaUpdateActivity', 'cast': 'com.hpplay.happyplay.aw/.WelcomeActivity',
         'wifi': 'com.android.tv.settings/.connectivity.NetworkActivity',
         'pair': 'com.android.tv.settings/.accessories.AddAccessoryActivity',
         'keyboard': 'com.android.tv.settings/.system.KeyboardActivity',
         'language': 'com.android.tv.settings/.system.LanguageActivity'}
for key, component in pages.items():
    commands['open' + key.title()] = 'am start -W -n ' + component
commands['openLauncher'] = 'am start -W -a android.settings.SETTINGS -p com.jmgo.launcher'
receivers = r'''sed -n '/^      android.intent.action.BOOT_COMPLETED:$/,/^      [^ ]/p' | /system/bin/busybox awk 'NF==2 {print $2}' '''
commands['bootList'] = guard + r'''users=$(pm list packages -3) || exit 1
active=$(cmd package query-receivers --components -a android.intent.action.BOOT_COMPLETED) || exit 1
dumpsys package | @receivers@ | while read -r component; do
  pkg=${component%/*}
  echo "$users" | grep -Fxq "package:$pkg" || continue
  if echo "$active" | grep -Fxq "$component"; then echo "1=$component"; else echo "0=$component"; fi
done
echo END'''.replace('@receivers@', receivers)
commands['bootChange'] = guard + r'''pm list packages -3 @pkg@ | grep -Fxq 'package:@pkg@' && dumpsys package @pkg@ | @receivers@ | grep -Fxq '@component@' && pm @action@ '@component@' '''.replace('@receivers@', receivers)
controls = {'fan': [0, 1, 2, 3], 'lamp': [0, 1, 2, 3], 'sound': list(range(5)),
             'spdif': list(range(4)), 'output': [0, 1], 'source': [0, 4, 5], 'label': [0, 1], **{key: [0, 1] for key in dreams}}


def emit(path, content):
    if '--check' in sys.argv:
        assert path.read_text() == content, path
    else:
        path.write_text(content)


def render(path, header, prefix):
    lines = ['// Generated by tools/render_adb_tools.py', header]

    def quoted(value):
        text = json.dumps(value)
        return text.replace('$', r'\$') if path.suffix == '.kt' else text

    for name, command in commands.items():
        text = quoted('exec:' + command.strip())
        lines.append(f'    {prefix} {name} = {text}')
    if path.suffix == '.kt':
        lines.append('    val queries = mapOf(')
        lines += [f'        "{key}" to {quoted(query)},' for key, query in queries.items()]
        lines += ['    )', '    val controls = mapOf(']
        for key, values in controls.items():
            lines.append(f'        "{key}" to (set{key.title()} to listOf({", ".join(map(str,values))})),')
        lines += ['    )', '    val pages = mapOf(']
        lines += [f'        "{key}" to open{key.title()},' for key in [*pages, 'launcher']]
        lines += ['    )']
    else:
        lines.append('    static let queries = [')
        lines += [f'        "{key}": {quoted(query)},' for key, query in queries.items()]
        lines += ['    ]', '    static let controls: [String: (String, [Int])] = [']
        for key, values in controls.items():
            lines.append(f'        "{key}": (set{key.title()}, {values}),')
        lines += ['    ]', '    static let pages = [']
        lines += [f'        "{key}": open{key.title()},' for key in [*pages, 'launcher']]
        lines += ['    ]']
    emit(path, '\n'.join(lines + ['}', '']))


render(root / directory / 'AdbCommands.kt',
       'package com.gujiangjiang.jmgocontrol.remote.adb\n\ninternal object AdbCommands {', 'const val')
render(root / 'ios/Sources/JmgoRemoteCore/ADB/ADBCommands.swift', 'enum ADBCommands {', 'static let')
server = root / 'android/app/src/server/java/com/gujiangjiang/jmgocontrol/settings/system/power'
emit(server / 'PowerLabelSpec.kt', '''// Generated by tools/render_adb_tools.py
package com.gujiangjiang.jmgocontrol.settings.system.power

internal object PowerLabelSpec {{
    const val APK = "{apk}"
    const val LIBRARY = "{library}"
    const val SIZE = {size}L
    const val BLOCK = {block}L
    const val BLOCK_SHA256 = "{blockSha256}"
    const val MARKER = "{marker}"
}}
'''.format(**label))
