#import "JMChannel.h"
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <unistd.h>

NSTimeInterval JMNow(void) { return [NSProcessInfo processInfo].systemUptime; }

@implementation JMChannel {
    int _fd;
    BOOL _cancelled;
}
- (instancetype)init {
    if ((self = [super init])) _fd = -1;
    return self;
}
- (void)dealloc { if (_fd >= 0) close(_fd); }
- (BOOL)cancelled { @synchronized (self) { return _cancelled; } }
- (void)cancel {
    @synchronized (self) {
        _cancelled = YES;
        if (_fd >= 0) shutdown(_fd, SHUT_RDWR);
    }
}
+ (BOOL)validIP:(NSString *)ip {
    struct in_addr a;
    if (!ip.length || ip.length > 15 || inet_pton(AF_INET, ip.UTF8String, &a) != 1) return NO;
    uint32_t n = ntohl(a.s_addr);
    return (n >> 24) != 0 && (n >> 28) < 14 && strlen(ip.UTF8String) == ip.length;
}
- (int)waitFor:(short)events until:(NSTimeInterval)end {
    struct pollfd p = {_fd, events, 0};
    while (!self.cancelled) {
        double remain = end - JMNow();
        if (remain <= 0) return 0;
        int result = poll(&p, 1, (int)(remain * 1000) + 1);
        if (result < 0 && errno == EINTR) continue;
        if (result <= 0) return result;
        return p.revents & events ? 1 : -1;
    }
    return -1;
}
- (BOOL)connectIP:(NSString *)ip port:(uint16_t)port {
    if (![JMChannel validIP:ip]) return NO;
    struct sockaddr_in addr = {.sin_len=sizeof(addr), .sin_family=AF_INET, .sin_port=htons(port)};
    inet_pton(AF_INET, ip.UTF8String, &addr.sin_addr);
    @synchronized (self) {
        if (_cancelled || _fd >= 0) return NO;
        _fd = socket(AF_INET, SOCK_STREAM, 0);
    }
    int one = 1, error = 0;
    socklen_t size = sizeof(error);
    if (_fd < 0 || fcntl(_fd, F_SETFL, O_NONBLOCK) < 0 ||
        setsockopt(_fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one))) return NO;
    setsockopt(_fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    if (connect(_fd, (struct sockaddr *)&addr, sizeof(addr)) && errno != EINPROGRESS) return NO;
    return [self waitFor:POLLOUT until:JMNow()+5] == 1 &&
           !getsockopt(_fd, SOL_SOCKET, SO_ERROR, &error, &size) && !error;
}
- (BOOL)send:(NSData *)data {
    NSTimeInterval end = JMNow()+5;
    const uint8_t *p = data.bytes;
    NSUInteger left = data.length;
    while (left) {
        if ([self waitFor:POLLOUT until:end] != 1) return NO;
        ssize_t n = send(_fd, p, left, 0);
        if (n < 0 && (errno == EAGAIN || errno == EINTR)) continue;
        if (n <= 0) return NO;
        p += n; left -= n;
    }
    return YES;
}
- (NSData *)receiveUpTo:(NSUInteger)limit until:(NSTimeInterval)end {
    uint8_t buffer[8192];
    for (;;) {
        int status = [self waitFor:POLLIN until:end];
        if (status == 0) return [NSData data]; // timeout; nil means EOF or error
        if (status < 0) return nil;
        ssize_t n = recv(_fd, buffer, MIN(limit, sizeof buffer), 0);
        if (n < 0 && (errno == EAGAIN || errno == EINTR)) continue;
        return n > 0 ? [NSData dataWithBytes:buffer length:n] : nil;
    }
}
@end
