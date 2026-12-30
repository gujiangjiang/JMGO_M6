#import "JMADB.h"

// One foreground request, fixed service. Call off the main thread.
@interface JMCapture : JMADB
- (NSData *)capture:(NSString *)ip identity:(id<JMIdentity>)identity;
@end
