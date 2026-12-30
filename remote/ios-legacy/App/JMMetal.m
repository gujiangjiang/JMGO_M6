#import "JMMetal.h"
#include <math.h>

static UIColor *ink(unsigned rgb) {
    return [UIColor colorWithRed:(rgb >> 16)/255.0 green:((rgb >> 8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static UIBezierPath *rim(CGRect rect, CGFloat radius) {
    return [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
}
static void paint(UIBezierPath *path, unsigned color) {
    [ink(color) setFill]; [path fill];
}
static void edge(UIBezierPath *path, unsigned color, CGFloat width) {
    [ink(color) setStroke]; path.lineWidth = width; [path stroke];
}
static void shade(UIBezierPath *path, unsigned top, unsigned middle, unsigned bottom) {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    [path addClip];
    NSArray *colors = @[(id)ink(top).CGColor, (id)ink(middle).CGColor, (id)ink(bottom).CGColor];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, CGRectGetMinY(path.bounds)),
                                CGPointMake(0, CGRectGetMaxY(path.bounds)), 0);
    CGGradientRelease(gradient); CGColorSpaceRelease(space);
    CGContextRestoreGState(ctx);
}
static void legend(NSString *s, CGPoint center, CGFloat size, unsigned color) {
    UIFont *font = [UIFont boldSystemFontOfSize:size];
    CGSize extent = [s sizeWithFont:font];
    CGPoint origin = CGPointMake(round(center.x-extent.width/2), round(center.y-extent.height/2));
    [ink(0x06080b) set];
    [s drawAtPoint:CGPointMake(origin.x, origin.y+1) withFont:font];
    [ink(color) set];
    [s drawAtPoint:origin withFont:font];
}

@implementation JMMetal
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.contentMode = UIViewContentModeRedraw;
        self.backgroundColor = ink(0x28292c);
    }
    return self;
}
- (void)drawRect:(CGRect)rect {
    shade(rim(self.bounds,0), 0x505358, 0x34373b, 0x1d2023);
    UIImage *grain = [UIImage imageNamed:@"Grain.png"];
    if (grain) { [[UIColor colorWithPatternImage:grain] setFill]; UIRectFillUsingBlendMode(rect, kCGBlendModeNormal); }
}
@end

@implementation JMCap
+ (instancetype)cap:(NSString *)label key:(NSInteger)key {
    JMCap *cap = [[self alloc] initWithFrame:CGRectZero];
    cap.accessibilityLabel = label;
    cap.tag = key;
    cap.exclusiveTouch = YES;
    cap.contentMode = UIViewContentModeRedraw;
    return cap;
}
- (void)setHighlighted:(BOOL)value { [super setHighlighted:value]; [self setNeedsDisplay]; }
- (void)setSelected:(BOOL)value { [super setSelected:value]; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
    BOOL down = self.highlighted, red = self.tag == JMPower;
    CGRect r = CGRectInset(self.bounds, 3, 3);
    CGFloat radius = MIN(12, r.size.height/4);
    paint(rim(CGRectOffset(r,0,1), radius), 0x646669);
    paint(rim(r, radius), 0x0a0b0d);
    r = CGRectInset(r, 2, 2);
    paint(rim(r, radius-1), red ? 0x500f0e : 0x16191c);
    r.size.height -= 3;
    r.origin.y += down ? 3 : 0;
    UIBezierPath *face = rim(r, radius-2);
    if (red) shade(face, down ? 0x720e0c : 0xf36256, 0xbd2521, 0x841110);
    else if (down) shade(face, 0x191c20, 0x303439, 0x4a4d52);
    else shade(face, 0x777b81, 0x484c52, 0x323539);
    edge(face, down ? 0x151619 : (red ? 0xfe9881 : 0x999ca1), 0.75);
    if (!down) {
        CGRect gloss = CGRectInset(r, 1, 1); gloss.size.height *= 0.46;
        [[UIColor colorWithWhite:1 alpha:0.08] setFill]; [rim(gloss, radius-3) fill];
    }
    CGPoint mid = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    if (red) {
        CGFloat a = MIN(12,r.size.height*0.265);
        UIBezierPath *power = [UIBezierPath bezierPathWithArcCenter:mid radius:a
            startAngle:-M_PI_4 endAngle:5*M_PI_4 clockwise:YES];
        [power moveToPoint:CGPointMake(mid.x, mid.y-a*1.2)];
        [power addLineToPoint:CGPointMake(mid.x, mid.y-1)];
        power.lineCapStyle = kCGLineCapRound;
        edge(power, 0xffffff, 2.6);
    } else {
        CGFloat size = MIN(r.size.height > 44 ? 18 : 15, r.size.width/3.2);
        legend(self.accessibilityLabel, mid, size, down || self.selected ? 0xffc05e : 0xf0f2f5);
    }
}
@end

// The outer annulus belongs to the four arrows. Dragging out cancels a hold.
@implementation JMDial {
    JMKey _held;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.exclusiveTouch = YES;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (JMKey)keyAt:(CGPoint)p {
    CGFloat x = p.x-CGRectGetMidX(self.bounds), y = p.y-CGRectGetMidY(self.bounds);
    CGFloat radius = self.bounds.size.width/2, d = hypot(x,y);
    if (d > radius) return 0;
    if (d <= radius*0.39) return JMOK;
    return fabs(x) > fabs(y) ? (x < 0 ? JMLeft : JMRight) : (y < 0 ? JMUp : JMDown);
}
- (BOOL)beginTracking:(UITouch *)touch withEvent:(UIEvent *)event {
    _held = [self keyAt:[touch locationInView:self]];
    if (!_held) return NO;
    [self setNeedsDisplay];
    if (_press) _press(_held, YES);
    return YES;
}
- (BOOL)continueTracking:(UITouch *)touch withEvent:(UIEvent *)event {
    if ([self keyAt:[touch locationInView:self]] != _held) [self releaseDirection];
    return _held != 0;
}
- (void)releaseDirection {
    JMKey held = _held; _held = 0;
    if (held && _press) _press(held, NO);
    [self setNeedsDisplay];
}
- (void)endTracking:(UITouch *)touch withEvent:(UIEvent *)event { [self releaseDirection]; }
- (void)cancelTrackingWithEvent:(UIEvent *)event { [self releaseDirection]; }
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat r = self.bounds.size.width/2;
    CGContextTranslateCTM(ctx,r,r);
    CGContextScaleCTM(ctx,r/100,r/100);
    shade(rim(CGRectMake(-99,-98,198,198),99), 0x0b0c0d, 0x202224, 0x777a7c);
    shade(rim(CGRectMake(-96,-96,192,192),96), 0xc3c5c6, 0x62676d, 0x282b2d);
    paint(rim(CGRectMake(-92,-92,184,184),92), 0x101114);
    const JMKey keys[] = {JMUp, JMRight, JMDown, JMLeft};
    for (int i = 0; i < 4; i++) {
        BOOL down = _held == keys[i];
        CGFloat a = -M_PI_2 + M_PI_2*i;
        UIBezierPath *sector = [UIBezierPath bezierPath];
        [sector addArcWithCenter:CGPointZero radius:89 startAngle:a-0.77 endAngle:a+0.77 clockwise:YES];
        [sector addArcWithCenter:CGPointZero radius:40 startAngle:a+0.75 endAngle:a-0.75 clockwise:NO];
        [sector closePath];
        // A fixed socket and a moving keycap, rather than just a tinted sector.
        paint(sector, 0x08090b);
        edge(sector, 0x16191c, 1);
        CGFloat travel = down ? 4 : -2;
        UIBezierPath *face = [sector copy];
        [face applyTransform:CGAffineTransformMakeTranslation(0,travel)];
        CGContextSaveGState(ctx);
        [sector addClip];
        if (down) shade(face, 0x101215, 0x2b3036, 0x535b64);
        else shade(face, 0x858b92, 0x51575f, 0x30353c);
        edge(face, down ? 0x090b0e : 0xb1b6bc, down ? 1.5 : 0.8);
        if (down) {
            // Clipped contact shadow at the socket lip makes the depression visible.
            CGContextSetShadowWithColor(ctx, CGSizeMake(0,3), 5, ink(0x000000).CGColor);
            edge(sector, 0x07080a, 3);
        } else {
            CGContextSaveGState(ctx);
            [face addClip];
            [[UIColor colorWithWhite:1 alpha:0.10] setFill];
            UIRectFill(CGRectMake(-90,-90,180,75));
            CGContextRestoreGState(ctx);
        }
        CGContextRestoreGState(ctx);
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx,0,travel);
        CGContextRotateCTM(ctx, a+M_PI_2);
        UIBezierPath *arrow = [UIBezierPath bezierPath];
        [arrow moveToPoint:CGPointMake(-10,-60)]; [arrow addLineToPoint:CGPointMake(0,-73)];
        [arrow addLineToPoint:CGPointMake(10,-60)]; [arrow closePath];
        edge(arrow, 0x17191b, 2); paint(arrow, down ? 0xffb338 : 0xf1f3f6);
        CGContextRestoreGState(ctx);
    }
    BOOL ok = _held == JMOK;
    UIBezierPath *socket = rim(CGRectMake(-39,-39,78,78),39);
    shade(socket, 0x030405, 0x101216, 0x777c83);
    UIBezierPath *center = rim(CGRectMake(-35,ok ? -31 : -37,70,70),35);
    CGContextSaveGState(ctx);
    [socket addClip];
    shade(center, ok ? 0x111418 : 0x737b84, 0x343a42, ok ? 0x58616a : 0x1d2127);
    edge(center, ok ? 0x080a0d : 0xa4aab2, ok ? 2 : 1);
    if (ok) {
        CGContextSetShadowWithColor(ctx, CGSizeMake(0,3), 5, ink(0x000000).CGColor);
        edge(socket, 0x060709, 3);
    }
    CGContextRestoreGState(ctx);
    legend(@"OK", CGPointMake(0,ok ? 4 : -2), 21, 0xffbf56);
}
@end

