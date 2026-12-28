"""macOS 离线联调：只用本地 socketpair 和临时内存密钥，不读写用户钥匙串。"""
import base64
import json
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'ios/Sources/JmgoRemoteCore/ADB'
SPEC = json.loads((ROOT / 'shared/spec/preview.json').read_text())
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a7WQAAAAASUVORK5CYII=')
# FFmpeg lavfi color=c=navy:size=96x64:rate=30，libx264 zerolatency，去除 SEI，6 帧。
VIDEO = base64.b64decode('AAAAAWdkAAqssgxNgIgAAAMACAAAAwHkeJEyQAAAAAFo68PLIsAAAAFliIQEv/7oyfzLLbWu9RS2WTpr2nHMI9HTDq9PBYc3/Xg7N4DYZmPl7dMlAAAAAUGaOxBX//7WpVKiAAAAAUGaTwhkymEFv/7WpVKjAAAAAUGacnhDyZTAgt/+1qVSogAAAAFBmpJ4Q8mUwILf/talUqMAAAABQZqyeEPJlMCC3/7WpVKj')


def program(port):
    identity = (CORE / 'ADBIdentity.swift').read_text()
    start = identity.index('    init() throws')
    end = identity.index('    func sign(')
    identity = identity[:start] + '''
    init() throws {
        let options: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048]
        key = SecKeyCreateRandomKey(options as CFDictionary, nil)!
    }
    ''' + identity[end:]
    direct = (CORE / 'DirectADB.swift').read_text()
    port_expr = f'UInt16({SPEC["port"]})'
    assert port_expr in direct
    return '\n'.join([identity, (CORE / 'ADBLink.swift').read_text(), direct.replace(port_expr, f'UInt16({port})'),
                      (CORE / 'ADBCommands.swift').read_text(), (CORE / 'ADBTools.swift').read_text(),
                      (CORE / 'ADBStats.swift').read_text(), (CORE / 'LiveVideo.swift').read_text(), '''
let client = DirectADB(ip: "127.0.0.1")
for _ in 0..<2 {
    let frame = try await client.screenshot()
    precondition(frame.base64EncodedString() == "IMAGE")
}
var stats = ADBStats()
let first = stats.sample(try await client.statistics())
precondition(first["cpuState"] as? String == "sampling")
let second = stats.sample(try await client.statistics(), preserving: first)
precondition(second["cpuState"] == nil)
precondition(second["cpuPercent"] as? Int == 25 && second["model"] as? String == "M6")
precondition(second["ramUsed"] as? Int64 == 716800 && second["romUsed"] as? Int64 == 819200)
precondition(ProjectorDisplay("init=1280x720 cur=720x1280 app=720x1200")?.videoSize(hd: true) == "720x1280")
precondition(ProjectorDisplay("cur=1024x768")?.videoSize(hd: false) == "720x540")
precondition(ProjectorDisplay("cur=0x100") == nil)
for hd in [false, true] {
    let decoder = LiveDecoder { precondition(CVPixelBufferGetWidth($0) == 96 && CVPixelBufferGetHeight($0) == 64) }
    try await client.streamVideo(hd: hd, consume: decoder.append)
    precondition(decoder.count > 0)
    try decoder.finish()
    precondition(decoder.count == 6)
}
let invalid = LiveDecoder { _ in fatalError("invalid frame") }
try invalid.append(Data("unsupported option".utf8))
do { try invalid.finish(); fatalError("invalid video accepted") } catch ADBError.response {}
let files = try await client.files("/sdcard")
precondition(files.count == 2 && files[0].dir && files[1].name == "a'b.txt")
let bytes = try await client.download("/sdcard/a'b.txt", size: files[1].size)
precondition(bytes == Data([0, 10, 255]))
try await client.upload(Data(repeating: 1, count: 4100), directory: "/sdcard", name: "test.bin")
let apps = try await client.packages()
precondition(apps.count == 2 && apps[0].system && apps[1].disabled)
do { try await client.change(apps[0], action: .clear); fatalError("system package") } catch ADBError.response {}
try await client.change(apps[1], action: .enable)
try await client.resetInstaller()
try await client.install(Data(repeating: 1, count: 4100))
do { try await client.resetInstaller(); fatalError("failed reset accepted") } catch ADBError.response {}
let settings = try await client.projectorSettings()
precondition(settings["fan"] == 0 && settings["lamp"] == 0 && settings["sleep"] == 1)
precondition(DirectADB.choices["fan"] == [0, 1, 2, 3] && DirectADB.choices["lamp"] == [0, 1, 2, 3])
for value in [4, 80] {
    do { try await client.adjust("lamp", value: value); fatalError("invalid lamp") } catch ADBError.response {}
}
do { try await client.adjust("fan", value: 9); fatalError("invalid fan") } catch ADBError.response {}
let startup = try await client.startup()
precondition(startup["demo.app/.Receiver"] == false)
try await client.adjust("fan", value: 2)
try await client.adjust("lamp", value: 0)
do { try await client.adjust("label", value: 2); fatalError("invalid label") } catch ADBError.response {}
do { try await client.adjust("label", value: 1); fatalError("missing patch") } catch ADBError.response {}
try await client.adjust("label", value: 1)
do { try await client.adjust("label", value: 0); fatalError("unconfirmed change") } catch ADBError.response {}
try await client.openPage("update")
do { _ = try DirectADB.quoted("/sdcard/../data"); fatalError("invalid file") } catch ADBError.response {}
do { _ = try await client.screenshot(); fatalError("invalid checksum accepted") }
catch ADBError.response { print("loopback OK") }
'''.replace('IMAGE', base64.b64encode(PNG).decode())])


