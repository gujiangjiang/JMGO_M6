#import "JMToolPage.h"
#import "JMKeychain.h"
#import <QuartzCore/QuartzCore.h>

UIImage *JMToolIcon(NSInteger kind) {
    static NSMutableDictionary *cache;
    if (!cache) cache=[NSMutableDictionary dictionary];
    if (cache[@(kind)]) return cache[@(kind)];
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(36,36),NO,0);
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    UIBezierPath *tile=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(1,1,34,34) cornerRadius:7];
    [[UIColor colorWithWhite:0.12 alpha:1] setFill]; [tile fill];
    [[UIColor colorWithWhite:0.52 alpha:1] setStroke]; tile.lineWidth=1; [tile stroke];
    [[UIColor colorWithRed:0.95 green:0.69 blue:0.3 alpha:1] setStroke];
    CGContextSetLineWidth(ctx,1.6); CGContextSetLineCap(ctx,kCGLineCapRound);
    if (kind==0) { // meters
        for (int i=0;i<3;i++) CGContextStrokeRect(ctx,CGRectMake(9+i*7,24-i*5,4,4+i*5));
    } else if (kind==1) {
        CGContextStrokeRect(ctx,CGRectMake(7,9,22,15)); CGContextMoveToPoint(ctx,18,24); CGContextAddLineToPoint(ctx,18,28);
        CGContextMoveToPoint(ctx,12,28); CGContextAddLineToPoint(ctx,24,28); CGContextStrokePath(ctx);
    } else if (kind==2) {
        for (int y=0;y<2;y++) for (int x=0;x<2;x++) CGContextStrokeRect(ctx,CGRectMake(9+11*x,9+11*y,7,7));
    } else if (kind==3) {
        UIBezierPath *folder=[UIBezierPath bezierPath];
        [folder moveToPoint:CGPointMake(7,13)]; [folder addLineToPoint:CGPointMake(7,9)]; [folder addLineToPoint:CGPointMake(16,9)];
        [folder addLineToPoint:CGPointMake(19,13)]; [folder addLineToPoint:CGPointMake(29,13)]; [folder addLineToPoint:CGPointMake(27,27)];
        [folder addLineToPoint:CGPointMake(7,27)]; [folder closePath]; [folder stroke];
    } else {
        CGContextMoveToPoint(ctx,9,11); CGContextAddLineToPoint(ctx,15,17); CGContextAddLineToPoint(ctx,9,23);
        CGContextMoveToPoint(ctx,18,24); CGContextAddLineToPoint(ctx,27,24); CGContextStrokePath(ctx);
    }
    UIImage *image=UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
    cache[@(kind)]=image; return image;
}

@implementation JMToolPage {
    JMADB *_job;
    UIActivityIndicatorView *_spinner;
    NSUInteger _revision;
    UIPopoverController *_sharePopover;
    UIActionSheet *_sheet;
    UIAlertView *_dialog;
    void (^_choose)(NSInteger);
    void (^_submit)(NSString *);
}
- (void)loadView { self.view=[[JMMetal alloc] initWithFrame:[UIScreen mainScreen].applicationFrame]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _buttons=[NSMutableArray array];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"停止" style:UIBarButtonItemStyleBordered target:self action:@selector(cancelTask)];
    _status=[UILabel new]; _status.backgroundColor=[UIColor colorWithWhite:0.055 alpha:0.9];
    _status.textColor=[UIColor colorWithRed:0.7 green:0.87 blue:0.77 alpha:1];
    _status.font=[UIFont systemFontOfSize:12]; _status.numberOfLines=2; _status.textAlignment=NSTextAlignmentCenter;
    _status.layer.borderWidth=1; _status.layer.borderColor=[UIColor blackColor].CGColor; _status.layer.cornerRadius=6;
    _status.clipsToBounds=YES; [self.view addSubview:_status];
    _body=[UIView new]; _body.backgroundColor=[UIColor clearColor]; [self.view addSubview:_body];
    _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
    _spinner.hidesWhenStopped=YES; [self.view addSubview:_spinner];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(inactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
    [self message:@"ADB 直连 · 请仅在可信 Wi-Fi 使用"];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; _visible=YES; }
