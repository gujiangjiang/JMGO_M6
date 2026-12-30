#import "JMCapture.h"
#include <assert.h>

// Simulate adbd entirely in memory, including short reads and user approval.
@interface FakeCapture : JMCapture <JMIdentity>
@property (nonatomic, strong) NSMutableData *inbox;
@property (nonatomic, strong) NSMutableArray *sent;
@end
@implementation FakeCapture
- (BOOL)connectIP:(NSString *)ip port:(uint16_t)port { return port == 5555; }
- (NSData *)signature:(NSData *)token { return [NSMutableData dataWithLength:256]; }
- (NSData *)publicMessage { return [NSData dataWithBytes:"test" length:5]; }
- (BOOL)send:(NSData *)packet { [_sent addObject:packet]; return YES; }
- (NSData *)receiveUpTo:(NSUInteger)limit until:(NSTimeInterval)end {
    NSRange range = NSMakeRange(0, MIN(3,MIN(limit,_inbox.length)));
    NSData *data = [_inbox subdataWithRange:range];
    [_inbox replaceBytesInRange:range withBytes:NULL length:0];
    return data;
}
- (void)put:(const char *)name a:(uint32_t)a b:(uint32_t)b data:(NSData *)data {
    uint32_t packet[] = {0,a,b,(uint32_t)data.length,0,0};
    memcpy(packet,name,4); packet[5] = ~packet[0];
    for (NSUInteger i=0; i<data.length; i++) packet[4] += ((const uint8_t *)data.bytes)[i];
    [_inbox appendBytes:packet length:24];
    if (data) [_inbox appendData:data];
}
@end

void testCapture(void) {
    // Serialization fixture with predictable little-endian wire fields, no actual key material.
    uint8_t der[270] = {48,130,1,10,2,130,1,1,0};
    memset(der+9, 0xff, 256);
    memcpy(der+265,"\2\3\1\0\1",5);
    NSData *msg = JMAndroidPublicKey([NSData dataWithBytes:der length:sizeof der]);
    assert(msg.length == 714 && !memcmp((const char *)msg.bytes+700," jmgo@classic",14));
    NSData *blob = [[NSData alloc] initWithBase64EncodedData:[msg subdataWithRange:NSMakeRange(0,700)] options:0];
    const uint32_t *wire = blob.bytes;
    assert(blob.length == 524 && wire[0] == 64 && wire[1] == 1 && wire[66] == 1 && wire[130] == 65537);
    assert(!JMAndroidPublicKey([NSData data]));
    NSData *png = [[NSData alloc] initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=" options:0];
    for (int scenario = 0; scenario < 6; scenario++) {
        FakeCapture *request = [FakeCapture new];
        request.inbox = [NSMutableData data]; request.sent = [NSMutableArray array];
        __block BOOL approved = NO;
        request.needsApproval = ^{ approved = YES; };
        for (int n=0; n<MIN(scenario,2); n++) [request put:"AUTH" a:1 b:0 data:[NSMutableData dataWithLength:20]];
        [request put:"CNXN" a:1 b:4096 data:nil];
        [request put:"OKAY" a:5 b:1 data:nil];
        [request put:"WRTE" a:5 b:1 data:[png subdataWithRange:NSMakeRange(0,9)]];
        if (scenario != 3) [request put:"WRTE" a:5 b:1 data:[png subdataWithRange:NSMakeRange(9,png.length-9)]];
        [request put:"CLSE" a:5 b:scenario == 4 ? 2 : 1 data:nil];
        if (scenario == 5) ((uint8_t *)request.inbox.mutableBytes)[16] ^= 1;
        NSData *image = [request capture:@"127.0.0.1" identity:request];
        if (scenario >= 3) { assert(!image); continue; }
        assert([image isEqual:png] && approved == (scenario == 2));
        assert(request.sent.count == (NSUInteger)scenario+5);
        NSData *open = request.sent[1+scenario];
        assert(!memcmp(open.bytes,"OPEN",4) && !strcmp((const char *)open.bytes+24,"exec:screencap -p 2>/dev/null"));
        assert(!memcmp([request.sent.lastObject bytes],"CLSE",4));
    }
}
