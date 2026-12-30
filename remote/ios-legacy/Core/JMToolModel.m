#import "JMToolModel.h"
#import "JMADB.h"

NSString *JMBytes(unsigned long long n) {
    if (n>=1024*1024*1024ULL) return [NSString stringWithFormat:@"%.1f GiB",n/(1024.0*1024*1024)];
    if (n>=1024*1024) return [NSString stringWithFormat:@"%.1f MiB",n/(1024.0*1024)];
    if (n>=1024) return [NSString stringWithFormat:@"%.1f KiB",n/1024.0];
    return [NSString stringWithFormat:@"%llu B",n];
}
NSString *JMStatusCommand(void) {
    return @"printf 'MODEL='; getprop ro.product.model\nprintf 'ANDROID='; getprop ro.build.version.release\nprintf 'FIRMWARE='; getprop ro.build.version.incremental\nprintf 'SERIAL='; getprop ro.serialno\nprintf 'UP='; cat /proc/uptime\ngrep '^cpu ' /proc/stat\nsleep 1\ngrep '^cpu ' /proc/stat\ncat /proc/meminfo\ndf -k /data";
}
static NSArray *fields(NSString *s) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *p in [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) if (p.length) [out addObject:p];
    return out;
}
NSArray *JMStatusRows(NSString *text) {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    unsigned long long first=0,idleFirst=0,last=0,idleLast=0,total=0,avail=0,fallback=0;
    BOOL available = NO, validCPU = NO; NSString *storage = @"不可用";
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSRange eq = [line rangeOfString:@"="];
        if (eq.location != NSNotFound) info[[line substringToIndex:eq.location]] = [line substringFromIndex:eq.location+1];
        NSArray *f = fields(line);
        if (f.count < 2) continue;
        long long value = [f[1] longLongValue];
        if (value < 0 || value > 1000000000000LL) continue;
        if ([f[0] isEqual:@"cpu"] && f.count>=6) {
            unsigned long long ticks=0,idle=0;
            for (NSUInteger i=1;i<MIN((NSUInteger)9,f.count);i++) ticks += [f[i] longLongValue];
            idle = [f[4] longLongValue]+[f[5] longLongValue];
            if (!first) { first=ticks; idleFirst=idle; }
            else { last=ticks; idleLast=idle; validCPU=last>first && idleLast>=idleFirst && idleLast-idleFirst<=last-first; }
        } else if ([f[0] isEqual:@"MemTotal:"]) total=value;
        else if ([f[0] isEqual:@"MemAvailable:"]) { avail=value; available=YES; }
        else if ([@[@"MemFree:",@"Buffers:",@"Cached:"] containsObject:f[0]]) fallback+=value;
        if (f.count>=6 && [f.lastObject isEqual:@"/data"]) {
            long long size=[f[1] longLongValue], free=[f[3] longLongValue];
            if (size>0 && free>=0 && size>=free) storage=[NSString stringWithFormat:@"可用 %@ / %@",JMBytes(free*1024ULL),JMBytes(size*1024ULL)];
        }
    }
    if (!available) avail=MIN(total,fallback);
    NSString *cpu = validCPU ? [NSString stringWithFormat:@"%llu%%",100-100*(idleLast-idleFirst)/(last-first)] : @"不可用";
    NSString *memory = total && avail<=total ? [NSString stringWithFormat:@"已用 %@ / %@%@",JMBytes((total-avail)*1024),JMBytes(total*1024),available ? @"" : @"（估算）"] : @"不可用";
    long long seconds=[info[@"UP"] longLongValue];
    return @[@{@"title":@"设备型号",@"detail":info[@"MODEL"] ?: @"不可用"},
        @{@"title":@"Android",@"detail":info[@"ANDROID"] ?: @"不可用"},
        @{@"title":@"固件版本",@"detail":info[@"FIRMWARE"] ?: @"不可用"},
        @{@"title":@"序列号",@"detail":info[@"SERIAL"] ?: @"不可用"},
        @{@"title":@"CPU 使用率 · 1 秒采样",@"detail":cpu},
        @{@"title":@"内存",@"detail":memory}, @{@"title":@"内部存储 /data",@"detail":storage},
        @{@"title":@"连续运行",@"detail":seconds>0 ? [NSString stringWithFormat:@"%lld 天 %lld 小时 %lld 分",seconds/86400,seconds/3600%24,seconds/60%60] : @"不可用"}];
}
NSArray *JMPackages(NSString *text) {
    NSArray *lines = [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsSeparatedByString:@"\n"];
    NSUInteger system=[lines indexOfObject:@":system"],disabled=[lines indexOfObject:@":disabled"];
    if (system==NSNotFound || disabled==NSNotFound || system>=disabled || ![lines.lastObject isEqual:@":end"]) return nil;
    NSSet *off=[NSSet setWithArray:[lines subarrayWithRange:NSMakeRange(disabled+1,lines.count-disabled-1)]];
    NSMutableArray *result=[NSMutableArray array]; NSMutableSet *seen=[NSMutableSet set];
    for (NSUInteger i=0;i<disabled;i++) {
        NSString *line=lines[i]; if (![line hasPrefix:@"package:"]) continue;
        NSString *pkg=[line substringFromIndex:8];
        if (!JMPackageID(pkg) || [seen containsObject:pkg]) continue;
        [seen addObject:pkg];
        [result addObject:@{@"title":pkg,@"id":pkg,@"system":@(i>system),@"disabled":@([off containsObject:line]),
            @"detail":[NSString stringWithFormat:@"%@%@",i>system ? @"系统应用 · 只读" : @"用户应用",[off containsObject:line] ? @" · 已停用" : @""]}];
    }
    return [result sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [a[@"id"] compare:b[@"id"]]; }];
}
BOOL JMProtectedPackage(NSDictionary *app) {
    return [app[@"system"] boolValue] || [app[@"id"] hasPrefix:@"com.gujiangjiang.jmgocontrol"] || !JMPackageID(app[@"id"]);
}