- (void)clearDialogs {
    _choose=nil; _submit=nil;
    [_sheet dismissWithClickedButtonIndex:_sheet.cancelButtonIndex animated:NO]; _sheet=nil;
    [_dialog dismissWithClickedButtonIndex:0 animated:NO]; _dialog=nil;
    [_sharePopover dismissPopoverAnimated:NO];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; _visible=NO; [self stop]; [self clearDialogs]; }
- (void)inactive:(NSNotification *)note { [self stop]; [self clearDialogs]; [self message:@"已暂停，请刷新或重新开始。"] ; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; CGSize s=self.view.bounds.size;
    _status.frame=CGRectMake(8,5,s.width-16,43);
    _spinner.center=CGPointMake(24,26);
    CGFloat footer=_buttons.count ? 56 : 0;
    _body.frame=CGRectMake(0,54,s.width,MAX(0,s.height-54-footer));
    CGFloat width=(s.width-12)/MAX((NSUInteger)1,_buttons.count);
    for (NSUInteger i=0;i<_buttons.count;i++) ((UIView *)_buttons[i]).frame=CGRectMake(6+i*width,s.height-54,width,50);
}
- (JMCap *)button:(NSString *)title action:(SEL)action {
    JMCap *cap=[JMCap cap:title key:0]; [cap addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [_buttons addObject:cap]; [self.view addSubview:cap]; [self.view setNeedsLayout]; return cap;
}
- (void)message:(NSString *)text { _status.text=[NSString stringWithFormat:@"%@\n%@",self.ip ?: @"",text ?: @""]; }
- (void)stop { _revision++; [_job cancel]; _job=nil; _busy=NO; [_spinner stopAnimating]; }
- (void)cancelTask { [self stop]; [self message:@"已停止 · 可刷新重试，设备已执行的操作不会撤销"]; }
- (void)taskFailed { }
- (void)run:(id (^)(JMADB *,NSString *))work done:(void (^)(id))done {
    if (_busy || !_visible || [UIApplication sharedApplication].applicationState!=UIApplicationStateActive) return;
    _busy=YES; [_spinner startAnimating]; [self message:@"正在连接 ADB…首次使用请在投影仪确认授权"];
    JMADB *job=_job=[JMADB new]; NSUInteger revision=++_revision; NSString *ip=self.ip;
    __weak JMToolPage *weak=self;
    job.needsApproval=^{ dispatch_async(dispatch_get_main_queue(), ^{
        JMToolPage *page=weak; if (page && page->_revision==revision) [page message:@"请在自己的投影仪上确认 ADB 调试授权"];
    }); };
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0), ^{ @autoreleasepool {
        id result=work(job,ip); NSString *problem=job.problem; [job cancel];
        dispatch_async(dispatch_get_main_queue(), ^{
            JMToolPage *page=weak; if (!page || page->_revision!=revision) return;
            page->_job=nil; page->_busy=NO; [page->_spinner stopAnimating];
            if (result) { [page message:@"操作完成"]; if (done) done(result); }
            else { [page taskFailed]; [page message:@"操作失败 · 请重试"]; [page notice:@"ADB 操作未完成" text:problem ?: @"数据不受支持或操作失败。"]; }
        });
    }});
}
- (void)notice:(NSString *)title text:(NSString *)text {
    [[[UIAlertView alloc] initWithTitle:title message:text delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
}
- (void)share:(id)item {
    if (_busy || self.presentedViewController || !item) return;
    UIActivityViewController *activity=[[UIActivityViewController alloc] initWithActivityItems:@[item] applicationActivities:nil];
    if (UI_USER_INTERFACE_IDIOM()==UIUserInterfaceIdiomPad) {
        [_sharePopover dismissPopoverAnimated:NO];
        _sharePopover=[[UIPopoverController alloc] initWithContentViewController:activity];
        [_sharePopover presentPopoverFromRect:CGRectMake(self.view.bounds.size.width/2,self.view.bounds.size.height-40,1,1)
            inView:self.view permittedArrowDirections:UIPopoverArrowDirectionAny animated:YES];
    } else [self presentViewController:activity animated:YES completion:nil];
}
- (void)choose:(NSString *)title options:(NSArray *)options destructive:(NSInteger)index done:(void (^)(NSInteger))done {
    if (_busy || _sheet || !_visible) return;
    _choose=[done copy];
    _sheet=[[UIActionSheet alloc] initWithTitle:title delegate:self cancelButtonTitle:nil destructiveButtonTitle:nil otherButtonTitles:nil];
    for (NSString *option in options) [_sheet addButtonWithTitle:option];
    if (index>=0) _sheet.destructiveButtonIndex=index;
    _sheet.cancelButtonIndex=[_sheet addButtonWithTitle:@"取消"];
    [_sheet showInView:self.navigationController ? self.navigationController.view : self.view];
}
- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)index {
    if (sheet!=_sheet) return;
    void (^chosen)(NSInteger)=_choose; _choose=nil; _sheet=nil;
    if (_visible && [UIApplication sharedApplication].applicationState==UIApplicationStateActive && index>=0 && index!=sheet.cancelButtonIndex && chosen) chosen(index);
}
- (void)prompt:(NSString *)title text:(NSString *)text initial:(NSString *)initial done:(void (^)(NSString *))done {
    if (_busy || _dialog || !_visible) return;
    _submit=[done copy];
    _dialog=[[UIAlertView alloc] initWithTitle:title message:text delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"确定",nil];
    if (initial) {
        _dialog.alertViewStyle=UIAlertViewStylePlainTextInput;
        UITextField *field=[_dialog textFieldAtIndex:0]; field.text=initial;
        field.autocorrectionType=UITextAutocorrectionTypeNo; field.autocapitalizationType=UITextAutocapitalizationTypeNone;
    }
    [_dialog show];
}
- (void)confirm:(NSString *)title text:(NSString *)text action:(void (^)(void))action {
    [self prompt:title text:text initial:nil done:^(NSString *value) { (void)value; if (action) action(); }];
}
- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)index {
    if (alert!=_dialog) return;
    void (^submit)(NSString *)=_submit; _submit=nil; _dialog=nil;
    if (index==1 && _visible && [UIApplication sharedApplication].applicationState==UIApplicationStateActive && submit)
        submit(alert.alertViewStyle==UIAlertViewStylePlainTextInput ? [alert textFieldAtIndex:0].text : @"");
}
- (void)dealloc { [_job cancel]; [[NSNotificationCenter defaultCenter] removeObserver:self]; }
@end

