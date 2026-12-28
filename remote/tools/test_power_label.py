"""在临时目录执行实际生成的开关命令；模拟投影仪只读属性和代码块摘要。"""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SPEC = json.loads((ROOT / 'shared/spec/settings.json').read_text())['m6PowerLabel']
SOURCE = (ROOT / 'ios/Sources/JmgoRemoteCore/ADB/ADBCommands.swift').read_text()


def command(key):
    return json.loads(re.search(rf'^ +static let {key} = (.+)$', SOURCE, re.M)[1])[5:]


QUERY = json.loads(re.search(r'^ +"label": (.+),$', SOURCE, re.M)[1])
READ = command('readPrefix') + '\necho "label=$(' + QUERY + ')"\necho END'
WRITE = command('setLabel')


class PowerLabelTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.marker = self.root / Path(SPEC['marker']).name

    def invoke(self, script, value=None, digest=None, model='JmGO_M6', firmware='1.0.53'):
        stub = '''getprop() { case "$1" in ro.product.model) echo "$model";; ro.build.version.incremental) echo "$fw";; esac; }
pm() { echo "package:$apk"; }
stat() { echo "$size"; }
dd() { :; }
busybox() { echo "$digest  -"; }
'''
        script = script.replace('/sdcard', '.').replace('/system/bin/busybox', 'busybox')
        script = script.replace('@value@', str(value))
        env = dict(model=model, fw=firmware, digest=digest or SPEC['blockSha256'],
                   size=str(SPEC['size']), apk=SPEC['apk'], PATH='/bin:/usr/bin')
        return subprocess.run(['/bin/sh', '-c', stub + script], cwd=self.root, env=env,
                              capture_output=True, text=True).stdout.strip()

    def test_toggle(self):
        for value in (0, 1, 1, 0, 0):
            self.assertEqual(self.invoke(WRITE, value), 'OK')
            self.assertEqual(self.marker.is_dir(), bool(value))
            self.assertEqual(self.invoke(READ), f'label={value}\nEND')

    def test_incompatible(self):
        self.assertEqual(self.invoke(READ, digest='original'), 'label=2\nEND')
        for override in (dict(model='other'), dict(firmware='other'), dict(digest='fixed')):
            self.assertNotEqual(self.invoke(WRITE, 1, **override), 'OK')
        self.assertNotEqual(self.invoke(WRITE, 2), 'OK')
        self.assertFalse(self.marker.exists())

    def test_preserve_files(self):
        self.marker.write_text('keep')
        self.assertEqual(self.invoke(READ), 'label=3\nEND')
        self.assertNotEqual(self.invoke(WRITE, 0), 'OK')
        self.assertEqual(self.marker.read_text(), 'keep')
        self.marker.unlink()
        self.marker.symlink_to(self.root)
        self.assertEqual(self.invoke(READ), 'label=3\nEND')
        self.assertNotEqual(self.invoke(WRITE, 0), 'OK')
        self.assertTrue(self.marker.is_symlink())
        self.marker.unlink()
        self.marker.mkdir()
        child = self.marker / 'data'
        child.write_text('keep')
        self.assertNotEqual(self.invoke(WRITE, 0), 'OK')
        self.assertEqual(child.read_text(), 'keep')
