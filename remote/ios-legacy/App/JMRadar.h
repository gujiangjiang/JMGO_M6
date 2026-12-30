#import <UIKit/UIKit.h>

// Native vector equivalent of a rotating SVG radar; no web view or frame timer.
@interface JMRadar : UIControl
@property (nonatomic, assign, getter=isScanning) BOOL scanning;
@property (nonatomic, copy) NSString *message;
@end
