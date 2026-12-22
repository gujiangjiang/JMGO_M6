#!/usr/bin/env python3
"""只读画面中转：仅支持已授权、明确选中的 ADB 设备和单台手机。"""
import argparse
import hmac
import ipaddress
import secrets
import subprocess
from http.server import BaseHTTPRequestHandler, HTTPServer


def lan(value):
    ip = ipaddress.IPv4Address(value)
    if not any(ip in ipaddress.ip_network(n) for n in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '127.0.0.0/8')):
        raise argparse.ArgumentTypeError('请使用内网 IPv4 地址')
    return str(ip)


def capture(serial):
    result = subprocess.run(['adb', '-s', serial, 'exec-out', 'screencap', '-p'],
                            stdout=subprocess.PIPE, timeout=6, check=True)
    if not result.stdout.startswith(b'\x89PNG\r\n\x1a\n'):
        raise ValueError('无法获取 PNG')
    return result.stdout


class Preview(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(8)

    def do_GET(self):
        if self.client_address[0] != self.server.phone or not hmac.compare_digest(
                self.headers.get('X-Pin', '').encode(), self.server.token.encode()):
            self.send_error(403)
            return
        if self.path not in ('/screenshot', '/screenshot?preview=1'):
            self.send_error(404)
            return
        try:
            frame = capture(self.server.serial)
        except (OSError, ValueError, subprocess.SubprocessError):
            self.send_error(503, 'ADB capture unavailable')
            return
        self.send_response(200)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Type', 'image/png')
        self.send_header('Content-Length', str(len(frame)))
        self.end_headers()
        self.wfile.write(frame)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bind', type=lan, required=True, help='电脑局域网 IP')
    parser.add_argument('--phone', type=lan, required=True, help='允许访问的手机 IP')
    parser.add_argument('--serial', required=True, help='adb devices 中已授权的设备标识')
    args = parser.parse_args()
    with HTTPServer((args.bind, 9400), Preview) as server:
        server.serial = args.serial
        server.phone = args.phone
        server.token = secrets.token_hex(8)
        print(f'仅限可信局域网，HTTP 明文。地址 {args.bind}:9400  临时码 {server.token}  Ctrl+C 退出', flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
