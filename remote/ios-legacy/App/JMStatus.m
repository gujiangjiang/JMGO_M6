#import "JMTools.h"
#import "JMKeychain.h"

@implementation JMStatus
- (void)viewDidLoad { [super viewDidLoad]; self.title=@"设备状态"; [self button:@"刷新状态" action:@selector(refresh)]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; if (!_items) [self refresh]; }
- (void)refresh {
    __weak JMStatus *weak=self;
    [self run:^id(JMADB *adb,NSString *ip) {
        NSString *text=[adb execute:JMStatusCommand() ip:ip identity:[JMKeychain new]];
        return text ? JMStatusRows(text) : nil;
    } done:^(id rows) {
        JMStatus *page=weak; if (!page) return;
        page->_items=rows; [page->_table reloadData];
        [page message:@"已更新 · CPU 为本次 1 秒采样，非持续监控"];
    }];
}
@end
