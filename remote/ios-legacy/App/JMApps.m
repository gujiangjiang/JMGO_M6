#import "JMTools.h"
#import "JMKeychain.h"

@interface JMApps () <UISearchBarDelegate>
@end
@implementation JMApps {
    NSArray *_all;
    UISearchBar *_search;
    UISegmentedControl *_scope;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"应用管理";
    UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,320,88)];
    _search=[[UISearchBar alloc] initWithFrame:CGRectMake(0,0,320,44)];
    _search.autoresizingMask=UIViewAutoresizingFlexibleWidth; _search.barStyle=UIBarStyleBlack;
    _search.placeholder=@"搜索包名"; _search.delegate=self; [header addSubview:_search];
    _scope=[[UISegmentedControl alloc] initWithItems:@[@"用户",@"系统",@"已停用",@"全部"]];
    _scope.frame=CGRectMake(8,49,304,32); _scope.autoresizingMask=UIViewAutoresizingFlexibleWidth;
    _scope.segmentedControlStyle=UISegmentedControlStyleBar; _scope.tintColor=[UIColor darkGrayColor]; _scope.selectedSegmentIndex=0;
    [_scope addTarget:self action:@selector(filter) forControlEvents:UIControlEventValueChanged]; [header addSubview:_scope];
    _table.tableHeaderView=header;
    [self button:@"刷新" action:@selector(refresh)];
    [self button:@"安装 APK" action:@selector(installHelp)];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; if (!_all) [self refresh]; }
- (void)refresh {
    [_search resignFirstResponder]; __weak JMApps *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) {
        NSString *text=[adb execute:@"pm list packages -3 && echo :system && pm list packages -s && echo :disabled && pm list packages -d && echo :end" ip:ip identity:[JMKeychain new]];
        return text ? JMPackages(text) : nil;
    } done:^(id apps) { JMApps *page=weak; if (page) { page->_all=apps; [page filter]; } }];
}
- (void)filter {
    NSMutableArray *rows=[NSMutableArray array]; NSInteger scope=_scope.selectedSegmentIndex;
    for (NSDictionary *app in _all) {
        BOOL system=[app[@"system"] boolValue],disabled=[app[@"disabled"] boolValue];
        if ((scope==0 && system) || (scope==1 && !system) || (scope==2 && !disabled)) continue;
        if (_search.text.length && [app[@"id"] rangeOfString:_search.text options:NSCaseInsensitiveSearch].location==NSNotFound) continue;
        NSMutableDictionary *row=[app mutableCopy]; row[@"icon"]=@2; row[@"action"]=@YES; [rows addObject:row];
    }
    _items=rows; [_table reloadData];
    [self message:[NSString stringWithFormat:@"%lu 个应用 · 系统与管家应用受保护",(unsigned long)_items.count]];
}
- (void)searchBar:(UISearchBar *)search textDidChange:(NSString *)text { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)search { [search resignFirstResponder]; }
- (void)installHelp {
    JMFiles *files=[JMFiles new]; files.ip=self.ip; files.local=YES;
    [self.navigationController pushViewController:files animated:YES];
}
- (void)select:(NSDictionary *)app {
    [_search resignFirstResponder];
    BOOL protected=JMProtectedPackage(app);
    NSArray *options=protected ? @[@"应用详情",@"在投影仪上启动"] : @[@"应用详情",@"在投影仪上启动",@"强行停止",@"清除应用数据",[app[@"disabled"] boolValue] ? @"启用" : @"停用",@"卸载"];
    __weak JMApps *weak=self;
    [self choose:app[@"id"] options:options destructive:protected ? -1 : 5 done:^(NSInteger index) {
        JMApps *page=weak; if (!page) return;
        if (index<2) { [page action:index app:app]; return; }
        NSString *warning=index==3 ? @"将永久删除该应用的登录、设置及全部数据。" : index==5 ? @"将从投影仪卸载该应用，其数据也会被删除。" : @"将改变投影仪上该应用的运行状态。";
        [page confirm:options[index] text:[NSString stringWithFormat:@"%@\n%@\n%@",page.ip,app[@"id"],warning] action:^{ [weak action:index app:app]; }];
    }];
}
- (void)action:(NSInteger)index app:(NSDictionary *)app {
    NSString *pkg=app[@"id"]; if (!JMPackageID(pkg) || (index>=2 && JMProtectedPackage(app))) return;
    NSString *q=JMQuote(pkg),*command=nil,*expected=nil;
    if (index==0) command=[NSString stringWithFormat:@"dumpsys package %@",q];
    else if (index==1) { command=[NSString stringWithFormat:@"monkey -p %@ -c android.intent.category.LAUNCHER 1",q]; expected=@"Events injected: 1"; }
    else {
        NSString *op=index==2 ? @"am force-stop" : index==3 ? @"pm clear" : index==4 ? ([app[@"disabled"] boolValue] ? @"pm enable" : @"pm disable-user --user 0") : @"pm uninstall";
        command=[NSString stringWithFormat:@"pm list packages -3 %@ | grep -Fxq %@ && %@ %@",q,JMQuote([@"package:" stringByAppendingString:pkg]),op,q];
        expected=index==3 || index==5 ? @"Success" : index==4 ? ([app[@"disabled"] boolValue] ? @"new state: enabled" : @"new state: disabled-user") : nil;
    }
    __weak JMApps *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) {
        NSString *text=[adb execute:command ip:ip identity:[JMKeychain new]];
        if (text && expected && [text rangeOfString:expected].location==NSNotFound) { adb.problem=text.length ? text : @"设备未确认操作成功。"; return nil; }
        return text;
    } done:^(id text) {
        JMApps *page=weak; if (!page) return;
        if (index==0) { JMTextPage *details=[JMTextPage new]; details.ip=page.ip; details.title=@"应用详情"; details.content=text; [page.navigationController pushViewController:details animated:YES]; }
        else if (index>=2) [page refresh];
        else [page message:@"已发送启动请求 · 无桌面入口的应用可能无法启动"];
    }];
}
@end
