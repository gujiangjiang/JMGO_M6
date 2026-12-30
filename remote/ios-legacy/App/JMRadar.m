#import "JMRadar.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@implementation JMRadar {
    CALayer *_scope, *_sweep;
    UILabel *_title, *_detail;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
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
        _title.text = @"正在搜索投影仪…";
        _title.font = [UIFont boldSystemFontOfSize:16];
        _title.textColor = [UIColor colorWithWhite:0.25 alpha:1];
        _title.shadowColor = [UIColor whiteColor];
        _title.shadowOffset = CGSizeMake(0,1);
        _title.backgroundColor = [UIColor clearColor];
        [self addSubview:_title];
        _detail = [[UILabel alloc] initWithFrame:CGRectZero];
        _detail.text = @"请连接同一 Wi-Fi\n也可在下方手动输入 IP";
        _detail.font = [UIFont systemFontOfSize:12];
        _detail.textColor = [UIColor colorWithWhite:0.4 alpha:1];
        _detail.numberOfLines = 2;
        _detail.backgroundColor = [UIColor clearColor];
        [self addSubview:_detail];
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserver:self selector:@selector(inactive:)
            name:UIApplicationWillResignActiveNotification object:nil];
        [center addObserver:self selector:@selector(active:)
            name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    // Keep the vector display round on phones, iPad and a form-sheet controller.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _scope.position = CGPointMake(58,50);
    [CATransaction commit];
    _title.frame = CGRectMake(110,18,MAX(0,self.bounds.size.width-126),25);
    _detail.frame = CGRectMake(110,45,MAX(0,self.bounds.size.width-126),40);
}
- (void)setScanning:(BOOL)scanning {
    _scanning = scanning;
    [self updateAnimation];
}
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
