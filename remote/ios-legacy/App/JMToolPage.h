#import <UIKit/UIKit.h>
#import "JMADB.h"
#import "JMMetal.h"
#import "JMToolModel.h"

@interface JMToolPage : UIViewController <UIActionSheetDelegate, UIAlertViewDelegate> {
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
- (void)taskFailed;
- (void)share:(id)item;
- (void)notice:(NSString *)title text:(NSString *)text;
- (void)choose:(NSString *)title options:(NSArray *)options destructive:(NSInteger)index done:(void (^)(NSInteger index))done;
- (void)confirm:(NSString *)title text:(NSString *)text action:(void (^)(void))action;
- (void)prompt:(NSString *)title text:(NSString *)text initial:(NSString *)initial done:(void (^)(NSString *value))done;
@end

@interface JMTextPage : JMToolPage
@property (nonatomic, copy) NSString *content;
@end

@interface JMToolList : JMToolPage <UITableViewDataSource, UITableViewDelegate> {
@protected
    UITableView *_table;
    NSArray *_items;
}
- (void)select:(NSDictionary *)item;
@end

UIImage *JMToolIcon(NSInteger kind);
