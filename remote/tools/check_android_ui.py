"""离线检查每个 Android 变体中的 XML、资源引用与 Kotlin 括号。"""
import re
from pathlib import Path
from xml.etree import ElementTree as ET

src = Path(__file__).resolve().parents[1] / 'android/app/src'
for flavor in ('client', 'server'):
    variant = src / flavor
    defined, references = set(), []
    for base in [src / 'main', variant, src / ('test' + flavor.capitalize())]:
        for path in base.rglob('*.xml'):
            root = ET.parse(path).getroot()
            if root.tag == 'resources':
                for node in root:
                    defined.add((node.get('type', node.tag), node.get('name')))
            elif path.parent.name.split('-')[0] in ('drawable', 'color', 'layout'):
                defined.add((path.parent.name.split('-')[0], path.stem))
            references.extend((path, ref) for ref in re.findall(r'@(string|drawable|color|layout)/(\w+)', path.read_text()))
        for path in base.rglob('*.kt'):
            text = path.read_text()
            references.extend((path, ref) for ref in re.findall(r'(?<!android\.)\bR\.(string|drawable|color|layout)\.(\w+)', text))
            code = re.sub(r'''//[^\n]*|/\*.*?\*/|""".*?"""|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*' ''', '', text, flags=re.S | re.X)
            assert not re.search(r'\b(?:getDrawable|setImageResource|setBackgroundResource)\(\s*(?:android\.)?R\.attr\.', code), path
            assert not re.search(r'BitmapFactory\.decodeByteArray\([^;\n]*,\s*0\s*,\s*0\s*\)', code), path
            stack = []
            for char in code:
                if char in '([{':
                    stack.append(char)
                elif char in ')]}':
                    assert stack and stack.pop() == '([{'[')]}'.index(char)], path
            assert not stack, path
    missing = [(p, ref) for p, ref in references if ref not in defined]
    assert not missing, missing
    print(variant.name, 'OK')
