#import "JMCapture.h"

static BOOL validPNG(NSData *data) {
    const uint8_t *p = data.bytes;
    if (data.length < 45 || memcmp(p,"\x89PNG\r\n\x1a\n\0\0\0\rIHDR",16) ||
        memcmp(p+data.length-12,"\0\0\0\0IEND\xae\x42\x60\x82",12)) return NO;
    uint32_t size[2]; memcpy(size,p+16,8);
    uint32_t w = CFSwapInt32BigToHost(size[0]), h = CFSwapInt32BigToHost(size[1]);
    return w && h && w <= 4096 && h <= 4096 && w*h <= 4096*2160;
}
@implementation JMCapture
- (NSData *)capture:(NSString *)ip identity:(id<JMIdentity>)identity {
    if (![self open:@"exec:screencap -p 2>/dev/null" ip:ip identity:identity]) return nil;
    NSData *png = [self collect:8*1024*1024 timeout:60];
    if (validPNG(png)) return png;
    self.problem = @"截图失败或图片不完整，请重试。";
    return nil;
}
@end
