#import "JMRemote.h"
#include <arpa/inet.h>
#include <unistd.h>

@implementation JMRemote {
    JMChannel *_channel;
    dispatch_queue_t _writer;
    NSUInteger _queued;
}
- (instancetype)init {
    if ((self = [super init])) _writer = dispatch_queue_create("jmgo.classic.send", DISPATCH_QUEUE_SERIAL);
    return self;
}
- (BOOL)connecting { return _channel && !_ready; }
- (void)disconnect {
    JMChannel *channel = _channel;
    _channel = nil;
    _ready = NO;
    _queued = 0;
    // Allow the last UP to leave before closing the transport.
    if (channel) dispatch_async(_writer, ^{ [channel cancel]; });
}
- (void)send:(NSData *)frame {
    if (!_ready || !frame) return;
    JMChannel *channel = _channel;
    if (_queued >= 32) { [channel cancel]; return; }
    _queued++;
    dispatch_async(_writer, ^{
        if (!channel.cancelled) {
            if (![channel send:frame]) [channel cancel];
            else usleep(22000);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (self->_channel == channel) self->_queued--; });
    });
}
- (void)tap:(JMKey)key {
    [self send:JMKeyFrame(key, YES)];
    [self send:JMKeyFrame(key, NO)];
}
- (void)connect:(NSString *)ip {
    [self connect:ip port:9005];
}
- (void)connect:(NSString *)ip port:(uint16_t)port {
    [self disconnect];
    JMChannel *channel = _channel = [JMChannel new];
    if (_changed) _changed(NO, @"连接中…");
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if ([channel connectIP:ip port:port]) [self listen:channel];
        [channel cancel];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_channel != channel) return;
            self->_ready = NO;
            self->_channel = nil;
            if (self.changed) self.changed(NO, @"连接中断");
        });
    });
}
- (void)listen:(JMChannel *)channel {
    JMDecoder *decoder = [JMDecoder new];
    BOOL ready = NO;
    NSTimeInterval deadline = JMNow()+5, ping = JMNow()+30;
    while (!channel.cancelled) @autoreleasepool {
        NSTimeInterval now = JMNow();
        if (deadline && now >= deadline) return;
        if (now >= ping) {
            ping = now+30; deadline = now+12;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_channel == channel) [self send:JMPingFrame()];
            });
        }
        NSData *chunk = [channel receiveUpTo:8192 until:deadline ?: ping];
        if (!chunk) return;
        if (!chunk.length) continue;
        NSArray *messages = [decoder append:chunk];
        if (!messages) return;
        for (NSArray *message in messages) {
            if ([message[0] isEqual:@"sysconfig"] && !ready) {
                NSData *json = [message[1] dataUsingEncoding:NSUTF8StringEncoding];
                id info = [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
                if (![info isKindOfClass:[NSDictionary class]]) return;
                NSString *model = info[@"product_model"];
                if (![model isKindOfClass:[NSString class]] || !model.length) model = @"JMGO";
                ready = YES;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (self->_channel != channel) return;
                    self->_ready = YES;
                    if (self.changed) self.changed(YES, model);
                });
            }
            if (ready) deadline = 0;
        }
    }
}
@end

@implementation JMDiscovery {
    @private NSUInteger _generation;
}
+ (NSDictionary *)answer:(NSString *)text ip:(NSString *)ip {
    NSArray *parts = [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSString *s in parts) if (s.length) [tokens addObject:s];
    if (tokens.count < 3 || ![tokens[0] isEqual:@"_anymote._tcp"] || ![JMChannel validIP:ip]) return nil;
    return @{@"ip":ip, @"model":tokens[1], @"sn":tokens.count > 4 ? tokens[4] : @""};
}
- (void)stop { @synchronized (self) { _generation++; } }
- (BOOL)current:(NSUInteger)generation { @synchronized (self) { return _generation == generation; } }
- (void)search:(void (^)(NSDictionary *))found done:(void (^)(void))done {
    [self stop];
    NSUInteger generation = _generation;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        int fd = socket(AF_INET, SOCK_DGRAM, 0), yes = 1;
        struct timeval timeout = {0, 250000};
        struct sockaddr_in dest = {.sin_len=sizeof(dest), .sin_family=AF_INET, .sin_port=htons(9101),
                                   .sin_addr.s_addr=INADDR_BROADCAST};
        const char query[] = "discover _anymote._tcp 9101\n";
        NSTimeInterval end = JMNow()+9, next = 0;
        NSMutableSet *seen = [NSMutableSet set];
        if (fd >= 0 && !setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, sizeof(yes)) &&
            !setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout))) {
            while ([self current:generation] && JMNow() < end) @autoreleasepool {
                if (JMNow() >= next) {
                    if (sendto(fd, query, sizeof(query)-1, 0, (struct sockaddr *)&dest, sizeof(dest)) < 0) break;
                    next = JMNow()+3;
                }
                char buf[1024], ip[INET_ADDRSTRLEN];
                struct sockaddr_in source;
                socklen_t size = sizeof(source);
                ssize_t n = recvfrom(fd, buf, sizeof(buf), 0, (struct sockaddr *)&source, &size);
                if (n < 0 && errno != EAGAIN && errno != EINTR) break;
                if (n <= 0 || !inet_ntop(AF_INET, &source.sin_addr, ip, sizeof ip)) continue;
                NSString *address = [NSString stringWithUTF8String:ip];
                if ([seen containsObject:address]) continue;
                NSString *text = [[NSString alloc] initWithBytes:buf length:n encoding:NSUTF8StringEncoding];
                NSDictionary *device = [JMDiscovery answer:text ip:address];
                if (device) {
                    [seen addObject:address];
                    dispatch_async(dispatch_get_main_queue(), ^{ if ([self current:generation]) found(device); });
                }
            }
        }
        if (fd >= 0) close(fd);
        dispatch_async(dispatch_get_main_queue(), ^{ if ([self current:generation]) done(); });
    });
}
@end
