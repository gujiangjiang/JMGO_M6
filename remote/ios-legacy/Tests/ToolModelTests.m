#import "JMToolModel.h"
#import "JMLogBuffer.h"
#include <assert.h>

void testToolModels(void) {
    assert([JMBytes(1024) isEqual:@"1.0 KiB"]);
    NSArray *apps=JMPackages(@"package:com.example.a\n:system\npackage:android.system.app\n:disabled\npackage:com.example.a\n:end\n");
    assert(apps.count==2 && [apps[1][@"disabled"] boolValue] && JMProtectedPackage(apps[0]) && !JMProtectedPackage(apps[1]));
    assert(!JMPackages(@"package:com.example.a\n:system\n:disabled"));
    assert(JMProtectedPackage(@{@"id":@"com.gujiangjiang.jmgocontrol.server",@"system":@NO}));
    NSArray *stats=JMStatusRows(@"MODEL=JmGO_M6\nANDROID=7.0\nFIRMWARE=1.0.53\nUP=90061.2 5\ncpu 10 0 10 60 20 0 0 0\ncpu 20 0 20 90 30 0 0 0\nMemTotal: 1024 kB\nMemAvailable: 256 kB\n/dev/block/x 1024 256 768 25% /data\n");
    assert([stats[0][@"detail"] isEqual:@"JmGO_M6"] && [stats[4][@"detail"] isEqual:@"34%"]);
    assert([stats[5][@"detail"] rangeOfString:@"768.0 KiB"].location!=NSNotFound);
    assert([stats[6][@"detail"] rangeOfString:@"768.0 KiB"].location!=NSNotFound);
    assert([JMStatusRows(@"")[4][@"detail"] isEqual:@"不可用"]);
    JMLogBuffer *logs=[JMLogBuffer new]; NSData *han=[@"中文" dataUsingEncoding:NSUTF8StringEncoding];
    [logs append:[han subdataWithRange:NSMakeRange(0,4)]];
    assert([[logs snapshot] isEqual:@"中"]);
    [logs append:[han subdataWithRange:NSMakeRange(4,2)]];
    assert([[logs snapshot] isEqual:@"中文"]);
    for (int i=0;i<20000;i++) [logs append:[@"中文日志0123456789\n" dataUsingEncoding:NSUTF8StringEncoding]];
    assert([[logs snapshot] lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=128*1024);
    [logs clear]; assert([[logs snapshot] isEqual:@""]);
    NSMutableData *huge=[NSMutableData data];
    for (int i=0;i<22000;i++) [huge appendData:han];
    [logs append:huge];
    NSString *snapshot=[logs snapshot];
    assert(snapshot.length && [snapshot lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=128*1024);
    assert([snapshot rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"中文"] invertedSet]].location==NSNotFound);
}
