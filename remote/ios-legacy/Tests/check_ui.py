"""Source-level UIKit guards; not a simulator or device interaction test."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def methods(file):
    text = file.read_text()
    result = {}
    for match in re.finditer(r'^-\s*\([^\n]+?\)\s*(\w+)[^{\n]*\{', text, re.M):
        start = match.end()
        end, depth = start, 1
        while depth and end < len(text):
            depth += (text[end] == '{') - (text[end] == '}')
            end += 1
        assert not depth, f'Unbalanced method: {match[1]}'
        result[match[1]] = text[start:end-1]
    return result


pad = methods(ROOT / 'App/JMPad.m')


def input_path(name, seen=None):
    seen = set() if seen is None else seen
    if name in seen:
        return
    seen.add(name)
    body = pad[name]
    assert name != 'pick' and 'presentViewController:' not in body, f'Input opens a modal: {name}'
    for target in re.findall(r'\[self\s+(\w+)(?=[:\]])', body):
        if target in pad:
            input_path(target, seen)


for name in ('available', 'hold', 'tap', 'touch', 'pan'):
    input_path(name)
assert '_active' in pad['available'] and '_remote.ready' in pad['available']
assert 'if (![self available]) return;' in pad['hold']
assert 'if ([self available])' in pad['touch']
dial = (ROOT / 'App/JMMetal.m').read_text().split('@implementation JMDial', 1)[1].split('@end', 1)[0]
assert 'JMDrawDial(UIGraphicsGetCurrentContext(),self.bounds,_held)' in dial
assert '_remote' not in dial and 'available' not in dial
begin = dial.split('- (BOOL)beginTracking:', 1)[1].split('- (BOOL)continueTracking:', 1)[0]
assert begin.index('[self setNeedsDisplay]') < begin.index('_press(_held, YES)')
print('Classic UIKit source guards passed (offline input does not open a modal)')
