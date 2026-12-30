#import <Foundation/Foundation.h>

NSString *JMStatusCommand(void);
NSArray *JMStatusRows(NSString *text);
NSArray *JMPackages(NSString *text);
NSString *JMBytes(unsigned long long bytes);
BOOL JMProtectedPackage(NSDictionary *app);
