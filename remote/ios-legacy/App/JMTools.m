#import "JMTools.h"
#import "JMPreview.h"

@implementation JMTools
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"投影工具箱";
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"返回遥控" style:UIBarButtonItemStyleBordered target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem=nil;
    _items=@[
        @{@"title":@"设备状态",@"detail":@"CPU、内存、存储、系统及运行时间",@"icon":@0,@"action":@YES},
        @{@"title":@"远程截图",@"detail":@"单张抓取、手动刷新、缩放与导出",@"icon":@1,@"action":@YES},
        @{@"title":@"应用管理",@"detail":@"搜索、详情、启动与用户应用管理",@"icon":@2,@"action":@YES},
        @{@"title":@"文件管理",@"detail":@"共享存储 / 本地文件 · 传输及安装 APK",@"icon":@3,@"action":@YES},
        @{@"title":@"实时日志",@"detail":@"绿色终端、等级筛选、暂停与导出",@"icon":@4,@"action":@YES}];
    [self message:@"均需授权 ADB 5555 · 不需要管家或 PIN"];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)select:(NSDictionary *)item {
    NSInteger kind=[item[@"icon"] integerValue];
    if (kind==1) {
        JMPreview *preview=[JMPreview new]; preview.ip=self.ip;
        [self presentViewController:preview animated:YES completion:nil]; return;
    }
    JMToolPage *page=kind==0 ? [JMStatus new] : kind==2 ? [JMApps new] : kind==3 ? [JMFiles new] : [JMLogs new];
    page.ip=self.ip; [self.navigationController pushViewController:page animated:YES];
}
@end
