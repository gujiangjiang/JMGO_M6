#import "JMPad.h"

@interface JMApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation JMApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [JMPad new];
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)applicationDidBecomeActive:(UIApplication *)app { [(JMPad *)self.window.rootViewController activate]; }
- (void)applicationWillResignActive:(UIApplication *)app { [(JMPad *)self.window.rootViewController pause]; }
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url sourceApplication:(NSString *)source annotation:(id)annotation {
    if (!url.isFileURL) return NO;
    NSString *documents=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) objectAtIndex:0];
    if (![[url.path stringByStandardizingPath] hasPrefix:[documents stringByAppendingString:@"/"]]) return NO;
    [[[UIAlertView alloc] initWithTitle:@"已接收文件" message:@"可在「工具箱 → 文件管理 → 本地文件 → Inbox」查看；不会自动上传或安装。"
        delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([JMApp class])); }
}
