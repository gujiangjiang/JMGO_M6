#import "JMAnymote.h"
#import "JMChannel.h"

// All public entry points and notifications on the main thread.
@interface JMRemote : NSObject
@property (nonatomic, copy) void (^changed)(BOOL ready, NSString *status);
@property (nonatomic, readonly) BOOL ready;
@property (nonatomic, readonly) BOOL connecting;
- (void)connect:(NSString *)ip;
- (void)disconnect;
- (void)send:(NSData *)frame;
- (void)tap:(JMKey)key;
@end

@interface JMDiscovery : NSObject
+ (NSDictionary *)answer:(NSString *)text ip:(NSString *)ip;
- (void)search:(void (^)(NSDictionary *device))found done:(void (^)(void))done;
- (void)stop;
@end