@implementation JMTextPage
- (void)viewDidLoad {
    [super viewDidLoad];
    UITextView *text=[[UITextView alloc] initWithFrame:_body.bounds];
    text.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    text.editable=NO; text.font=[UIFont fontWithName:@"Courier" size:13];
    text.textColor=[UIColor colorWithRed:0.76 green:0.91 blue:0.8 alpha:1];
    text.backgroundColor=[UIColor colorWithWhite:0.045 alpha:1]; text.text=_content;
    [_body addSubview:text]; [self button:@"导出文本" action:@selector(exportText)];
    [self message:@"仅当前快照 · 导出前请检查敏感信息"];
}
- (void)exportText { [self share:_content]; }
@end

@implementation JMToolList
- (void)viewDidLoad {
    [super viewDidLoad];
    _table=[[UITableView alloc] initWithFrame:_body.bounds style:UITableViewStylePlain];
    _table.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _table.backgroundColor=[UIColor clearColor]; _table.separatorColor=[UIColor colorWithWhite:0.12 alpha:1];
    _table.dataSource=self; _table.delegate=self; _table.rowHeight=66;
    _table.tableFooterView=[UIView new]; [_body addSubview:_table];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _items.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"tool"];
    if (!cell) cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"tool"];
    NSDictionary *item=_items[path.row];
    cell.backgroundColor=[UIColor colorWithWhite:0.18 alpha:1];
    cell.textLabel.textColor=[UIColor colorWithWhite:0.96 alpha:1]; cell.textLabel.font=[UIFont boldSystemFontOfSize:15];
    cell.textLabel.text=item[@"title"]; cell.textLabel.lineBreakMode=NSLineBreakByTruncatingMiddle;
    cell.detailTextLabel.textColor=[UIColor colorWithRed:0.74 green:0.79 blue:0.82 alpha:1];
    cell.detailTextLabel.font=[UIFont systemFontOfSize:12]; cell.detailTextLabel.text=item[@"detail"];
    cell.imageView.image=item[@"icon"] ? JMToolIcon([item[@"icon"] integerValue]) : nil;
    cell.accessoryType=[item[@"action"] boolValue] ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES]; if (!_busy) [self select:_items[path.row]];
}
- (void)select:(NSDictionary *)item { }
@end
