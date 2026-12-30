#import "JMDialArt.h"
#import <ImageIO/ImageIO.h>
#include <assert.h>

static NSData *render(CGFloat diameter, NSUInteger scale, JMKey key) {
    size_t size=(size_t)diameter*scale;
    NSMutableData *pixels=[NSMutableData dataWithLength:size*size*4];
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(pixels.mutableBytes,size,size,8,size*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space); assert(ctx);
    CGContextTranslateCTM(ctx,0,size); CGContextScaleCTM(ctx,scale,-(CGFloat)scale);
    CGContextSetRGBFillColor(ctx,0x34/255.0,0x37/255.0,0x3b/255.0,1);
    CGContextFillRect(ctx,CGRectMake(0,0,diameter,diameter));
    JMDrawDial(ctx,CGRectMake(0,0,diameter,diameter),key);
    NSString *folder=[NSProcessInfo processInfo].environment[@"JM_VISUAL_DIR"];
    if (folder.length && diameter==200 && scale==2) {
        assert([[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *state=key==JMUp ? @"up" : key==JMRight ? @"right" : key==JMDown ? @"down" : key==JMLeft ? @"left" : key==JMOK ? @"ok" : @"idle";
        NSString *name=[NSString stringWithFormat:@"dial-%@.png",state];
        NSURL *url=[NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
        CGImageDestinationRef dest=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("public.png"),1,NULL);
        CGImageRef image=CGBitmapContextCreateImage(ctx); assert(dest && image);
        CGImageDestinationAddImage(dest,image,NULL); assert(CGImageDestinationFinalize(dest));
        CFRelease(dest); CGImageRelease(image);
    }
    CGContextRelease(ctx); return pixels;
}
void testDialArt(void) {
    const JMKey keys[]={JMUp,JMRight,JMDown,JMLeft,JMOK};
    const CGPoint points[]={{100,18},{182,100},{100,182},{18,100},{100,100}};
    CGRect bounds=CGRectMake(0,0,200,200);
    for (int i=0;i<5;i++) assert(JMDialKeyAtPoint(bounds,points[i])==keys[i]);
    assert(!JMDialKeyAtPoint(bounds,CGPointMake(0,0)));
    assert(!JMDialKeyAtPoint(bounds,CGPointMake(100,3)));
    assert(!JMDialKeyAtPoint(CGRectZero,CGPointZero));
    const CGFloat sizes[]={150,200,400};
    for (unsigned s=0;s<3;s++) for (NSUInteger scale=1;scale<=2;scale++) {
        CGFloat diameter=sizes[s]; NSUInteger width=(NSUInteger)diameter*scale;
        NSData *idle=render(diameter,scale,0); const uint8_t *up=idle.bytes;
        // The top cap must be opaque and distinct from the remote's dark metal backdrop.
        NSUInteger sample=((NSUInteger)(diameter*0.24)*scale*width+(NSUInteger)(diameter*0.5)*scale)*4;
        assert(up[sample]>85 && up[sample+1]>90 && up[sample+2]>95 && up[sample+3]==255);
        for (int i=0;i<5;i++) {
            NSData *pressed=render(diameter,scale,keys[i]); const uint8_t *down=pressed.bytes;
            NSUInteger changed=0;
            for (NSUInteger p=0;p<idle.length;p+=4) {
                if (memcmp(up+p,down+p,3)) changed++;
                assert(down[p+3]==255);
            }
            assert(changed>diameter*diameter*scale*scale*0.02);
            assert(changed<diameter*diameter*scale*scale*0.3);
        }
        assert([idle isEqual:render(diameter,scale,0)]); // releasing restores the exact artwork
    }
    puts("Dial artwork: all five keys change, opaque top cap, hit zones and release passed (1x/2x)");
}
