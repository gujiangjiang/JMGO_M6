#import "JMPicker.h"
#import "JMDevices.h"
#import "JMRemote.h"
#import "JMRadar.h"

@implementation JMPicker {
    JMDiscovery *_discovery;
    NSMutableArray *_found, *_history;
    UITextField *_address;
    BOOL _searching;
    JMRadar *_radar;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择投影仪";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
        target:self action:@selector(search)];
    _discovery = [JMDiscovery new];
    _history = [[[NSUserDefaults standardUserDefaults] arrayForKey:@"history"] mutableCopy];
    _address = [[UITextField alloc] initWithFrame:CGRectMake(0,0,170,32)];
    _address.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    _address.placeholder = @"192.168.1.100";
    _address.keyboardType = UIKeyboardTypeDecimalPad;
    _address.clearButtonMode = UITextFieldViewModeWhileEditing;
    [_address addTarget:self action:@selector(manual) forControlEvents:UIControlEventEditingDidEndOnExit];
    _radar = [[JMRadar alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,100)];
    [self search];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(inactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [_discovery stop]; }
- (void)setSearching:(BOOL)searching {
    _searching = searching;
    _radar.scanning = searching;
    self.tableView.tableHeaderView = searching ? _radar : nil;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_discovery stop];
    [self setSearching:NO];
}
- (void)inactive:(NSNotification *)note {
    [_discovery stop];
    [self setSearching:NO];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
}
- (void)search {
    _found = [NSMutableArray array];
    [self setSearching:YES];
    [self.tableView reloadData];
    __weak JMPicker *weak = self;
    [_discovery search:^(NSDictionary *device) {
        JMPicker *picker = weak;
        if (!picker) return;
        [picker->_found addObject:device];
        [picker.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
    } done:^{
        JMPicker *picker = weak;
        if (!picker) return;
        [picker setSearching:NO];
        [picker.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
    }];
}
- (void)close {
    [_discovery stop];
    [self setSearching:NO];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)manual {
    NSString *ip = [_address.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    ip = [ip stringByReplacingOccurrencesOfString:@"," withString:@"."];
    if (![JMChannel validIP:ip]) {
        [[[UIAlertView alloc] initWithTitle:@"请输入投影仪 IPv4 地址" message:@"例如 192.168.1.100"
            delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
        return;
    }
    self.selectDevice(@{@"ip":ip});
    [self close];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 1 : section == 1 ? _found.count : _history.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"手动连接";
    if (section == 1) return _searching ? @"正在搜索…" : _found.count ? @"局域网设备" : @"未发现设备，可输入 IP 或点刷新";
    return _history.count ? @"最近连接 · 左滑删除" : nil;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != 2) return nil;
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    return [NSString stringWithFormat:@"请在可信的同一 Wi-Fi 内使用。\n坚果遥控 Classic %@ (%@)",
        info[@"CFBundleShortVersionString"],info[@"CFBundleVersion"]];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if (path.section == 0) {
        cell.accessoryView = _address;
        cell.textLabel.text = @"连接";
        cell.textLabel.textColor = [UIColor colorWithRed:0.1 green:0.3 blue:0.6 alpha:1];
    } else {
        cell.textLabel.text = JMDeviceLabel((path.section == 1 ? _found : _history)[path.row]);
        cell.textLabel.adjustsFontSizeToFitWidth = YES;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) { [self manual]; return; }
    self.selectDevice((path.section == 1 ? _found : _history)[path.row]);
    [self close];
}
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)path { return path.section == 2; }
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || path.section != 2) return;
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSString *ip = _history[path.row][@"ip"];
    if ([[prefs stringForKey:@"lastIP"] isEqual:ip]) [prefs removeObjectForKey:@"lastIP"];
    if (self.forgetIP) self.forgetIP(ip);
    [_history removeObjectAtIndex:path.row];
    [prefs setObject:_history forKey:@"history"];
    [tableView reloadData];
}
@end
