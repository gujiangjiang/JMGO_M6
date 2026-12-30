#import "JMChannel.h"

@protocol JMIdentity <NSObject>
- (NSData *)signature:(NSData *)token;
- (NSData *)publicMessage;
@end

// One foreground request, fixed service. Call off the main thread.
@interface JMCapture : JMChannel
@property (nonatomic, copy) void (^needsApproval)(void);
@property (nonatomic, readonly) NSString *problem;
- (NSData *)capture:(NSString *)ip identity:(id<JMIdentity>)identity;
@end

NSData *JMAndroidPublicKey(NSData *der);
