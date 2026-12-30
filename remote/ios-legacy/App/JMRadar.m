#import "JMRadar.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@implementation JMRadar {
    CALayer *_scope, *_sweep, *_lens;
    UILabel *_title, *_detail;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.exclusiveTouch = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        _lens = [CALayer layer]; _lens.bounds = CGRectMake(0,0,76,76);
        [self.layer addSublayer:_lens];
        UIBezierPath *handle=[UIBezierPath bezierPath];
        [handle moveToPoint:CGPointMake(45,43)]; [handle addLineToPoint:CGPointMake(67,65)];
        CAShapeLayer *grip=[CAShapeLayer layer]; grip.path=handle.CGPath;
        grip.lineWidth=10; grip.lineCap=kCALineCapRound; grip.strokeColor=[UIColor colorWithWhite:0.04 alpha:1].CGColor;
        [_lens addSublayer:grip];
        CAShapeLayer *gripFace=[CAShapeLayer layer]; gripFace.path=handle.CGPath;
        gripFace.lineWidth=6; gripFace.lineCap=kCALineCapRound;
        gripFace.strokeColor=[UIColor colorWithRed:0.65 green:0.72 blue:0.8 alpha:1].CGColor;
        [_lens addSublayer:gripFace];
        CAShapeLayer *glass=[CAShapeLayer layer];
        glass.path=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6,4,47,47)].CGPath;
        glass.fillColor=[UIColor colorWithRed:0.09 green:0.16 blue:0.2 alpha:1].CGColor;
        glass.strokeColor=[UIColor colorWithRed:0.78 green:0.84 blue:0.9 alpha:1].CGColor; glass.lineWidth=5;
        [_lens addSublayer:glass];
        CAShapeLayer *shine=[CAShapeLayer layer];
        shine.path=[UIBezierPath bezierPathWithArcCenter:CGPointMake(29.5,27.5) radius:16 startAngle:-2.8 endAngle:-1 clockwise:YES].CGPath;
        shine.fillColor=[UIColor clearColor].CGColor;
        shine.strokeColor=[UIColor colorWithWhite:1 alpha:0.5].CGColor; shine.lineWidth=2; shine.lineCap=kCALineCapRound;
        [_lens addSublayer:shine];
        _scope = [CALayer layer];
        _scope.bounds = CGRectMake(0,0,76,76);
        _scope.cornerRadius = 38;
        _scope.backgroundColor = [UIColor colorWithRed:0.025 green:0.08 blue:0.075 alpha:1].CGColor;
        _scope.borderColor = [UIColor colorWithWhite:0.2 alpha:1].CGColor;
        _scope.borderWidth = 2;
        [self.layer addSublayer:_scope];

        UIBezierPath *grid = [UIBezierPath bezierPath];
        for (int radius=11; radius<=33; radius+=11)
            [grid appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(38-radius,38-radius,2*radius,2*radius)]];
        [grid moveToPoint:CGPointMake(5,38)]; [grid addLineToPoint:CGPointMake(71,38)];
        [grid moveToPoint:CGPointMake(38,5)]; [grid addLineToPoint:CGPointMake(38,71)];
        CAShapeLayer *rings = [CAShapeLayer layer];
        rings.path = grid.CGPath;
        rings.fillColor = [UIColor clearColor].CGColor;
        rings.strokeColor = [UIColor colorWithRed:0.15 green:0.5 blue:0.37 alpha:0.65].CGColor;
        rings.lineWidth = 0.75;
        [_scope addSublayer:rings];

        _sweep = [CALayer layer];
        _sweep.bounds = _scope.bounds;
        _sweep.position = CGPointMake(38,38);
        [_scope addSublayer:_sweep];
        // Static vector wedges form a fading trail. Only their parent rotates.
        for (int i=0; i<24; i++) {
            CGFloat angle = -M_PI_2-(24-i)*M_PI/48;
            UIBezierPath *fan = [UIBezierPath bezierPath];
            [fan moveToPoint:CGPointMake(38,38)];
            [fan addArcWithCenter:CGPointMake(38,38) radius:33 startAngle:angle endAngle:angle+M_PI/48+0.002 clockwise:YES];
            [fan closePath];
            CAShapeLayer *slice = [CAShapeLayer layer];
            slice.path = fan.CGPath;
            slice.fillColor = [UIColor colorWithRed:0.3 green:1 blue:0.65 alpha:0.02+0.42*i/23].CGColor;
            [_sweep addSublayer:slice];
        }
        UIBezierPath *line = [UIBezierPath bezierPath];
        [line moveToPoint:CGPointMake(38,38)]; [line addLineToPoint:CGPointMake(38,5)];
        CAShapeLayer *beam = [CAShapeLayer layer];
        beam.path = line.CGPath;
        beam.strokeColor = [UIColor colorWithRed:0.65 green:1 blue:0.78 alpha:1].CGColor;
        beam.lineWidth = 1.5;
        [_sweep addSublayer:beam];

        _title = [[UILabel alloc] initWithFrame:CGRectZero];
        _title.font = [UIFont boldSystemFontOfSize:16];
        _title.textColor = [UIColor colorWithWhite:0.94 alpha:1];
        _title.shadowColor = [UIColor blackColor];
        _title.shadowOffset = CGSizeMake(0,1);
        _title.backgroundColor = [UIColor clearColor];
        [self addSubview:_title];
        _detail = [[UILabel alloc] initWithFrame:CGRectZero];
        _detail.font = [UIFont systemFontOfSize:12];
        _detail.textColor = [UIColor colorWithWhite:0.73 alpha:1];
        _detail.numberOfLines = 2;
        _detail.backgroundColor = [UIColor clearColor];
        [self addSubview:_detail];
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserver:self selector:@selector(inactive:)
            name:UIApplicationWillResignActiveNotification object:nil];
        [center addObserver:self selector:@selector(active:)
            name:UIApplicationDidBecomeActiveNotification object:nil];
        self.scanning=NO;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    // Keep the vector display round on phones, iPad and a form-sheet controller.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGSize size=self.bounds.size; BOOL compact=size.height<130;
    CGFloat diameter=compact ? MIN(54,MAX(0,size.height-8)) : MIN(104,MAX(0,size.height-70));
    CGPoint center=compact ? CGPointMake(36,size.height/2) : CGPointMake(size.width/2,diameter/2+6);
    _scope.position=center; _lens.position=center;
    _scope.affineTransform=CGAffineTransformMakeScale(diameter/76,diameter/76);
    _lens.affineTransform=_scope.affineTransform;
    [CATransaction commit];
    _title.textAlignment=compact ? NSTextAlignmentLeft : NSTextAlignmentCenter;
    _detail.textAlignment=_title.textAlignment;
    _detail.hidden=size.height<64;
    _title.frame=compact ? CGRectMake(78,MAX(0,(size.height-(_detail.hidden ? 22 : 52))/2),MAX(0,size.width-86),22) : CGRectMake(8,diameter+12,MAX(0,size.width-16),24);
    _detail.frame=compact ? CGRectMake(78,size.height/2-2,MAX(0,size.width-86),32) : CGRectMake(8,diameter+38,MAX(0,size.width-16),32);
}
- (void)setScanning:(BOOL)scanning {
    _scanning = scanning;
    _scope.hidden=!scanning; _lens.hidden=scanning;
    _title.text=scanning ? @"正在搜索投影仪…" : @"轻点搜索投影仪";
    self.accessibilityLabel=_title.text;
    [self updateAnimation];
}
- (void)setMessage:(NSString *)message { _message=[message copy]; _detail.text=message; self.accessibilityHint=message; }
- (void)setHighlighted:(BOOL)highlighted { [super setHighlighted:highlighted]; self.alpha=highlighted ? 0.65 : 1; }
- (void)didMoveToWindow { [super didMoveToWindow]; [self updateAnimation]; }
- (void)inactive:(NSNotification *)note { [_sweep removeAnimationForKey:@"radarSweep"]; }
- (void)active:(NSNotification *)note { [self updateAnimation]; }
- (void)updateAnimation {
    BOOL animate = _scanning && self.window && [UIApplication sharedApplication].applicationState == UIApplicationStateActive;
    if (!animate) { [_sweep removeAnimationForKey:@"radarSweep"]; return; }
    if ([_sweep animationForKey:@"radarSweep"]) return;
    CABasicAnimation *rotation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    rotation.fromValue = @0;
    rotation.toValue = @(2*M_PI);
    rotation.duration = 2.4;
    rotation.repeatCount = HUGE_VALF;
    rotation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [_sweep addAnimation:rotation forKey:@"radarSweep"];
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_sweep removeAllAnimations];
}
@end
