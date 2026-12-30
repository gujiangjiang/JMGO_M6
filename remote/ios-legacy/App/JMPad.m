#import "JMPad.h"
#import "JMPicker.h"
#import "JMPreview.h"
#import "JMTools.h"
#import "JMMetal.h"
#import "JMRemote.h"
#import "JMLayout.h"
#import "JMDevices.h"
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>

@interface JMPad () <UIAlertViewDelegate>
@end

@implementation JMPad {
    JMRemote *_remote;
    NSDictionary *_device;
    JMDisplay *_display;
    JMCap *_devices, *_power, *_sound;
    UISegmentedControl *_modes;
    JMDial *_dial;
    UILabel *_surface;
    NSArray *_rows;
    BOOL _active;
    NSUInteger _retry, _generation;
    JMKey _held;
    NSTimer *_repeat;
    SystemSoundID _click;
    CGPoint _lastMove;
    NSTimeInterval _lastSent;
    UIAlertView *_prompt;
}

- (JMCap *)button:(NSString *)title key:(NSInteger)key action:(SEL)action {
    JMCap *button = [JMCap cap:title key:key];
    [button addTarget:self action:@selector(click) forControlEvents:UIControlEventTouchDown];
    if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    else if (key == JMHome || key == JMMenu || key == JMQuieter || key == JMLouder) {
        [button addTarget:self action:@selector(begin:) forControlEvents:UIControlEventTouchDown];
        [button addTarget:self action:@selector(releaseKey) forControlEvents:UIControlEventTouchUpInside |
            UIControlEventTouchUpOutside | UIControlEventTouchDragExit | UIControlEventTouchCancel];
    } else [button addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
    return button;
}
- (void)loadView { self.view = [[JMMetal alloc] initWithFrame:[UIScreen mainScreen].applicationFrame]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSString *ip = [prefs stringForKey:@"lastIP"];
    if (ip) _device = @{@"ip":ip};
    __weak JMPad *weak = self;
    _remote = [JMRemote new];
    _remote.changed = ^(BOOL ready, NSString *status) { [weak changed:ready status:status]; };
    _devices = [self button:@"设备" key:0 action:@selector(pick)];
    _display = [[JMDisplay alloc] initWithFrame:CGRectZero];
    [_display addTarget:self action:@selector(pick) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_display];
    _power = [self button:@"电源" key:JMPower action:@selector(confirmPower)];
    _modes = [[UISegmentedControl alloc] initWithItems:@[@"方向键", @"触控板", @"鼠标"]];
    _modes.segmentedControlStyle = UISegmentedControlStyleBar;
    _modes.tintColor = [UIColor colorWithRed:0.26 green:0.3 blue:0.35 alpha:1];
    _modes.selectedSegmentIndex = MIN(2, MAX(0,[prefs integerForKey:@"mode"]));
    [_modes addTarget:self action:@selector(mode) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_modes];
    _dial = [[JMDial alloc] initWithFrame:CGRectZero];
    _dial.press = ^(JMKey key, BOOL down) {
        if (down) { [weak click]; [weak hold:key]; } else [weak releaseKey];
    };
    [self.view addSubview:_dial];
    _surface = [[UILabel alloc] initWithFrame:CGRectZero];
    _surface.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.85];
    _surface.textColor = [UIColor colorWithWhite:0.76 alpha:1];
    _surface.textAlignment = NSTextAlignmentCenter;
    _surface.layer.cornerRadius = 16;
    _surface.layer.borderWidth = 2;
    _surface.layer.borderColor = [UIColor blackColor].CGColor;
    _surface.clipsToBounds = YES;
    _surface.userInteractionEnabled = YES;
    _surface.exclusiveTouch = YES;
    [_surface addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(touch)]];
    [_surface addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [self.view addSubview:_surface];
    [self mode];
    _sound = [self button:@"音效" key:0 action:@selector(toggleSound)];
    [self setSound:[prefs boolForKey:@"sound"]];
    NSURL *url = [[NSBundle mainBundle] URLForResource:@"Click" withExtension:@"wav"];
    if (url) AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &_click);
    _rows = @[
        @[[self button:@"返回" key:JMBack action:NULL], [self button:@"主页" key:JMHome action:NULL], [self button:@"菜单" key:JMMenu action:NULL]],
        @[[self button:@"音量−" key:JMQuieter action:NULL], [self button:@"静音" key:JMMute action:NULL], [self button:@"音量+" key:JMLouder action:NULL]],
        @[[self button:@"坚果" key:JMNut action:NULL], [self button:@"3D" key:JM3D action:NULL], [self button:@"设置" key:JMSettings action:NULL]],
        @[[self button:@"输入文字" key:0 action:@selector(text)], [self button:@"工具箱" key:0 action:@selector(tools)], _sound]
    ];
    [self showIdle];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    JMLayout l = JMLayoutForSize(self.view.bounds.size);
    CGFloat side = MIN(90, floor(l.header.size.width*0.20));
    _devices.frame = CGRectMake(l.header.origin.x,l.header.origin.y,side,l.header.size.height);
    _display.frame = CGRectInset(l.header,side,0);
    _power.frame = CGRectOffset(_devices.frame,l.header.size.width-side,0);
    _modes.frame = l.modes;
    _dial.frame = l.pad;
    _surface.frame = CGRectMake(l.modes.origin.x,l.pad.origin.y+6,l.modes.size.width,l.pad.size.height-12);
    CGFloat y = l.keys.origin.y, height = l.keys.size.height/_rows.count;
    for (NSArray *row in _rows) {
        CGFloat x = l.keys.origin.x, width = l.keys.size.width/row.count;
        for (JMCap *cap in row) {
            cap.frame = CGRectMake(round(x), y, round(x+width)-round(x), height);
            x += width;
        }
        y += height;
    }
}
- (void)showIdle { [_display show:@"坚果遥控" detail:@"轻点选择设备" ready:NO]; }
- (void)activate {
    _active = YES;
    _retry = 0;
    if (_device) [_remote connect:_device[@"ip"]];
}
- (void)pause {
    _active = NO;
    _generation++;
    [_dial releaseDirection];
    [self releaseKey];
    [_prompt dismissWithClickedButtonIndex:0 animated:NO];
    [_remote disconnect];
    [self showIdle];
}
- (void)changed:(BOOL)ready status:(NSString *)status {
    [_display show:status detail:_device[@"ip"] ready:ready];
    if (ready) {
        _retry = 0;
        NSMutableDictionary *record = [_device mutableCopy];
        record[@"model"] = status;
        NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
        [prefs setObject:JMRemember([prefs arrayForKey:@"history"],record) forKey:@"history"];
        [prefs setObject:_device[@"ip"] forKey:@"lastIP"];
    } else if (!_remote.connecting) {
        [self releaseKey];
        [_prompt dismissWithClickedButtonIndex:0 animated:NO];
        if (_retry >= 3) { [_display show:@"连接失败" detail:@"轻点重新选择" ready:NO]; return; }
        NSUInteger generation = _generation;
        NSTimeInterval delay = 1 << _retry++;
        [_display show:@"正在重连…" detail:_device[@"ip"] ready:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay*NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_active && generation == self->_generation) [self->_remote connect:self->_device[@"ip"]];
        });
    }
}
- (void)pick {
    if (self.presentedViewController) return;
    [self releaseKey];
    JMPicker *picker = [[JMPicker alloc] initWithStyle:UITableViewStyleGrouped];
    __weak JMPad *weak = self;
    picker.selectDevice = ^(NSDictionary *device) {
        JMPad *pad = weak;
        if (!pad) return;
        pad->_generation++;
        pad->_retry = 0;
        pad->_device = device;
        [pad->_remote connect:device[@"ip"]];
    };
    picker.forgetIP = ^(NSString *ip) {
        JMPad *pad = weak;
        if (!pad || ![ip isEqual:pad->_device[@"ip"]]) return;
        pad->_generation++;
        pad->_device = nil;
        [pad->_remote disconnect];
        [pad showIdle];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.navigationBar.barStyle = UIBarStyleBlackOpaque;
    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}
- (BOOL)available {
    if (!_active) return NO;
    // Local touch feedback must not present a modal or cancel the current touch.
    if (!_remote.ready && !_remote.connecting)
        [_display show:@"尚未连接" detail:@"点顶部设备连接" ready:NO];
    return _remote.ready;
}
- (void)click { if (_sound.selected && _click) AudioServicesPlaySystemSound(_click); }
- (void)setSound:(BOOL)enabled {
    _sound.accessibilityLabel = enabled ? @"音效：开" : @"音效：关";
    _sound.selected = enabled;
}
- (void)toggleSound {
    [self setSound:!_sound.selected];
    [[NSUserDefaults standardUserDefaults] setBool:_sound.selected forKey:@"sound"];
    [self click];
}
- (void)tap:(JMCap *)cap { if ([self available]) [_remote tap:cap.tag]; }
- (void)begin:(JMCap *)cap { [self hold:cap.tag]; }
- (void)hold:(JMKey)key {
    [self releaseKey];
    if (![self available]) return;
    _held = key;
    BOOL volume = key == JMQuieter || key == JMLouder;
    if (volume) [_remote tap:key]; else [_remote send:JMKeyFrame(key,YES)];
    if (!volume && (key < JMUp || key > JMRight)) return;
    _repeat = [NSTimer timerWithTimeInterval:volume ? 0.15 : 4.7 target:self selector:@selector(repeat:)
        userInfo:nil repeats:YES];
    if (volume) _repeat.fireDate = [NSDate dateWithTimeIntervalSinceNow:0.45];
    [[NSRunLoop mainRunLoop] addTimer:_repeat forMode:NSRunLoopCommonModes];
}
- (void)repeat:(NSTimer *)timer {
    if (_held == JMLouder || _held == JMQuieter) [_remote tap:_held];
    else { [_remote send:JMKeyFrame(_held,NO)]; [_remote send:JMKeyFrame(_held,YES)]; }
}
- (void)releaseKey {
    [_repeat invalidate]; _repeat = nil;
    if (_held && _held != JMQuieter && _held != JMLouder) [_remote send:JMKeyFrame(_held,NO)];
    _held = 0;
}
- (void)mode {
    [_dial releaseDirection];
    [self releaseKey];
    NSInteger mode = _modes.selectedSegmentIndex;
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:@"mode"];
    _dial.hidden = mode != 0;
    _surface.hidden = mode == 0;
    _surface.text = mode == 1 ? @"滑动换向 · 轻点确认" : @"滑动指针 · 轻点左键";
}
- (void)touch {
    [self click];
    if ([self available]) [_remote tap:_modes.selectedSegmentIndex == 1 ? JMOK : JMMouse];
}
- (void)pan:(UIPanGestureRecognizer *)pan {
    CGPoint p = [pan translationInView:_surface];
    BOOL end = pan.state == UIGestureRecognizerStateEnded;
    if (pan.state == UIGestureRecognizerStateBegan) { _lastMove = CGPointZero; _lastSent = 0; }
    if (!end && pan.state != UIGestureRecognizerStateChanged) return;
    if (_modes.selectedSegmentIndex == 1) {
        if (!end || ![self available]) return;
        [self click];
        if (MAX(fabs(p.x),fabs(p.y)) < 24) [_remote tap:JMOK];
        else if (fabs(p.x) > fabs(p.y)) [_remote tap:p.x < 0 ? JMLeft : JMRight];
        else [_remote tap:p.y < 0 ? JMUp : JMDown];
    } else if (_remote.ready && (end || JMNow()-_lastSent >= 0.032)) {
        int dx = (p.x-_lastMove.x)*2, dy = (p.y-_lastMove.y)*2;
        if (dx || dy) [_remote send:JMMoveFrame(dx,dy)];
        _lastMove = p; _lastSent = JMNow();
    }
}
- (void)preview {
    if (![self available] || self.presentedViewController) return;
    [self releaseKey];
    JMPreview *preview = [JMPreview new];
    preview.ip = _device[@"ip"];
    [self presentViewController:preview animated:YES completion:nil];
}
- (void)tools {
    if (!_active || self.presentedViewController) return;
    if (!_device[@"ip"]) { [self pick]; return; }
    [_dial releaseDirection]; [self releaseKey];
    JMTools *tools=[JMTools new]; tools.ip=_device[@"ip"];
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:tools];
    nav.navigationBar.barStyle=UIBarStyleBlackOpaque;
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)text {
    if (![self available]) return;
    _prompt = [[UIAlertView alloc] initWithTitle:@"发送文字" message:@"请先选中投影仪输入框，避免发送敏感信息。"
        delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"发送",nil];
    _prompt.alertViewStyle = UIAlertViewStylePlainTextInput;
    [_prompt show];
}
- (void)confirmPower {
    if (![self available]) return;
    _prompt = [[UIAlertView alloc] initWithTitle:@"发送电源键？" message:_device[@"ip"]
        delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"确定",nil];
    [_prompt show];
}
- (BOOL)alertViewShouldEnableFirstOtherButton:(UIAlertView *)alert {
    return alert.alertViewStyle == UIAlertViewStyleDefault || JMTextFrame([alert textFieldAtIndex:0].text) != nil;
}
- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)index {
    if (index == 1 && alert == _prompt && _active && _remote.ready) {
        if (alert.alertViewStyle == UIAlertViewStyleDefault) [_remote tap:JMPower];
        else [_remote send:JMTextFrame([alert textFieldAtIndex:0].text)];
    }
    _prompt = nil;
}
- (void)dealloc {
    if (_click) AudioServicesDisposeSystemSoundID(_click);
    [_remote disconnect];
}
@end
