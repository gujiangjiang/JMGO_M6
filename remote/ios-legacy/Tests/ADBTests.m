#import "JMADB.h"
#include <assert.h>

@interface WireADB : JMADB <JMIdentity>
@property (nonatomic, strong) NSMutableData *wire;
@property (nonatomic, strong) NSMutableArray *sent;
@end
@implementation WireADB
- (instancetype)init { if ((self=[super init])) { _wire=[NSMutableData data]; _sent=[NSMutableArray array]; } return self; }
- (BOOL)connectIP:(NSString *)ip port:(uint16_t)port { return port==5555; }
- (NSData *)signature:(NSData *)token { return nil; }
- (NSData *)publicMessage { return nil; }
- (BOOL)send:(NSData *)data { [_sent addObject:data]; return !self.cancelled; }
- (NSData *)receiveUpTo:(NSUInteger)limit until:(NSTimeInterval)end {
    NSUInteger n = MIN(MIN(limit,_wire.length),7);
    NSData *data = [_wire subdataWithRange:NSMakeRange(0,n)];
    [_wire replaceBytesInRange:NSMakeRange(0,n) withBytes:NULL length:0]; return data;
}
- (void)packet:(const char *)cmd body:(NSData *)body {
    uint32_t h[] = {0,9,1,(uint32_t)body.length,0,0}; memcpy(h,cmd,4); h[5]=~h[0];
    for (NSUInteger i=0;i<body.length;i++) h[4]+=((const uint8_t *)body.bytes)[i];
    [_wire appendBytes:h length:24]; if (body) [_wire appendData:body];
}
- (void)start { [self packet:"CNXN" body:nil]; [self packet:"OKAY" body:nil]; }
- (void)text:(NSString *)s { [self packet:"WRTE" body:[s dataUsingEncoding:NSUTF8StringEncoding]]; [self packet:"CLSE" body:nil]; }
@end
static NSData *syncFrame(const char *name, uint32_t value, NSData *body) {
    NSMutableData *data = [NSMutableData dataWithBytes:name length:4]; [data appendBytes:&value length:4];
    if (body) [data appendData:body]; return data;
}
void testADB(void) {
    assert([JMQuote(@"a'b;中") isEqual:@"'a'\\''b;中'"]);
    assert(!JMQuote([NSString stringWithFormat:@"a%Cb",(unichar)0]));
    assert(JMStoragePath(@"/sdcard",YES) && !JMStoragePath(@"/sdcard",NO));
    assert(JMStoragePath(@"/sdcard/中 文/a'b",NO));
    for (NSString *p in @[@"/system/a",@"/sdcard/../system",@"/sdcard//a",@"/sdcard/./a",@"/sdcard/"]) assert(!JMStoragePath(p,NO));
    assert(JMPackageID(@"com.example.app") && !JMPackageID(@"com.x;reboot") && !JMPackageID(@""));
    for (int failure=0;failure<3;failure++) {
        WireADB *adb = [WireADB new]; [adb start];
        [adb text:failure==0 ? @"hello\nJMGO_EXIT=0\n" : failure==1 ? @"error\nJMGO_EXIT=1\n" : @"hello"];
        NSString *s = [adb execute:@"printf hello" ip:@"127.0.0.1" identity:adb];
        assert(failure==0 ? [s isEqual:@"hello"] : s==nil);
    }
    WireADB *dir = [WireADB new]; [dir start]; [dir packet:"OKAY" body:nil];
    NSString *name = @"中 文\nfile.txt"; NSData *utf8 = [name dataUsingEncoding:NSUTF8StringEncoding];
    uint32_t tail[] = {3,123,(uint32_t)utf8.length};
    NSMutableData *dent = [syncFrame("DENT",0100644,[NSData dataWithBytes:tail length:12]) mutableCopy];
    [dent appendData:utf8]; uint32_t zeros[3]={0};
    [dent appendData:syncFrame("DONE",0,[NSData dataWithBytes:zeros length:12])];
    // Split SYNC headers across ADB packets as well as socket short reads.
    [dir packet:"WRTE" body:[dent subdataWithRange:NSMakeRange(0,5)]];
    [dir packet:"WRTE" body:[dent subdataWithRange:NSMakeRange(5,dent.length-5)]];
    NSArray *list = [dir files:@"/sdcard" ip:@"127.0.0.1" identity:dir];
    assert(list.count==1 && [list[0][@"name"] isEqual:name] && [list[0][@"size"] intValue]==3);
    NSString *directory = [NSProcessInfo processInfo].environment[@"SANDBOX_WORK"] ?: NSTemporaryDirectory();
    NSString *temp = [directory stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    for (int truncated=0;truncated<2;truncated++) {
        WireADB *get = [WireADB new]; [get start]; [get packet:"OKAY" body:nil];
        NSData *bytes = [NSData dataWithBytes:"a\0b" length:3];
        NSMutableData *payload = [syncFrame("DATA",3,bytes) mutableCopy];
        if (!truncated) [payload appendData:syncFrame("DONE",0,nil)];
        [get packet:"WRTE" body:payload]; [get packet:"CLSE" body:nil];
        BOOL ok = [get download:@"/sdcard/a" to:temp ip:@"127.0.0.1" identity:get];
        assert(ok != truncated);
        assert(truncated ? ![[NSFileManager defaultManager] fileExistsAtPath:temp] : [[NSData dataWithContentsOfFile:temp] isEqual:bytes]);
        [[NSFileManager defaultManager] removeItemAtPath:temp error:NULL];
    }
    assert([[@"abc" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:temp atomically:NO]);
    for (int exists=0;exists<2;exists++) {
        WireADB *put = [WireADB new]; [put start]; [put packet:"OKAY" body:nil];
        uint32_t stat[2]={0}; [put packet:"WRTE" body:syncFrame("STAT",exists ? 0100644 : 0,[NSData dataWithBytes:stat length:8])];
        for (int i=0;i<3;i++) [put packet:"OKAY" body:nil]; // SEND, DATA, DONE
        [put packet:"WRTE" body:syncFrame("OKAY",0,nil)];
        BOOL uploaded = [put upload:temp to:@"/sdcard/a" ip:@"127.0.0.1" identity:put];
        assert(uploaded == !exists);
    }
    [[NSFileManager defaultManager] removeItemAtPath:temp error:NULL];
    WireADB *limited = [WireADB new]; [limited start]; [limited text:@"too long"];
    assert([limited open:@"exec:printf test" ip:@"127.0.0.1" identity:limited] && ![limited collect:2 timeout:5]);
}
