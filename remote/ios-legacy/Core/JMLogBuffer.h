#import <Foundation/Foundation.h>

@interface JMLogBuffer : NSObject
- (void)append:(NSData *)chunk;
- (void)clear;
- (NSString *)snapshot;
@end
