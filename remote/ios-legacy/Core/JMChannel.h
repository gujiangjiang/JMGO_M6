#import <Foundation/Foundation.h>

// One TCP session; perform I/O off the main thread. cancel wakes pending I/O.
@interface JMChannel : NSObject
+ (BOOL)validIP:(NSString *)ip;
- (BOOL)connectIP:(NSString *)ip port:(uint16_t)port;
- (BOOL)send:(NSData *)data;
- (NSData *)receiveUpTo:(NSUInteger)limit until:(NSTimeInterval)end;
- (void)cancel;
@property (atomic, readonly) BOOL cancelled;
@end
NSTimeInterval JMNow(void);
