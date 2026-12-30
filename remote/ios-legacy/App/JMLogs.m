#import "JMTools.h"
#import "JMKeychain.h"
#import "JMLogBuffer.h"

@interface JMLogs () <UISearchBarDelegate>
@end
@implementation JMLogs {
    UITextView *_terminal;
    UISearchBar *_filter;
    UISegmentedControl *_level;
    JMCap *_toggle;
    JMLogBuffer *_buffer;
    NSTimer *_timer;
    NSString *_displayed;
    BOOL _started;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"实时日志"; _buffer=[JMLogBuffer new];
    _filter=[[UISearchBar alloc] initWithFrame:CGRectZero]; _filter.barStyle=UIBarStyleBlack;
    _filter.delegate=self; _filter.placeholder=@"筛选已接收日志 · 不发送到网络"; [_body addSubview:_filter];
    _level=[[UISegmentedControl alloc] initWithItems:@[@"调试 D",@"信息 I",@"警告 W",@"错误 E"]];
    _level.segmentedControlStyle=UISegmentedControlStyleBar; _level.tintColor=[UIColor darkGrayColor]; _level.selectedSegmentIndex=1;
    [_level addTarget:self action:@selector(levelChanged) forControlEvents:UIControlEventValueChanged]; [_body addSubview:_level];
    _terminal=[[UITextView alloc] initWithFrame:CGRectZero]; _terminal.editable=NO;
    _terminal.backgroundColor=[UIColor colorWithRed:0.02 green:0.035 blue:0.025 alpha:1];
    _terminal.textColor=[UIColor colorWithRed:0.66 green:0.92 blue:0.71 alpha:1]; _terminal.font=[UIFont fontWithName:@"Courier" size:11];
    [_body addSubview:_terminal];
    _toggle=[self button:@"暂停" action:@selector(toggle)];
    [self button:@"清屏" action:@selector(clear)];
    [self button:@"导出" action:@selector(exportLog)];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; CGSize s=_body.bounds.size;
    _filter.frame=CGRectMake(0,0,s.width,44); _level.frame=CGRectMake(6,48,s.width-12,32);
    _terminal.frame=CGRectMake(5,86,s.width-10,MAX(0,s.height-90));
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; if (!_started) { _started=YES; [self start]; } }
- (void)stop { [_timer invalidate]; _timer=nil; _toggle.accessibilityLabel=@"开始"; [_toggle setNeedsDisplay]; [super stop]; }
- (void)taskFailed { [self stop]; [self flush]; }
- (void)start {
    if (_busy) return;
    [_filter resignFirstResponder];
    NSString *level=@[@"D",@"I",@"W",@"E"][_level.selectedSegmentIndex];
    NSString *service=[NSString stringWithFormat:@"exec:logcat -v threadtime -b main -T 150 '*:%@'",level];
    JMLogBuffer *buffer=_buffer; __weak JMLogs *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) {
        if (![adb open:service ip:ip identity:[JMKeychain new]]) return nil;
        NSTimeInterval end=JMNow()+3600;
        for (;;) @autoreleasepool {
            NSData *chunk=[adb readChunkUntil:end];
            if (!chunk) return adb.ended ? @"日志流已结束，请点开始重连" : nil;
            [buffer append:chunk];
        }
    } done:^(id result) { JMLogs *page=weak; [page stop]; [page flush]; [page message:result]; }];
    if (!_busy) return;
    _toggle.accessibilityLabel=@"暂停"; [_toggle setNeedsDisplay];
    _timer=[NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(flush) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}
- (void)toggle {
    if (_busy) { [self stop]; [self flush]; [self message:@"已暂停 · 仅保留最近 128 KiB，可选中或导出"]; }
    else [self start];
}
- (void)levelChanged { BOOL active=_busy; [self stop]; [self clear]; if (active) [self start]; }
- (void)clear { [_buffer clear]; _terminal.text=@""; _displayed=nil; }
- (void)flush {
    NSString *snapshot=[_buffer snapshot];
    NSArray *lines=[snapshot componentsSeparatedByString:@"\n"]; NSMutableArray *shown=[NSMutableArray array];
    NSString *query=_filter.text;
    for (NSInteger i=(NSInteger)lines.count-1;i>=0 && shown.count<300;i--) {
        NSString *line=lines[i]; if (query.length && [line rangeOfString:query options:NSCaseInsensitiveSearch].location==NSNotFound) continue;
        [shown addObject:line];
    }
    NSString *text=[[[shown reverseObjectEnumerator] allObjects] componentsJoinedByString:@"\n"];
    if (text.length>32768) text=[text substringFromIndex:text.length-32768];
    if ([_displayed isEqual:text]) return;
    BOOL bottom=_terminal.contentOffset.y+_terminal.bounds.size.height>=_terminal.contentSize.height-30;
    _displayed=text; _terminal.text=text;
    if (bottom && text.length) [_terminal scrollRangeToVisible:NSMakeRange(text.length-1,1)];
    if (_busy) [self message:@"main 日志 · 最近 128 KiB / 显示 300 行 · 0.5 秒刷新"];
}
- (void)exportLog {
    [self stop]; [self flush];
    __weak JMLogs *weak=self;
    [self confirm:@"导出日志？" text:@"可能包含设备标识、网址或账号信息，请确认后再分享。导出最近 128 KiB，不上传服务器。" action:^{ JMLogs *page=weak; if (page) [page share:[page->_buffer snapshot]]; }];
}
- (void)searchBar:(UISearchBar *)search textDidChange:(NSString *)text { [self flush]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)search { [search resignFirstResponder]; }
- (void)dealloc { [_timer invalidate]; }
@end