@unittest.skipUnless(sys.platform == 'darwin', '需要 Apple Security.framework')
class DirectTest(unittest.TestCase):
    def send(self, name, a, b, data=b'', corrupt=False):
        cmd = name.encode()
        header = struct.pack('<4s5I', cmd, a, b, len(data), sum(data) + int(corrupt),
                             int.from_bytes(cmd, 'little') ^ 0xffffffff)
        self.sock.sendall(header[:7])
        self.sock.sendall(header[7:] + data)

    def read(self, name, a, b):
        cmd, x, y, length, checksum, magic = struct.unpack('<4s5I', self.reader.read(24))
        self.assertEqual((cmd.decode(), x, y), (name, a, b))
        self.assertEqual(int.from_bytes(cmd, 'little') ^ magic, 0xffffffff)
        body = self.reader.read(length)
        self.assertEqual(len(body), length)
        self.assertEqual(sum(body), checksum)
        return body

    def launch(self, body=None, count=1):
        source = program(5555)
        if body:
            source = source[:source.index('let client = DirectADB')] + body
        start = source.index('        let result = withUnsafePointer(to: &addr)')
        source = source[:start] + source[source.index('        try sendPacket("CNXN"', start):]
        source = source.replace('socket(AF_INET, SOCK_STREAM, 0)', 'testSockets.removeFirst()')
        source = source.replace('UserDefaults.standard', 'testDefaults')
        self.peers, children = zip(*(socket.socketpair() for _ in range(count)))
        for sock in self.peers:
            self.addCleanup(sock.close)
        fds = tuple(s.fileno() for s in children)
        source = f'import Foundation\nvar testSockets: [Int32] = {list(fds)}\nlet testDefaults = UserDefaults(suiteName: UUID().uuidString)!\n' + source
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        exe = Path(work.name) / 'client'
        main = exe.with_name('main.swift')
        main.write_text(source)
        subprocess.run(['swiftc', main, '-o', exe], check=True)
        self.proc = subprocess.Popen([exe], pass_fds=fds)
        for child in children:
            child.close()
        self.addCleanup(self.proc.wait, 5)
        self.addCleanup(self.proc.kill)
        self.attach(0)

    def attach(self, index):
        self.sock = self.peers[index]
        self.sock.settimeout(8)
        self.reader = self.sock.makefile('rb')
        self.addCleanup(self.reader.close)

    def test_capture_keeps_transport(self):
        self.launch('''
let client = DirectADB(ip: "127.0.0.1")
do { _ = try await client.screenshot(); fatalError("truncated PNG") } catch ADBError.response {}
let image = try await client.screenshot()
precondition(image.count == 65536)
let state = try await client.statistics()
precondition(state == "ready")
''')
        self.read('CNXN', 0x01000000, 4096)
        self.send('CNXN', 0x01000000, 4096)
        large = PNG[:8] + bytes(65536 - 20) + PNG[-12:]
        for stream, data in enumerate([PNG[:-1], large, b'ready'], 1):
            key = 'capture' if stream < 3 else 'status'
            self.assertEqual(self.read('OPEN', stream, 0), SPEC[key].encode() + b'\0')
            self.send('OKAY', 10, stream)
            self.send('WRTE', 10, stream, data)
            self.read('OKAY', stream, 10)
            self.send('CLSE', 10, stream)
            self.read('CLSE', stream, 10)
        self.assertEqual(self.proc.wait(5), 0)

    def test_multiplex_and_reconnect(self):
        self.launch('''
let ip = "127.0.0.1"
let video = DirectADB(ip: ip)
let started = AsyncStream<Void>.makeStream()
let live = Task { try await video.streamVideo(hd: false) { _ in started.continuation.yield(()) } }
for await _ in started.stream { break }
let other = DirectADB(ip: ip)
let text = try await other.statistics()
precondition(text == "sample")
video.cancel()
do { try await live.value; fatalError() } catch is CancellationError {}
let events = AsyncStream<ADBLink.Event>.makeStream()
ADBLink.shared.observe { events.continuation.yield($0) }
do { _ = try await other.request("exec:echo interrupted"); fatalError() } catch ADBError.connection {}
var it = events.stream.makeAsyncIterator()
guard case .reconnecting = await it.next(), case .restored = await it.next() else { fatalError() }
do { _ = try await other.statistics(); fatalError() } catch ADBError.connection {}
let fresh = try await DirectADB(ip: ip).statistics()
precondition(fresh == "fresh")
ADBLink.shared.select("")
''', 2)
        for index, payload in enumerate([b'sample', b'fresh']):
            if index:
                self.attach(index)
            self.read('CNXN', 0x01000000, 4096)
            self.send('CNXN', 0x01000000, 4096, b'device::\0')
            if not index:
                self.read('OPEN', 1, 0)
                self.send('OKAY', 10, 1)
                self.send('WRTE', 10, 1, b'frame')
                self.read('OKAY', 1, 10)
            stream = 2 - index
            self.assertEqual(self.read('OPEN', stream, 0), SPEC['status'].encode() + b'\0')
            self.send('OKAY', 11, stream)
            self.send('WRTE', 11, stream, payload)
            self.read('OKAY', stream, 11)
            self.send('CLSE', 11, stream)
            self.read('CLSE', stream, 11)
            if not index:
                self.read('CLSE', 1, 10)
                self.assertEqual(self.read('OPEN', 3, 0), b'exec:echo interrupted\0')
                self.sock.shutdown(socket.SHUT_RDWR)
        self.assertEqual(self.proc.wait(5), 0)

    def test_background_reuse_and_retry_limit(self):
        self.launch('''
let ip = "127.0.0.1"
let link = ADBLink.shared
let events = AsyncStream<ADBLink.Event>.makeStream()
link.observe { events.continuation.yield($0) }
var it = events.stream.makeAsyncIterator()
let client = DirectADB(ip: ip)
_ = try await client.statistics()
link.setForeground(false)
link.setForeground(true)
guard case .reconnecting = await it.next() else { fatalError() }
do { _ = try await DirectADB(ip: ip).statistics(); fatalError() } catch ADBError.connection {}
guard case .failed = await it.next() else { fatalError() }
precondition(link.blocked)
link.retry()
guard case .reconnecting = await it.next(), case .restored = await it.next() else { fatalError() }
precondition(!link.blocked)
link.select("")
do { _ = try await DirectADB(ip: ip).statistics(); fatalError() } catch ADBError.connection {}
''', 5)
        self.read('CNXN', 0x01000000, 4096)
        self.send('CNXN', 0x01000000, 4096)
        self.read('OPEN', 1, 0)
        self.send('OKAY', 10, 1)
        self.send('WRTE', 10, 1, b'sample')
        self.read('OKAY', 1, 10)
        self.send('CLSE', 10, 1)
        self.read('CLSE', 1, 10)
        self.assertEqual(self.read('OPEN', 2, 0), b'exec:echo OK\0')
        self.sock.shutdown(socket.SHUT_RDWR)
        for index in range(1, 5):
            self.attach(index)
            self.read('CNXN', 0x01000000, 4096)
            if index < 4:
                self.sock.shutdown(socket.SHUT_RDWR)
            else:
                self.send('CNXN', 0x01000000, 4096)
        self.assertEqual(self.proc.wait(5), 0)

    def test_authorization_and_frames(self):
        self.launch()
        with self.sock:
            self.read('CNXN', 0x01000000, 4096)
            self.send('AUTH', 1, 0, b'a' * 20)
            signature = self.read('AUTH', 2, 0)
            self.assertEqual(len(signature), 256)
            self.send('AUTH', 1, 0, b'b' * 20)
            public = base64.b64decode(self.read('AUTH', 3, 0).split()[0])
            words, inv, n, rr, exponent = struct.unpack('<II256s256sI', public)
            modulus = int.from_bytes(n, 'little')
            self.assertEqual((words, exponent), (64, 65537))
            self.assertEqual(inv * modulus % (1 << 32), 0xffffffff)
            self.assertEqual(int.from_bytes(rr, 'little'), (1 << 4096) % modulus)
            with tempfile.TemporaryDirectory() as folder:
                pub = Path(folder) / 'public.der'
                sig = Path(folder) / 'signature'
                spki = bytes.fromhex('30820122300d06092a864886f70d01010105000382010f00')
                pub.write_bytes(spki + bytes.fromhex('3082010a0282010100') + n[::-1] + bytes.fromhex('0203010001'))
                sig.write_bytes(signature)
                verified = subprocess.check_output(['openssl', 'rsautl', '-verify', '-pubin', '-keyform',
                                                    'DER', '-inkey', str(pub), '-in', str(sig)])
                self.assertEqual(verified, bytes.fromhex('3021300906052b0e03021a05000414') + b'a' * 20)
            self.send('CNXN', 0x01000000, 4096, b'device::\0')
            tools = {
                'list': (b"exec:cd '/sdcard'", b"0 123\ndFolder\x003 124\nfa'b.txt\x00OK"),
                'file': (b"exec:cat '/sdcard/a'\\''b.txt'", b'\x00\n\xffOK'),
                'upload': (b'exec:set -C', b'OK'),
                'packages': (b'exec:pm list packages -3', b'package:z.test\n:system\npackage:android\n:disabled\npackage:z.test\n:end\n'),
                'enable': (b'exec:pm list packages -3 z.test', b'Package z.test new state: enabled\n'),
                'reset': (b'exec:pm clear com.android.packageinstaller\0', b'Success\n'),
                'install': (b'exec:set -C', b'Success\n'),
                'denied': (b'exec:pm clear com.android.packageinstaller\0', b'Failed\n'),
                'controls': (b'exec:[', b'fan=00000000\nlamp=00000000\nsleep=1\nEND\n'),
                'boot': (b'exec:[', b'0=demo.app/.Receiver\nEND\n'),
                'before': (b'exec:[', b'fan=00000000\nEND\n'),
                'adjust': (b'exec:[', b'OK'),
                'after': (b'exec:[', b'fan=00000002\nEND\n'),
                'lampBefore': (b'exec:[', b'lamp=00000002\nEND\n'),
                'lampAuto': (b'exec:[', b'OK'),
                'lampAfter': (b'exec:[', b'lamp=00000000\nEND\n'),
                'labelMissing': (b'exec:[', b'label=2\nEND\n'),
                'labelBefore': (b'exec:[', b'label=0\nEND\n'),
                'labelOn': (b'exec:[', b'OK'),
                'labelAfter': (b'exec:[', b'label=1\nEND\n'),
                'labelEnabled': (b'exec:[', b'label=1\nEND\n'),
                'labelOff': (b'exec:[', b'OK'),
                'labelMismatch': (b'exec:[', b'label=1\nEND\n'),
                'page': (b'exec:am start -W -n com.jmgo.update/.HolaUpdateActivity', b'Status: ok\n'),
            }
            for stream, key in enumerate(['capture', 'capture', 'status', 'status', 'video', 'videoHD', *tools, 'capture'], 1):
                service = self.read('OPEN', stream, 0)
                if key in tools:
                    self.assertTrue(service.startswith(tools[key][0]), service)
                else:
                    self.assertEqual(service, SPEC[key].encode() + b'\0')
                if stream == 4:
                    self.send('CLSE', 10, stream - 1)
                self.send('OKAY', 10, stream)
                if key in ('before', 'after', 'lampBefore', 'lampAfter'):
                    target = b'fan=$(get 0 112)' if key in ('before', 'after') else b'lamp=$(get 0 100)'
                    self.assertIn(target, service)
                    self.assertEqual(service.count(b'$(get '), 1)
                    self.assertNotIn(b'settings get', service)
                    self.assertNotIn(b'dumpsys', service)
                if key == 'lampAuto':
                    self.assertIn(b'holatekos_mananger 2 i32 0 i32 100 i32 0 ', service)
                if key == 'adjust':
                    self.assertIn(b'holatekos_mananger 2 i32 0 i32 112 i32 2 ', service)
                if key.startswith('label'):
                    self.assertIn(b'/sdcard/.jmgo-power', service)
                    self.assertIn(b'busybox sha256sum', service)
                    self.assertNotIn(b'holatekos_mananger 2', service)
                    if key in ('labelOn', 'labelOff'):
                        self.assertIn(b'case "$state:1"' if key == 'labelOn' else b'case "$state:0"', service)
                    else:
                        self.assertIn(b'label=$(', service)
                        self.assertNotIn(b'mkdir', service)
                        self.assertNotIn(b'rmdir', service)
                if key in ('upload', 'install'):
                    self.assertIn(b'/system/bin/busybox head -c 4100', service)
                    self.assertEqual(b'pm install -r' in service, key == 'install')
                    for length in [4096, 4]:
                        self.assertEqual(self.read('WRTE', stream, 10), b'\x01' * length)
                        self.send('OKAY', 10, stream)
                if stream == 7 + len(tools):
                    self.send('WRTE', 10, stream, PNG, corrupt=True)
                    break
                cpu = 'cpu 1 0 0 3 0' if stream == 3 else 'cpu 2 0 0 6 0'
                stats = f'M6\n7\nfw\nserial\n{cpu}\nMemTotal: 1000 kB\nMemAvailable: 300 kB\ndisk 1000 800 200 80% /data\n'
                data = PNG if key == 'capture' else stats.encode()
                if key in tools:
                    parts = (tools[key][1][:1], tools[key][1][1:])
                elif key.startswith('video'):
                    size = 1 if key == 'video' else 23
                    parts = [VIDEO[i:i+size] for i in range(0, len(VIDEO), size)]
                else:
                    parts = (data[:5], data[5:])
                for part in parts:
                    self.send('WRTE', 10, stream, part)
                    self.read('OKAY', stream, 10)
                self.send('CLSE', 10, stream)
                self.read('CLSE', stream, 10)
            self.assertEqual(self.proc.wait(5), 0)
