#import <UIKit/UIKit.h>
#import "JMAnymote.h"

@interface JMMetal : UIView
@end

@interface JMCap : UIButton
+ (instancetype)cap:(NSString *)label key:(NSInteger)key;
@end

@interface JMDial : UIControl
@property (nonatomic, copy) void (^press)(JMKey key, BOOL down);
- (void)releaseDirection;
@end

@interface JMDisplay : UIButton
- (void)show:(NSString *)name detail:(NSString *)detail ready:(BOOL)ready;
@end
