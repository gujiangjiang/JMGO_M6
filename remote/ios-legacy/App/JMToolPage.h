#import <UIKit/UIKit.h>
#import "JMADB.h"
#import "JMMetal.h"
#import "JMToolModel.h"

@interface JMToolPage : UIViewController {
@protected
    UIView *_body;
    UILabel *_status;
    NSMutableArray *_buttons;
    BOOL _busy, _visible;
}
@property (nonatomic, copy) NSString *ip;
- (JMCap *)button:(NSString *)title action:(SEL)action;
- (void)message:(NSString *)message;
- (void)run:(id (^)(JMADB *adb, NSString *ip))work done:(void (^)(id value))done;
- (void)stop;
- (void)share:(id)item;
- (void)notice:(NSString *)title text:(NSString *)text;
@end

@interface JMToolList : JMToolPage <UITableViewDataSource, UITableViewDelegate> {
@protected
    UITableView *_table;
    NSArray *_items;
}
- (void)select:(NSDictionary *)item;
@end

UIImage *JMToolIcon(NSInteger kind);
