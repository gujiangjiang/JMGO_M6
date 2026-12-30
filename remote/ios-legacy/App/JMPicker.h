#import <UIKit/UIKit.h>

@interface JMPicker : UITableViewController
@property (nonatomic, copy) void (^selectDevice)(NSDictionary *device);
@property (nonatomic, copy) void (^forgetIP)(NSString *ip);
@end
