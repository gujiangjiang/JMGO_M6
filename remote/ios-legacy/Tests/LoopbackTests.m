#import "JMRemote.h"
#include <arpa/inet.h>
#include <assert.h>
#include <unistd.h>

@interface JMRemote (LocalEndpoint)
- (void)connect:(NSString *)ip port:(uint16_t)port;
@end

static void projector(int listener) {
    int fd = accept(listener, NULL, NULL);
    assert(fd >= 0);
    close(listener);
    // The first response is not enough to enable keys. Split sysconfig across writes.
    const uint8_t volume[] = {15,26,13,10,11,10,6,'v','o','l','u','m','e',18,1,'7'};
    const char json[] = "{\"product_model\":\"JmGO_M6\"}";
    uint8_t size = sizeof(json)-1;
    uint8_t header[] = {size+17,26,size+15,10,size+13,10,9,'s','y','s','c','o','n','f','i','g',18,size};
    assert(write(fd, volume, sizeof volume) == sizeof volume);
    assert(write(fd, header, sizeof header) == sizeof header);
    assert(write(fd, json, size) == size);
    uint8_t bytes[18];
    assert(recv(fd,bytes,sizeof bytes,MSG_WAITALL) == sizeof bytes);
    const uint8_t tap[] = {8,18,6,10,4,8,23,16,1,8,18,6,10,4,8,23,16,0};
    assert(!memcmp(bytes,tap,sizeof tap));
    close(fd);
}

void testLoopback(void) {
    int listener = socket(AF_INET,SOCK_STREAM,0);
    struct sockaddr_in address = {.sin_len=sizeof(address), .sin_family=AF_INET,
                                  .sin_addr.s_addr=htonl(INADDR_LOOPBACK)};
    socklen_t size = sizeof address;
    assert(listener >= 0 && !bind(listener,(struct sockaddr *)&address,size));
    assert(!getsockname(listener,(struct sockaddr *)&address,&size) && !listen(listener,1));
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ projector(listener); });
    JMRemote *client = [JMRemote new];
    __weak JMRemote *weak = client;
    __block BOOL tapped = NO, closed = NO;
    client.changed = ^(BOOL ready, NSString *status) {
        if (ready) {
            assert(!tapped && weak.ready && [status isEqual:@"JmGO_M6"]);
            tapped = YES;
            [weak tap:JMOK];
        } else if (!weak.connecting) closed = YES;
    };
    [client connect:@"127.0.0.1" port:ntohs(address.sin_port)];
    [client tap:JMHome]; // before sysconfig, must not reach the socket
    NSTimeInterval end = JMNow()+6;
    while (!closed && JMNow()<end)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    assert(closed && tapped && !client.ready);
    puts("Loopback: sysconfig, key down/up and disconnection passed");
}
