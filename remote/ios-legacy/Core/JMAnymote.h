#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, JMKey) {
    JMHome = 3, JMBack = 4, JMUp = 19, JMDown = 20, JMLeft = 21, JMRight = 22,
    JMOK = 23, JMLouder = 24, JMQuieter = 25, JMPower = 26, JMMenu = 82,
    JMSettings = 145, JMMouse = 272, JMNut = 605, JM3D = 606, JMMute = 2009
};

NSData *JMKeyFrame(JMKey key, BOOL down);
NSData *JMTextFrame(NSString *text);
NSData *JMMoveFrame(int32_t dx, int32_t dy);
NSData *JMPingFrame(void);

// One decoder per TCP connection. nil indicates a malformed stream.
@interface JMDecoder : NSObject
- (NSArray *)append:(NSData *)bytes;
@end