@implementation JMDisplay {
    NSString *_name, *_detail;
    BOOL _ready;
}
- (void)show:(NSString *)name detail:(NSString *)detail ready:(BOOL)ready {
    _name = name; _detail = detail; _ready = ready;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@，%@，选择设备",name,detail];
    self.contentMode = UIViewContentModeRedraw;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGRect r = CGRectInset(self.bounds,4,4);
    paint(rim(CGRectOffset(r,0,1),8),0x74787b);
    shade(rim(r,8),0x070a0b,0x10181b,0x20292d);
    edge(rim(r,8),0x050607,1);
    CGFloat y = CGRectGetMidY(r);
    UIBezierPath *led = rim(CGRectMake(15,y-4,8,8),4);
    UIColor *color = ink(_ready ? 0x84f599 : 0xffb644);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx,CGSizeZero,5,color.CGColor); [color setFill]; [led fill];
    CGContextRestoreGState(ctx);
    [ink(0xe5f3ef) set];
    [_name drawInRect:CGRectMake(27,y-18,r.size.width-42,20) withFont:[UIFont boldSystemFontOfSize:15]
        lineBreakMode:NSLineBreakByTruncatingTail alignment:NSTextAlignmentCenter];
    [ink(0x98b7bd) set];
    [_detail drawInRect:CGRectMake(27,y+1,r.size.width-42,15) withFont:[UIFont systemFontOfSize:12]
        lineBreakMode:NSLineBreakByTruncatingTail alignment:NSTextAlignmentCenter];
}
@end
