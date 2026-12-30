#import "JMLogBuffer.h"

@implementation JMLogBuffer {
    NSMutableData *_bytes;
}
- (instancetype)init { if ((self=[super init])) _bytes=[NSMutableData data]; return self; }
- (void)append:(NSData *)chunk {
    @synchronized (self) {
        const NSUInteger limit=128*1024;
        BOOL cropped=chunk.length>limit;
        if (cropped) chunk=[chunk subdataWithRange:NSMakeRange(chunk.length-limit,limit)];
        [_bytes appendData:chunk];
        if (_bytes.length<=limit && !cropped) return;
        const uint8_t *p=_bytes.bytes; NSUInteger cut=_bytes.length-limit;
        // Prefer whole lines. A huge unterminated line is still strictly bounded.
        NSUInteger line=cut; while (line<_bytes.length && p[line]!='\n') line++;
        if (line<_bytes.length) cut=line+1;
        else while (cut<_bytes.length && (p[cut]&0xc0)==0x80) cut++;
        [_bytes replaceBytesInRange:NSMakeRange(0,cut) withBytes:NULL length:0];
    }
}
- (void)clear { @synchronized (self) { [_bytes setLength:0]; } }
- (NSString *)snapshot {
    NSData *copy; @synchronized (self) { copy=[_bytes copy]; }
    // Do not display a half UTF-8 code point at a socket-packet boundary.
    for (NSUInteger tail=0;tail<=3 && tail<=copy.length;tail++) {
        NSString *s=[[NSString alloc] initWithBytes:copy.bytes length:copy.length-tail encoding:NSUTF8StringEncoding];
        if (s) return s;
    }
    return [[NSString alloc] initWithData:copy encoding:NSISOLatin1StringEncoding] ?: @"";
}
@end
