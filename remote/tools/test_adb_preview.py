"""离线回归：python3 -B -m unittest remote.tools.test_adb_preview，不需要连接设备。"""
import http.client
import subprocess
import threading
import unittest
from unittest.mock import patch

from . import adb_preview as relay


class PreviewTests(unittest.TestCase):
    def setUp(self):
        server = relay.HTTPServer(('127.0.0.1', 0), relay.Preview)
        server.phone, server.serial, server.token = '127.0.0.1', 'demo', 'a' * 16
        self.server = server
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        threading.Thread(target=server.serve_forever, args=(0.02,), daemon=True).start()

    def request(self, path, token=None):
        connection = http.client.HTTPConnection(*self.server.server_address, timeout=2)
        try:
            connection.request('GET', path, headers={'X-Pin': token or self.server.token})
            result = connection.getresponse()
            return result.status, result.read(), result.getheader('Cache-Control')
        finally:
            connection.close()

    @patch.object(relay, 'capture')
    def test_access(self, capture):
        self.assertEqual(self.request('/screenshot', 'wrong')[0], 403)
        self.assertEqual(self.request('/info')[0], 404)
        self.server.phone = '127.0.0.2'
        self.assertEqual(self.request('/screenshot')[0], 403)
        capture.assert_not_called()

    @patch.object(subprocess, 'run')
    def test_capture(self, run):
        frame = b'\x89PNG\r\n\x1a\nmock'
        run.return_value.stdout = frame
        for path in ('/screenshot', '/screenshot?preview=1'):
            self.assertEqual(self.request(path), (200, frame, 'no-store'))
            run.assert_called_with(['adb', '-s', 'demo', 'exec-out', 'screencap', '-p'],
                                   stdout=subprocess.PIPE, timeout=6, check=True)
        run.return_value.stdout = b'no image'
        self.assertEqual(self.request('/screenshot')[0], 503)
        run.side_effect = subprocess.TimeoutExpired('adb', 6)
        self.assertEqual(self.request('/screenshot')[0], 503)
