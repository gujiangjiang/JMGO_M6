#import "JMPicker.h"
#import "JMDevices.h"
#import "JMRemote.h"
#import "JMRadar.h"
#import "JMMetal.h"
#import "JMLayout.h"
#import <QuartzCore/QuartzCore.h>

@implementation JMPicker {
    JMDiscovery *_discovery;
    NSMutableArray *_found, *_history;
    UITextField *_address;
    UITableView *_table;
    UIView *_manualPanel;
    UILabel *_manualTitle, *_hint;
    JMCap *_connect;
    BOOL _searching, _visible;
    CGFloat _keyboardHeight;
    JMRadar *_radar;
}
- (void)loadView { self.view=[[JMMetal alloc] initWithFrame:[UIScreen mainScreen].applicationFrame]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"选择投影仪";
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(close)];
    _discovery=[JMDiscovery new]; _found=[NSMutableArray array];
    _history=[[[NSUserDefaults standardUserDefaults] arrayForKey:@"history"] mutableCopy] ?: [NSMutableArray array];
    _radar=[[JMRadar alloc] initWithFrame:CGRectZero];
    [_radar addTarget:self action:@selector(search) forControlEvents:UIControlEventTouchUpInside];
    _radar.message=@"连接同一 Wi-Fi，也可在底部手动输入 IP"; [self.view addSubview:_radar];
    _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    _table.dataSource=self; _table.delegate=self; _table.rowHeight=54;
    _table.backgroundView=nil; _table.backgroundColor=[UIColor clearColor];
    _table.separatorColor=[UIColor colorWithWhite:0.08 alpha:1];
    [self.view addSubview:_table];
    _manualPanel=[UIView new]; _manualPanel.backgroundColor=[UIColor colorWithWhite:0.12 alpha:0.95];
    _manualPanel.layer.cornerRadius=8; _manualPanel.layer.borderWidth=1;
    _manualPanel.clipsToBounds=YES;
    _manualPanel.layer.borderColor=[UIColor colorWithWhite:0.44 alpha:1].CGColor;
    [self.view addSubview:_manualPanel];
    _manualTitle=[UILabel new]; _manualTitle.text=@"手动连接"; _manualTitle.font=[UIFont boldSystemFontOfSize:12];
    _manualTitle.textColor=[UIColor colorWithWhite:0.85 alpha:1]; _manualTitle.backgroundColor=[UIColor clearColor];
    [_manualPanel addSubview:_manualTitle];
    _address=[UITextField new]; _address.borderStyle=UITextBorderStyleRoundedRect;
    _address.contentVerticalAlignment=UIControlContentVerticalAlignmentCenter;
    _address.placeholder=@"192.168.1.100"; _address.accessibilityLabel=@"投影仪 IPv4 地址";
    _address.font=[UIFont systemFontOfSize:16]; _address.keyboardType=UIKeyboardTypeDecimalPad;
    _address.autocorrectionType=UITextAutocorrectionTypeNo; _address.autocapitalizationType=UITextAutocapitalizationTypeNone;
    _address.clearButtonMode=UITextFieldViewModeWhileEditing;
    [_address addTarget:self action:@selector(manual) forControlEvents:UIControlEventEditingDidEndOnExit];
    [_manualPanel addSubview:_address];
    _connect=[JMCap cap:@"连接" key:0]; [_connect addTarget:self action:@selector(manual) forControlEvents:UIControlEventTouchUpInside];
    [_manualPanel addSubview:_connect];
    _hint=[UILabel new]; _hint.font=[UIFont systemFontOfSize:10];
    _hint.textColor=[UIColor colorWithWhite:0.6 alpha:1]; _hint.backgroundColor=[UIColor clearColor];
    NSDictionary *info=[NSBundle mainBundle].infoDictionary;
    _hint.text=[NSString stringWithFormat:@"仅限可信局域网 · Classic %@ (%@)",info[@"CFBundleShortVersionString"],info[@"CFBundleVersion"]];
    [_manualPanel addSubview:_hint];
    NSNotificationCenter *center=[NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(inactive:) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; _visible=YES; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    JMPickerLayout layout=JMPickerLayoutForSize(self.view.bounds.size,_keyboardHeight);
    _radar.frame=layout.search; _table.frame=layout.results; _manualPanel.frame=layout.manual;
    CGFloat width=_manualPanel.bounds.size.width;
    _manualTitle.frame=CGRectMake(10,5,width-20,16);
    _address.frame=CGRectMake(10,27,MAX(0,width-96),36);
    _connect.frame=CGRectMake(width-80,23,72,44);
    _hint.frame=CGRectMake(10,69,width-20,16);
}
- (void)hideKeyboard { [_address resignFirstResponder]; }
- (void)keyboard:(NSNotification *)note {
    if (!_visible) return;
    CGRect screen=[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect window=[self.view.window convertRect:screen fromWindow:nil];
    CGRect frame=[self.view convertRect:window fromView:self.view.window];
    CGRect overlap=CGRectIntersection(self.view.bounds,frame);
    _keyboardHeight=!CGRectIsNull(overlap) && CGRectGetMaxY(overlap)>=self.view.bounds.size.height-1 ? overlap.size.height : 0;
    self.navigationItem.rightBarButtonItem=_keyboardHeight>0 ? [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(hideKeyboard)] : nil;
    NSTimeInterval duration=[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationOptions options=UIViewAnimationOptionBeginFromCurrentState|([note.userInfo[UIKeyboardAnimationCurveUserInfoKey] unsignedIntegerValue]<<16);
    [UIView animateWithDuration:duration delay:0 options:options animations:^{ [self.view setNeedsLayout]; [self.view layoutIfNeeded]; } completion:nil];
}
- (void)setSearching:(BOOL)searching { _searching=searching; _radar.scanning=searching; }
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated]; _visible=NO; [_address resignFirstResponder]; _keyboardHeight=0;
    [_discovery stop]; [self setSearching:NO];
}
- (void)inactive:(NSNotification *)note {
    [_discovery stop];
    if (_searching) _radar.message=@"搜索已暂停 · 点上方图标重新搜索";
    [self setSearching:NO]; [_address resignFirstResponder];
}
- (void)search {
    if (_searching || !_visible || [UIApplication sharedApplication].applicationState!=UIApplicationStateActive) return;
    [_address resignFirstResponder]; [_found removeAllObjects];
    _radar.message=@"请保持同一 Wi-Fi，搜索约 9 秒";
    [self setSearching:YES]; [_table reloadData];
    __weak JMPicker *weak=self;
    [_discovery search:^(NSDictionary *device) {
        JMPicker *picker=weak; if (!picker || !picker->_visible) return;
        [picker->_found addObject:device];
        [picker->_table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    } done:^{
        JMPicker *picker=weak; if (!picker || !picker->_visible) return;
        [picker setSearching:NO];
        picker->_radar.message=picker->_found.count ? [NSString stringWithFormat:@"发现 %lu 台 · 在下方列表选择",(unsigned long)picker->_found.count] : @"未发现设备 · 点图标重试或在底部手动连接";
    }];
}
- (void)close { [_discovery stop]; [self setSearching:NO]; [self hideKeyboard]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)select:(NSDictionary *)device { if (self.selectDevice) self.selectDevice(device); [self close]; }
- (void)manual {
    NSString *ip=[_address.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    ip=[ip stringByReplacingOccurrencesOfString:@"," withString:@"."];
    if (![JMChannel validIP:ip]) {
        [[[UIAlertView alloc] initWithTitle:@"请输入投影仪 IPv4 地址" message:@"例如 192.168.1.100"
            delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show]; return;
    }
    [self select:@{@"ip":ip}];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section==0 ? _found.count : _history.count; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section==0 ? (_found.count ? @"局域网设备" : nil) : (_history.count ? @"最近连接 · 左滑删除" : nil);
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return [self tableView:table numberOfRowsInSection:section] ? 30 : 0.01;
}
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSString *title=[self tableView:table titleForHeaderInSection:section]; if (!title) return nil;
    UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,table.bounds.size.width,30)];
    UILabel *label=[[UILabel alloc] initWithFrame:CGRectMake(20,5,MAX(0,table.bounds.size.width-40),22)];
    label.autoresizingMask=UIViewAutoresizingFlexibleWidth; label.text=title;
    label.font=[UIFont boldSystemFontOfSize:13]; label.backgroundColor=[UIColor clearColor];
    label.textColor=[UIColor colorWithWhite:0.84 alpha:1]; label.shadowColor=[UIColor blackColor]; label.shadowOffset=CGSizeMake(0,1);
    [header addSubview:label]; return header;
}
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section { return 4; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"device"];
    if (!cell) cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"device"];
    NSDictionary *device=(path.section==0 ? _found : _history)[path.row];
    cell.textLabel.text=device[@"model"] ?: @"JMGO"; cell.textLabel.textColor=[UIColor whiteColor];
    cell.textLabel.font=[UIFont boldSystemFontOfSize:16]; cell.textLabel.adjustsFontSizeToFitWidth=YES;
    cell.detailTextLabel.text=device[@"ip"]; cell.detailTextLabel.textColor=[UIColor colorWithWhite:0.72 alpha:1];
    cell.backgroundColor=[UIColor colorWithWhite:0.18 alpha:1]; cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES]; [self select:(path.section==0 ? _found : _history)[path.row]];
}
- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return path.section==1; }
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style!=UITableViewCellEditingStyleDelete || path.section!=1) return;
    NSUserDefaults *prefs=[NSUserDefaults standardUserDefaults]; NSString *ip=_history[path.row][@"ip"];
    if ([[prefs stringForKey:@"lastIP"] isEqual:ip]) [prefs removeObjectForKey:@"lastIP"];
    if (self.forgetIP) self.forgetIP(ip);
    [_history removeObjectAtIndex:path.row]; [prefs setObject:_history forKey:@"history"]; [table reloadData];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [_discovery stop]; }
@end
