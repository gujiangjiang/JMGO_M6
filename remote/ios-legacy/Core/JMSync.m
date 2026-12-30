#import "JMADB.h"

static uint32_t word(NSData *data, NSUInteger offset) {
    uint32_t n = 0; if (offset+4 <= data.length) memcpy(&n,(const uint8_t *)data.bytes+offset,4); return n;
}
static BOOL is(NSData *data, const char *name) { return data.length >= 4 && !memcmp(data.bytes,name,4); }

@implementation JMADB (Sync)
- (BOOL)sync:(const char *)name body:(NSData *)body value:(uint32_t)value {
    NSMutableData *frame = [NSMutableData dataWithBytes:name length:4];
    uint32_t size = body ? (uint32_t)body.length : value;
    [frame appendBytes:&size length:4];
    if (body) [frame appendData:body];
    return [self writeStream:frame];
}
- (BOOL)syncPath:(NSString *)path command:(const char *)name {
    return [self sync:name body:[path dataUsingEncoding:NSUTF8StringEncoding] value:0];
}
- (void)syncFailure:(NSData *)header until:(NSTimeInterval)end {
    if (is(header,"FAIL") && word(header,4) <= 4096) {
        NSData *data = [self readExact:word(header,4) until:end];
        NSString *message = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (message.length) self.problem = message;
    }
}
- (NSArray *)files:(NSString *)path ip:(NSString *)ip identity:(id<JMIdentity>)identity {
    if (!JMStoragePath(path,YES) || ![self open:@"sync:" ip:ip identity:identity] || ![self syncPath:path command:"LIST"]) return nil;
    NSTimeInterval end = JMNow()+30;
    NSMutableArray *files = [NSMutableArray array];
    // DENT and DONE both have 20-byte headers in SYNC v1.
    while (!self.cancelled) {
        NSData *header = [self readExact:8 until:end];
        if (is(header,"FAIL")) { [self syncFailure:header until:end]; return nil; }
        NSData *tail = [self readExact:12 until:end];
        if (!header || !tail) return nil;
        if (is(header,"DONE")) return files;
        if (!is(header,"DENT")) return nil;
        uint32_t mode = word(header,4), size = word(tail,0), time = word(tail,4), count = word(tail,8);
        if (!count || count > 255 || files.count >= 4096) { self.problem = @"目录过大或文件名不受支持。"; return nil; }
        NSData *data = [self readExact:count until:end];
        NSString *name = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (!name || !JMQuote(name) || [name rangeOfString:@"/"].location != NSNotFound) return nil;
        if ([name isEqual:@"."] || [name isEqual:@".."]) continue;
        uint32_t type = mode & 0170000;
        if (type != 0040000 && type != 0100000) continue; // no symlinks, devices or sockets
        [files addObject:@{@"name":name, @"dir":@(type == 0040000), @"size":@(size), @"time":@(time)}];
    }
    return nil;
}
- (BOOL)download:(NSString *)path to:(NSString *)local ip:(NSString *)ip identity:(id<JMIdentity>)identity {
    if (!JMStoragePath(path,NO) || ![self open:@"sync:" ip:ip identity:identity] || ![self syncPath:path command:"RECV"]) return NO;
    // Caller supplies a unique .part file; never overwrite a completed local file.
    if ([[NSFileManager defaultManager] fileExistsAtPath:local]) return NO;
    NSOutputStream *output = [NSOutputStream outputStreamToFileAtPath:local append:NO];
    [output open];
    BOOL success = NO;
    NSUInteger total = 0;
    NSTimeInterval end = JMNow()+180;
    while (!self.cancelled) @autoreleasepool {
        NSData *header = [self readExact:8 until:end];
        if (is(header,"DONE")) { success = YES; break; }
        if (!is(header,"DATA") || word(header,4) > 65536 || total+word(header,4) > JMTransferLimit) {
            [self syncFailure:header until:end]; break;
        }
        NSData *data = [self readExact:word(header,4) until:end];
        if (!data) break;
        NSUInteger at=0;
        while (at<data.length) {
            NSInteger n = [output write:(const uint8_t *)data.bytes+at maxLength:data.length-at];
            if (n<=0) break;
            at += n;
        }
        if (at != data.length) break;
        total += data.length;
    }
    [output close];
    if (!success) {
        [[NSFileManager defaultManager] removeItemAtPath:local error:NULL];
        self.problem = @"下载失败、超时或超过 32 MiB；不完整副本已清除。";
    }
    return success;
}
- (BOOL)upload:(NSString *)local to:(NSString *)path ip:(NSString *)ip identity:(id<JMIdentity>)identity {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:local error:NULL];
    if (!JMStoragePath(path,NO) || ![attrs[NSFileType] isEqual:NSFileTypeRegular] || [attrs[NSFileSize] unsignedLongLongValue] > JMTransferLimit ||
        ![self open:@"sync:" ip:ip identity:identity] || ![self syncPath:path command:"STAT"]) return NO;
    NSData *stat = [self readExact:16 until:JMNow()+10];
    if (!is(stat,"STAT") || word(stat,4)) { self.problem = @"目标已存在或无法检查，不会覆盖。"; return NO; }
    NSString *target = [path stringByAppendingString:@",33188"]; // S_IFREG | 0644
    if (![self syncPath:target command:"SEND"]) return NO;
    NSInputStream *input = [NSInputStream inputStreamWithFileAtPath:local]; [input open];
    uint8_t buffer[32768]; BOOL ok = YES; NSUInteger total = 0;
    NSTimeInterval end = JMNow()+180;
    for (;;) {
        NSInteger n = [input read:buffer maxLength:sizeof buffer];
        if (n < 0 || self.cancelled || JMNow() >= end) { ok = NO; break; }
        if (!n) break;
        total += n;
        if (total > JMTransferLimit || ![self sync:"DATA" body:[NSData dataWithBytes:buffer length:n] value:0]) { ok = NO; break; }
    }
    [input close];
    if (!ok || total != [attrs[NSFileSize] unsignedLongLongValue] ||
        ![self sync:"DONE" body:nil value:(uint32_t)[[NSDate date] timeIntervalSince1970]]) return NO;
    NSData *reply = [self readExact:8 until:JMNow()+15];
    if (!is(reply,"OKAY")) { [self syncFailure:reply until:JMNow()+5]; return NO; }
    return YES;
}
@end
