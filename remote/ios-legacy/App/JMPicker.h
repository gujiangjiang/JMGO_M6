#import <UIKit/UIKit.h>

@interface JMPicker : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) void (^selectDevice)(NSDictionary *device);
@property (nonatomic, copy) void (^forgetIP)(NSString *ip);
@end
