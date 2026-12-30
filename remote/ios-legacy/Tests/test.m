#import "JMRemote.h"
#import "JMDevices.h"
#import "JMLayout.h"
#include <assert.h>
void testCapture(void);
void testADB(void);
void testToolModels(void);
void testDialArt(void);
void testPickerLayout(void);
void testLoopback(void);

static NSString *hex(NSData *data) {
    NSMutableString *s = [NSMutableString string];
    const uint8_t *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) [s appendFormat:@"%02x", bytes[i]];
    return s;
}

static void testFrames(void) {
    assert([hex(JMKeyFrame(JMHome, YES)) isEqual:@"0812060a0408031001"]);
    assert([hex(JMKeyFrame(JMMute, NO)) isEqual:@"0912070a0508d90f1000"]);
    assert(!JMKeyFrame(164, YES) && !JMTextFrame(@""));
    assert([hex(JMTextFrame(@"中")) isEqual:@"17121522130a0c696e7075745f6d6574686f641203e4b8ad"]);
    assert([hex(JMPingFrame()) isEqual:@"06120432020a00"]);
    NSData *json = [NSData dataWithContentsOfFile:@"../shared/spec/mouse.json"];
    NSDictionary *spec = [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
    assert([spec[@"button"] intValue] == JMMouse);
    for (NSDictionary *v in spec[@"vectors"])
        assert([hex(JMMoveFrame([v[@"dx"] intValue], [v[@"dy"] intValue])) isEqual:v[@"hex"]]);

    const uint8_t bytes[] = {17,26,15,10,13,10,6,'v','o','l','u','m','e',18,3,'1','0','0',4,26,2,26,0};
    for (size_t n = 0; n <= sizeof bytes; n++) {
        JMDecoder *decoder = [JMDecoder new];
        NSArray *first = [decoder append:[NSData dataWithBytes:bytes length:n]];
        NSArray *last = [decoder append:[NSData dataWithBytes:bytes+n length:sizeof bytes-n]];
        assert(([[first arrayByAddingObjectsFromArray:last] isEqual:@[@[@"volume", @"100"], @[@"pong", @""]]]));
    }
    assert(![[JMDecoder new] append:[NSData dataWithBytes:"\0" length:1]]);
    assert(![[JMDecoder new] append:[NSData dataWithBytes:"\x80\x80\x08" length:3]]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        testFrames();
        testCapture();
        testADB();
        testToolModels();
        testDialArt();
        testPickerLayout();
        const CGSize screens[] = {{320,460},{320,548},{768,1004},{1024,748}};
        for (unsigned i = 0; i < 4; i++) {
            JMLayout layout = JMLayoutForSize(screens[i]);
            assert(layout.pad.size.height >= 150 && layout.keys.size.height/4 >= 44);
            assert(CGRectGetMaxY(layout.header) <= CGRectGetMinY(layout.modes));
            assert(CGRectGetMaxY(layout.modes) <= CGRectGetMinY(layout.pad));
            assert(!CGRectIntersectsRect(layout.pad, layout.keys));
            assert(CGRectContainsRect((CGRect){CGPointZero,screens[i]},layout.keys));
        }
        assert(![JMChannel validIP:@"1.2.3.256"] && ![JMChannel validIP:@"255.255.255.255"]);
        NSString *ip = @"192.168.0.39";
        NSDictionary *m6 = [JMDiscovery answer:@"_anymote._tcp  JmGO_M6 9000 mac SN123\n" ip:ip];
        assert([m6[@"ip"] isEqual:ip] && [m6[@"sn"] isEqual:@"SN123"]);
        assert(![JMDiscovery answer:@"m6 data 9005" ip:ip]);
        NSArray *saved = JMRemember(nil, m6);
        saved = JMRemember(saved, @{@"ip":ip});
        assert([saved[0][@"sn"] isEqual:@"SN123"]);
        saved = JMRemember(saved, @{@"ip":@"10.0.0.10", @"sn":@"sn123"});
        assert(saved.count == 1 && [saved[0][@"ip"] isEqual:@"10.0.0.10"]);
        puts("Classic core tests passed");
        if (argc == 2 && !strcmp(argv[1], "--loopback")) testLoopback();
    }
}
