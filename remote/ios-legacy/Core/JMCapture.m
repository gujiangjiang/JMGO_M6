#import "JMCapture.h"

// Android 7 ADB protocol v1: little-endian words, sum of bytes, no delayed ACKs.
typedef struct { uint32_t command, a, b, size, sum, magic; } Packet;
static uint32_t code(const char name[4]) {
    uint32_t value;
    memcpy(&value, name, sizeof(value));
    return value; // all supported targets are little-endian
}
static uint32_t checksum(NSData *body) {
    const uint8_t *p = body.bytes;
    uint32_t sum = 0;
    for (NSUInteger i = 0; i < body.length; i++) sum += p[i];
    return sum;
}
static BOOL validPNG(NSData *data) {
    const uint8_t *p = data.bytes;
    if (data.length < 45 || memcmp(p,"\x89PNG\r\n\x1a\n\0\0\0\rIHDR",16) ||
        memcmp(p+data.length-12,"\0\0\0\0IEND\xae\x42\x60\x82",12)) return NO;
    uint32_t size[2]; memcpy(size,p+16,8);
    uint32_t w = CFSwapInt32BigToHost(size[0]), h = CFSwapInt32BigToHost(size[1]);
    return w && h && w <= 4096 && h <= 4096 && w*h <= 4096*2160;
}

@implementation JMCapture {
    Packet _packet;
    NSData *_body;
}
- (BOOL)write:(const char *)name a:(uint32_t)a b:(uint32_t)b body:(NSData *)body {
    Packet packet = {code(name),a,b,(uint32_t)body.length,checksum(body),~code(name)};
    NSMutableData *data = [NSMutableData dataWithBytes:&packet length:sizeof packet];
    if (body) [data appendData:body];
    return [self send:data];
}
- (NSData *)read:(NSUInteger)count until:(NSTimeInterval)end {
    NSMutableData *data = [NSMutableData dataWithCapacity:count];
    while (data.length < count) {
        NSData *part = [self receiveUpTo:count-data.length until:end];
        if (!part.length) return nil;
        [data appendData:part];
    }
    return data;
}
- (BOOL)next:(NSTimeInterval)end {
    NSData *header = [self read:sizeof(Packet) until:end];
    if (!header) return NO;
    [header getBytes:&_packet length:sizeof(Packet)];
    if (_packet.magic != ~_packet.command || _packet.size > 4096) return NO;
    _body = [self read:_packet.size until:end];
    return _body && checksum(_body) == _packet.sum;
}
- (BOOL)authorize:(id<JMIdentity>)identity {
    NSData *banner = [NSData dataWithBytes:"host::" length:7];
    if (![self write:"CNXN" a:0x01000000 b:4096 body:banner] || ![self next:JMNow()+5]) return NO;
    if (_packet.command == code("CNXN")) return YES;
    _problem = @"ADB 授权失败，请检查投影仪上的调试授权。";
    if (_packet.command != code("AUTH") || _packet.a != 1 || _body.length != 20) return NO;
    NSData *signature = [identity signature:_body];
    if (signature.length != 256) { _problem = @"无法使用本机钥匙串，请检查签名和设备解锁状态。"; return NO; }
    if (![self write:"AUTH" a:2 b:0 body:signature] || ![self next:JMNow()+5]) return NO;
    if (_packet.command == code("CNXN")) return YES;
    if (_packet.command != code("AUTH") || _packet.a != 1 || _body.length != 20) return NO;
    NSData *pub = [identity publicMessage];
    if (!pub) { _problem = @"无法读取本机 ADB 公钥。"; return NO; }
    if (![self write:"AUTH" a:3 b:0 body:pub]) return NO;
    if (_needsApproval) _needsApproval();
    return [self next:JMNow()+45] && _packet.command == code("CNXN");
}
- (NSData *)capture:(NSString *)ip identity:(id<JMIdentity>)identity {
    _problem = @"无法连接 ADB，请确认已开启网络调试（5555）。";
    if (![self connectIP:ip port:5555] || ![self authorize:identity]) return nil;
    _problem = @"截图失败或数据不完整，请重试。";
    static const char service[] = "exec:screencap -p 2>/dev/null";
    NSData *command = [NSData dataWithBytes:service length:sizeof service];
    if (![self write:"OPEN" a:1 b:0 body:command] || ![self next:JMNow()+10] ||
        _packet.command != code("OKAY") || _packet.b != 1 || !_packet.a) return nil;
    uint32_t remote = _packet.a;
    NSTimeInterval deadline = JMNow()+60;
    NSMutableData *png = [NSMutableData data];
    while (!self.cancelled) @autoreleasepool {
        if (![self next:deadline] || _packet.a != remote || _packet.b != 1) return nil;
        if (_packet.command == code("CLSE")) {
            [self write:"CLSE" a:1 b:remote body:nil];
            return validPNG(png) ? png : nil;
        }
        if (_packet.command != code("WRTE") || !_body.length || png.length+_body.length > 8*1024*1024) return nil;
        [png appendData:_body];
        if (![self write:"OKAY" a:1 b:remote body:nil]) return nil;
    }
    return nil;
}
@end
