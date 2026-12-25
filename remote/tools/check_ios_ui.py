"""只读校验 Swift 语法、字面量文案键和本地图片资源；类型检查仍由 Xcode 完成。"""
import json
import plistlib
import re
import subprocess
from pathlib import Path
from xml.etree import ElementTree as ET

root = Path(__file__).resolve().parents[1]
app = root / 'ios/App/JMGOControl'
assets = app / 'Assets.xcassets'
sources = sorted(app.rglob('*.swift'))
subprocess.run(['swiftc', '-frontend', '-parse', *sources], check=True)
info = plistlib.loads((app / 'Info.plist').read_bytes())
assert info['CFBundleShortVersionString'] and int(info['CFBundleVersion']) > 0
messages = json.loads((root / 'shared/i18n/messages.json').read_text())
for path in sources:
    text = path.read_text()
    for key in re.findall(r'\bL\("(\w+)"', text):
        assert all(messages.get(key, {}).get(lang) for lang in ('zh', 'en')), (path, key)
    for name in re.findall(r'\b(?:Image\(|icon: |action\()"(pad_\w+|ProjectorLogo)"', text):
        assert (assets / (name + '.imageset') / 'Contents.json').is_file(), (path, name)

for manifest in assets.glob('*.*/Contents.json'):
    for image in json.loads(manifest.read_text()).get('images', []):
        if 'filename' not in image:
            continue
        source = manifest.parent / image['filename']
        assert source.stat().st_size > 0, source
        if source.suffix == '.svg':
            svg = ET.parse(source).getroot()
            if source.parent.name == 'ProjectorLogo.imageset':
                assert all(path.get('d') != 'M0 0H128V128H0Z' for path in svg), source
print(f'iOS: {len(sources)} Swift files, localizations and assets OK')
