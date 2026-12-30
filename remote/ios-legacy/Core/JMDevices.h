#import <Foundation/Foundation.h>

// History is newest first. A discovery response alone never changes the active host.
NSArray *JMRemember(NSArray *history, NSDictionary *device);
NSString *JMDeviceLabel(NSDictionary *device);
