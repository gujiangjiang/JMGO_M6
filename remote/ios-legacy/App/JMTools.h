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
@property (nonatomic, copy) NSString *destination;
@end
@interface JMLogs : JMToolPage
@end
