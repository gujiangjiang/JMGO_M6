#import "JMToolPage.h"

@interface JMTools : JMToolList
@end
@interface JMStatus : JMToolList
@end
@interface JMApps : JMToolList
@end
@interface JMFiles : JMToolList
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) BOOL local;
@end
@interface JMLogs : JMToolPage
@end
