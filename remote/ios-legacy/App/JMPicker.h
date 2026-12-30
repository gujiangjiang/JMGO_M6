#import <UIKit/UIKit.h>

@interface JMPicker : UITableViewController
@property (nonatomic, copy) void (^selectDevice)(NSDictionary *device);
@end
