#import "JMADB.h"

const NSUInteger JMTransferLimit = 32*1024*1024;
typedef struct { uint32_t command, a, b, size, sum, magic; } Packet;
static uint32_t code(const char name[4]) { uint32_t value; memcpy(&value,name,4); return value; }
static uint32_t checksum(NSData *body) {
    uint32_t sum = 0; const uint8_t *p = body.bytes;
    for (NSUInteger i=0; i<body.length; i++) sum += p[i];
    return sum;
}
NSString *JMQuote(NSString *s) {
    if (!s || [s rangeOfString:[NSString stringWithFormat:@"%C",(unichar)0]].location != NSNotFound) return nil;
    return [NSString stringWithFormat:@"'%@'",[s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}
BOOL JMStoragePath(NSString *path, BOOL root) {
    if (!JMQuote(path) || [path lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 1000) return NO;
    if ([path isEqual:@"/sdcard"]) return root;
    if (![path hasPrefix:@"/sdcard/"] || [path hasSuffix:@"/"]) return NO;
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        if ([part isEqual:@"."] || [part isEqual:@".."]) return NO;
    }
    return [path rangeOfString:@"//"].location == NSNotFound;
}
BOOL JMPackageID(NSString *s) {
    if (!s.length || s.length > 255 || [s rangeOfString:@"."].location == NSNotFound) return NO;
    NSCharacterSet *set = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_."];
    return [s rangeOfCharacterFromSet:[set invertedSet]].location == NSNotFound;
}

@implementation JMADB {
    Packet _packet;
    NSData *_body;
    uint32_t _remote;
    NSMutableData *_pending;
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
    _problem = @"ADB 授权失败，请在投影仪上确认调试授权。";
    if (_packet.command != code("AUTH") || _packet.a != 1 || _body.length != 20) return NO;
    NSData *signature = [identity signature:_body];
    if (signature.length != 256) { _problem = @"无法使用本机钥匙串，请检查签名及解锁状态。"; return NO; }
    if (![self write:"AUTH" a:2 b:0 body:signature] || ![self next:JMNow()+5]) return NO;
    if (_packet.command == code("CNXN")) return YES;
    if (_packet.command != code("AUTH") || _packet.a != 1 || _body.length != 20) return NO;
    NSData *pub = [identity publicMessage];
    if (!pub || ![self write:"AUTH" a:3 b:0 body:pub]) return NO;
    if (_needsApproval) _needsApproval();
    return [self next:JMNow()+45] && _packet.command == code("CNXN");
}
- (BOOL)open:(NSString *)service ip:(NSString *)ip identity:(id<JMIdentity>)identity {
    _problem = @"无法连接 ADB 5555，请检查同一 Wi-Fi、网络调试及授权。";
    if (!service.length || service.length > 4000 || !JMQuote(service) ||
        ![self connectIP:ip port:5555] || ![self authorize:identity]) return NO;
    _problem = @"ADB 服务失败、连接断开或超时，请重试。";
    NSData *command = [service dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *message = [command mutableCopy]; uint8_t zero = 0;
    [message appendBytes:&zero length:1];
    if (message.length > 4096 || ![self write:"OPEN" a:1 b:0 body:message] || ![self next:JMNow()+10] ||
        _packet.command != code("OKAY") || _packet.b != 1 || !_packet.a) return NO;
    _remote = _packet.a; _pending = [NSMutableData data];
    return YES;
}
- (BOOL)validStream { return _packet.a == _remote && _packet.b == 1; }
- (NSData *)readChunkUntil:(NSTimeInterval)deadline {
    if (_pending.length) { NSData *data = [_pending copy]; [_pending setLength:0]; return data; }
    if (_ended || self.cancelled) return nil;
    if (![self next:deadline] || ![self validStream]) return nil;
    if (_packet.command == code("CLSE")) {
        _ended = YES;
        [self write:"CLSE" a:1 b:_remote body:nil];
        return nil;
    }
    if (_packet.command != code("WRTE") || !_body.length || ![self write:"OKAY" a:1 b:_remote body:nil]) return nil;
    return _body;
}
- (NSData *)readExact:(NSUInteger)count until:(NSTimeInterval)deadline {
    if (count > 65536) return nil;
    NSMutableData *data = [NSMutableData dataWithCapacity:count];
    while (data.length < count) {
        NSData *chunk = [self readChunkUntil:deadline];
        if (!chunk) return nil;
        NSUInteger n = MIN(chunk.length,count-data.length);
        [data appendBytes:chunk.bytes length:n];
        if (n < chunk.length) [_pending appendData:[chunk subdataWithRange:NSMakeRange(n,chunk.length-n)]];
    }
    return data;
}
- (BOOL)writeStream:(NSData *)data {
    for (NSUInteger at=0; at<data.length; at+=4096) {
        NSData *part = [data subdataWithRange:NSMakeRange(at,MIN(4096,data.length-at))];
        if (![self write:"WRTE" a:1 b:_remote body:part]) return NO;
        NSTimeInterval end = JMNow()+10;
        for (;;) {
            if (![self next:end] || ![self validStream]) return NO;
            if (_packet.command == code("OKAY")) break;
            if (_packet.command != code("WRTE") || _pending.length+_body.length > 65536 ||
                ![self write:"OKAY" a:1 b:_remote body:nil]) return NO;
            [_pending appendData:_body];
        }
    }
    return YES;
}
- (NSData *)collect:(NSUInteger)limit timeout:(NSTimeInterval)timeout {
    NSTimeInterval end = JMNow()+timeout;
    NSMutableData *data = [NSMutableData data];
    for (;;) {
        NSData *chunk = [self readChunkUntil:end];
        if (!chunk) return _ended && !self.cancelled ? data : nil;
        if (data.length+chunk.length > limit) { _problem = @"结果超过显示上限，请缩小范围。"; return nil; }
        [data appendData:chunk];
    }
}
- (NSString *)execute:(NSString *)command ip:(NSString *)ip identity:(id<JMIdentity>)identity {
    if (!command.length) return nil;
    NSString *service = [NSString stringWithFormat:@"exec:%@\nrc=$?\nprintf '\\nJMGO_EXIT=%%d\\n' \"$rc\"",command];
    if (![self open:service ip:ip identity:identity]) return nil;
    NSData *data = [self collect:2*1024*1024 timeout:120];
    NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (![text hasSuffix:@"\nJMGO_EXIT=0\n"]) {
        if (text.length) _problem = [text substringToIndex:MIN((NSUInteger)1200,text.length)];
        return nil;
    }
    return [text substringToIndex:text.length-13];
}
@end
