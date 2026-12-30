#import "JMAnymote.h"

// Anymote wire fields: docs/remote-control.md §4. Negative int32 uses ten bytes.
static void number(NSMutableData *data, uint64_t value) {
    uint8_t buf[10]; unsigned count = 0;
    do {
        buf[count++] = (value & 127) | (value >= 128 ? 128 : 0);
        value >>= 7;
    } while (value);
    [data appendBytes:buf length:count];
}

static NSData *field(unsigned index, NSData *value) {
    NSMutableData *data = [NSMutableData data];
    if (index) number(data, index * 8 + 2);
    number(data, value.length);
    [data appendData:value];
    return data;
}

static NSData *request(unsigned index, NSData *value) {
    return field(0, field(2, field(index, value)));
}

static NSData *pair(unsigned index, int32_t x, int32_t y) {
    NSMutableData *data = [NSMutableData data];
    number(data, 8); number(data, x);
    number(data, 16); number(data, y);
    return request(index, data);
}

NSData *JMKeyFrame(JMKey key, BOOL down) {
    switch (key) {
        case JMHome: case JMBack: case JMUp: case JMDown: case JMLeft: case JMRight:
        case JMOK: case JMLouder: case JMQuieter: case JMPower: case JMMenu:
        case JMSettings: case JMMouse: case JMNut: case JM3D: case JMMute:
            return pair(1, (int32_t)key, down ? 1 : 0);
        default: return nil;
    }
}

NSData *JMTextFrame(NSString *text) {
    NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (!utf8.length || utf8.length > 4096) return nil;
    NSMutableData *data = [field(1, [@"input_method" dataUsingEncoding:NSUTF8StringEncoding]) mutableCopy];
    [data appendData:field(2, utf8)];
    return request(4, data);
}

NSData *JMMoveFrame(int32_t dx, int32_t dy) { return pair(2, dx, dy); }
NSData *JMPingFrame(void) { return request(6, field(1, [NSData data])); }

// 1: complete, 0: waiting for more bytes, -1: invalid.
static int readNumber(const uint8_t **cursor, const uint8_t *end, uint64_t *result) {
    *result = 0;
    for (int shift = 0; shift <= 63; shift += 7) {
        if (*cursor == end) return 0;
        uint8_t b = *(*cursor)++;
        if (shift == 63 && b > 1) return -1;
        *result |= (uint64_t)(b & 127) << shift;
        if (b < 128) return 1;
    }
    return -1;
}

static NSDictionary *fields(NSData *data) {
    const uint8_t *p = data.bytes, *end = p + data.length;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    while (p < end) {
        uint64_t key, size;
        if (readNumber(&p, end, &key) != 1 || key < 8 || key > UINT32_MAX) return nil;
        switch (key & 7) {
            case 0: if (readNumber(&p, end, &size) != 1) return nil; continue;
            case 1: size = 8; break;
            case 2: if (readNumber(&p, end, &size) != 1) return nil; break;
            case 5: size = 4; break;
            default: return nil;
        }
        if (size > (uint64_t)(end - p)) return nil;
        if ((key & 7) == 2) values[@(key >> 3)] = [NSData dataWithBytes:p length:(NSUInteger)size];
        p += size;
    }
    return values;
}

@implementation JMDecoder {
    NSMutableData *_pending;
}
- (NSArray *)append:(NSData *)bytes {
    if (!_pending) _pending = [NSMutableData data];
    [_pending appendData:bytes];
    NSMutableArray *messages = [NSMutableArray array];
    const uint8_t *start = _pending.bytes, *p = start, *end = start + _pending.length;
    while (p < end) {
        const uint8_t *body = p;
        uint64_t size;
        int state = readNumber(&body, end, &size);
        if (state < 0 || body - p > 5 || size > 65536) return nil;
        if (!state || size > (uint64_t)(end - body)) break;
        if (!size) return nil;
        NSDictionary *frame = fields([NSData dataWithBytes:body length:(NSUInteger)size]);
        if (!frame) return nil;
        if (frame[@3]) {
            NSDictionary *response = fields(frame[@3]);
            if (!response) return nil;
            if (response[@1]) {
                NSDictionary *push = fields(response[@1]);
                if (!push[@1]) return nil;
                NSString *type = [[NSString alloc] initWithData:push[@1] encoding:NSUTF8StringEncoding];
                NSString *value = [[NSString alloc] initWithData:push[@2] ?: [NSData data] encoding:NSUTF8StringEncoding];
                if (!type || !value) return nil;
                [messages addObject:@[type, value]];
            } else if (response[@3]) [messages addObject:@[@"pong", @""]];
        }
        p = body + size;
    }
    if (p != start) [_pending replaceBytesInRange:NSMakeRange(0, p - start) withBytes:NULL length:0];
    return messages;
}
@end
