#import "JMDevices.h"

static NSString *serial(NSDictionary *device) {
    NSString *sn = [device[@"sn"] uppercaseString];
    if (!sn.length || [sn isEqual:@"UNKNOWN"] || [sn isEqual:@"NULL"] ||
        ![sn stringByReplacingOccurrencesOfString:@"0" withString:@""].length) return nil;
    return sn;
}

NSArray *JMRemember(NSArray *history, NSDictionary *device) {
    NSMutableArray *updated = [NSMutableArray array];
    NSString *sn = serial(device);
    for (NSDictionary *old in history) {
        if ([old[@"ip"] isEqual:device[@"ip"]]) {
            if (!sn && serial(old)) {
                NSMutableDictionary *merged = [device mutableCopy];
                merged[@"sn"] = old[@"sn"];
                device = merged;
            }
        } else if (![sn isEqual:serial(old)] && updated.count < 19) [updated addObject:old];
    }
    [updated insertObject:device atIndex:0];
    return updated;
}

NSString *JMDeviceLabel(NSDictionary *device) {
    return [NSString stringWithFormat:@"%@   %@", device[@"model"] ?: @"JMGO", device[@"ip"]];
}
