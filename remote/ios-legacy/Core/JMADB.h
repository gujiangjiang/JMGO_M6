#import "JMChannel.h"

@protocol JMIdentity <NSObject>
- (NSData *)signature:(NSData *)token;
- (NSData *)publicMessage;
@end

// Single stream/session. All I/O off the main thread; cancel is thread-safe.
@interface JMADB : JMChannel
@property (nonatomic, copy) void (^needsApproval)(void);
@property (nonatomic, copy) NSString *problem;
@property (nonatomic, readonly) BOOL ended;
- (BOOL)open:(NSString *)service ip:(NSString *)ip identity:(id<JMIdentity>)identity;
- (NSData *)readChunkUntil:(NSTimeInterval)deadline;
- (BOOL)writeStream:(NSData *)data;
- (NSData *)readExact:(NSUInteger)count until:(NSTimeInterval)deadline;
- (NSData *)collect:(NSUInteger)limit timeout:(NSTimeInterval)timeout;
- (NSString *)execute:(NSString *)command ip:(NSString *)ip identity:(id<JMIdentity>)identity;
@end

@interface JMADB (Sync)
- (NSArray *)files:(NSString *)path ip:(NSString *)ip identity:(id<JMIdentity>)identity;
- (BOOL)download:(NSString *)path to:(NSString *)local ip:(NSString *)ip identity:(id<JMIdentity>)identity;
- (BOOL)upload:(NSString *)local to:(NSString *)path ip:(NSString *)ip identity:(id<JMIdentity>)identity;
@end

NSData *JMAndroidPublicKey(NSData *der);
NSString *JMQuote(NSString *value);
BOOL JMStoragePath(NSString *path, BOOL allowRoot);
BOOL JMPackageID(NSString *value);
extern const NSUInteger JMTransferLimit;
