#import <CoreGraphics/CoreGraphics.h>
#import "JMAnymote.h"

// UIKit-independent geometry and the exact artwork used by the on-device dial.
JMKey JMDialKeyAtPoint(CGRect bounds, CGPoint point);
void JMDrawDial(CGContextRef context, CGRect bounds, JMKey pressed);
