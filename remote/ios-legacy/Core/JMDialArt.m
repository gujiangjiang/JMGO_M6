#import "JMDialArt.h"
#include <math.h>

static void color(CGContextRef ctx, unsigned rgb, BOOL stroke) {
    CGFloat r=(rgb>>16)/255.0, g=((rgb>>8)&255)/255.0, b=(rgb&255)/255.0;
    if (stroke) CGContextSetRGBStrokeColor(ctx,r,g,b,1);
    else CGContextSetRGBFillColor(ctx,r,g,b,1);
}
static void fill(CGContextRef ctx, CGPathRef path, unsigned rgb) {
    color(ctx,rgb,NO); CGContextAddPath(ctx,path); CGContextFillPath(ctx);
}
static void edge(CGContextRef ctx, CGPathRef path, unsigned rgb, CGFloat width) {
    color(ctx,rgb,YES); CGContextSetLineWidth(ctx,width);
    CGContextAddPath(ctx,path); CGContextStrokePath(ctx);
}
static void shade(CGContextRef ctx, CGPathRef path, unsigned top, unsigned middle, unsigned bottom) {
    // An opaque base plus extended stops prevents the metal from showing the backdrop.
    fill(ctx,path,middle);
    unsigned values[]={top,middle,bottom}; CGFloat colors[12];
    for (int i=0;i<3;i++) {
        colors[4*i]=(values[i]>>16)/255.0;
        colors[4*i+1]=((values[i]>>8)&255)/255.0;
        colors[4*i+2]=(values[i]&255)/255.0; colors[4*i+3]=1;
    }
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient=CGGradientCreateWithColorComponents(space,colors,NULL,3);
    CGRect box=CGPathGetPathBoundingBox(path);
    CGContextSaveGState(ctx); CGContextAddPath(ctx,path); CGContextClip(ctx);
    CGContextDrawLinearGradient(ctx,gradient,CGPointMake(0,CGRectGetMinY(box)),CGPointMake(0,CGRectGetMaxY(box)),
        kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(ctx); CGGradientRelease(gradient); CGColorSpaceRelease(space);
}
static CGPathRef oval(CGRect box) { return CGPathCreateWithEllipseInRect(box,NULL); }
static CGPathRef sector(CGFloat angle, CGFloat outer, CGFloat inner, CGFloat spread, CGFloat y) {
    CGMutablePathRef path=CGPathCreateMutable();
    CGPathAddArc(path,NULL,0,y,outer,angle-spread,angle+spread,NO);
    CGPathAddArc(path,NULL,0,y,inner,angle+spread,angle-spread,YES);
    CGPathCloseSubpath(path); return path;
}
JMKey JMDialKeyAtPoint(CGRect bounds, CGPoint point) {
    CGFloat radius=MIN(bounds.size.width,bounds.size.height)/2;
    CGFloat x=point.x-CGRectGetMidX(bounds), y=point.y-CGRectGetMidY(bounds), d=hypot(x,y);
    if (radius<=0 || d>radius*0.93) return 0; // bezel is not a key
    if (d<=radius*0.39) return JMOK;
    return fabs(x)>fabs(y) ? (x<0 ? JMLeft : JMRight) : (y<0 ? JMUp : JMDown);
}
void JMDrawDial(CGContextRef ctx, CGRect bounds, JMKey pressed) {
    CGFloat radius=MIN(bounds.size.width,bounds.size.height)/2;
    if (radius<=0) return;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,CGRectGetMidX(bounds),CGRectGetMidY(bounds));
    CGContextScaleCTM(ctx,radius/100,radius/100);
    CGContextSetAlpha(ctx,1); CGContextSetBlendMode(ctx,kCGBlendModeNormal);
    CGContextSetShadowWithColor(ctx,CGSizeZero,0,NULL);
    CGPathRef outer=oval(CGRectMake(-99,-98,198,198));
    shade(ctx,outer,0x090c10,0x242b34,0x88929d); CGPathRelease(outer);
    CGPathRef bezel=oval(CGRectMake(-96,-96,192,192));
    shade(ctx,bezel,0xd4dce4,0x8996a5,0x3f4c5c); CGPathRelease(bezel);
    CGPathRef bed=oval(CGRectMake(-92,-92,184,184)); fill(ctx,bed,0x11161d); CGPathRelease(bed);
    const JMKey keys[]={JMUp,JMRight,JMDown,JMLeft};
    for (int i=0;i<4;i++) {
        BOOL down=pressed==keys[i]; CGFloat angle=-M_PI_2+M_PI_2*i, travel=down ? 3 : -2;
        CGPathRef socket=sector(angle,91,39,0.76,0);
        fill(ctx,socket,0x070b10); edge(ctx,socket,0x242d38,1);
        CGPathRef side=sector(angle,87,43,0.73,travel+3);
        CGPathRef face=sector(angle,87,43,0.73,travel);
        CGContextSaveGState(ctx); CGContextAddPath(ctx,socket); CGContextClip(ctx);
        fill(ctx,side,0x283341);
        if (down) shade(ctx,face,0x27313d,0x414f60,0x6d7f92);
        else shade(ctx,face,0xb5c0cb,0x838f9d,0x5d6a79);
        edge(ctx,face,down ? 0x111923 : 0xdde5ed,down ? 1.5 : 0.8);
        if (down) {
            CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB(); CGFloat components[]={0,0,0,0.85};
            CGColorRef shadow=CGColorCreate(space,components); CGColorSpaceRelease(space);
            CGContextSetShadowWithColor(ctx,CGSizeMake(0,3),4,shadow); CGColorRelease(shadow);
            edge(ctx,socket,0x05080c,3);
        }
        CGContextRestoreGState(ctx);
        CGContextSaveGState(ctx); CGContextTranslateCTM(ctx,0,travel); CGContextRotateCTM(ctx,angle+M_PI_2);
        CGMutablePathRef arrow=CGPathCreateMutable();
        CGPathMoveToPoint(arrow,NULL,-10,-60); CGPathAddLineToPoint(arrow,NULL,0,-73);
        CGPathAddLineToPoint(arrow,NULL,10,-60); CGPathCloseSubpath(arrow);
        edge(ctx,arrow,0x1b2531,2); fill(ctx,arrow,down ? 0xffb338 : 0xf5f7fa);
        CGPathRelease(arrow); CGContextRestoreGState(ctx);
        CGPathRelease(socket); CGPathRelease(side); CGPathRelease(face);
    }
    BOOL down=pressed==JMOK; CGFloat travel=down ? 3 : -2;
    CGPathRef socket=oval(CGRectMake(-40,-40,80,80));
    shade(ctx,socket,0x03070c,0x182330,0x8c9bad);
    CGPathRef face=oval(CGRectMake(-35,travel-35,70,70));
    shade(ctx,face,down ? 0x27313d : 0xa3b0bf,down ? 0x414f60 : 0x758699,down ? 0x6d7f92 : 0x4b5c70);
    edge(ctx,face,down ? 0x101923 : 0xdde5ed,down ? 2 : 1);
    CGPathRelease(socket); CGPathRelease(face);
    // Engraved vector OK travels with its cap; no host font differences in artwork tests.
    CGContextTranslateCTM(ctx,0,travel); CGContextSetLineCap(ctx,kCGLineCapRound); CGContextSetLineJoin(ctx,kCGLineJoinRound);
    CGMutablePathRef ok=CGPathCreateMutable();
    CGPathAddEllipseInRect(ok,NULL,CGRectMake(-15,-8,12,16));
    CGPathMoveToPoint(ok,NULL,4,-8); CGPathAddLineToPoint(ok,NULL,4,8);
    CGPathMoveToPoint(ok,NULL,15,-8); CGPathAddLineToPoint(ok,NULL,4,0); CGPathAddLineToPoint(ok,NULL,15,8);
    CGContextSaveGState(ctx); CGContextTranslateCTM(ctx,0,1); edge(ctx,ok,0x0a121d,3.5); CGContextRestoreGState(ctx);
    edge(ctx,ok,0xffbf56,2.3); CGPathRelease(ok);
    CGContextRestoreGState(ctx);
}
