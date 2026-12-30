#import "JMPreview.h"
#import "JMMetal.h"
#import "JMKeychain.h"
#import <ImageIO/ImageIO.h>

@interface JMPreview () <UIScrollViewDelegate>
@end
@implementation JMPreview {
    UIScrollView *_zoom;
    UIImageView *_picture;
    UILabel *_status;
    JMCapture *_request;
    JMCap *_refresh, *_close;
}
- (void)loadView { self.view = [[JMMetal alloc] initWithFrame:[UIScreen mainScreen].applicationFrame]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _close = [JMCap cap:@"返回" key:0];
    _refresh = [JMCap cap:@"刷新" key:0];
    [_close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [_refresh addTarget:self action:@selector(refresh) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_refresh]; [self.view addSubview:_close];
    _zoom = [UIScrollView new];
    _zoom.delegate = self;
    _zoom.maximumZoomScale = 4;
    _zoom.backgroundColor = [UIColor blackColor];
    _picture = [UIImageView new];
    _picture.contentMode = UIViewContentModeScaleAspectFit;
    [_zoom addSubview:_picture];
    [self.view addSubview:_zoom];
    _status = [UILabel new];
    _status.backgroundColor = [UIColor clearColor];
    _status.textColor = [UIColor whiteColor];
    _status.font = [UIFont boldSystemFontOfSize:15];
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 3;
    [self.view addSubview:_status];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(inactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_request && !_picture.image) [self refresh];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    _close.frame = CGRectMake(10,6,size.width/2-10,50);
    _refresh.frame = CGRectOffset(_close.frame,size.width/2-10,0);
    _status.frame = CGRectMake(14,size.height-76,size.width-28,70);
    CGRect box = CGRectMake(0,62,size.width,size.height-142);
    if (!CGRectEqualToRect(_zoom.frame,box)) {
        _zoom.zoomScale = 1;
        _zoom.frame = box;
        _picture.frame = (CGRect){CGPointZero,box.size};
        _zoom.contentSize = box.size;
    }
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView { return _picture; }
- (void)clear {
    [_request cancel]; _request = nil;
    _picture.image = nil;
    _refresh.enabled = YES; _refresh.alpha = 1;
}
- (void)inactive:(NSNotification *)note { [self clear]; _status.text = @"预览已清除，点刷新重新截图。"; }
- (void)close { [self clear]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [_request cancel]; }

static UIImage *thumbnail(NSData *png, NSInteger pixels) {
    if (!png) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)png, NULL);
    if (!source) return nil;
    NSDictionary *options = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                              (__bridge id)kCGImageSourceThumbnailMaxPixelSize:@(pixels)};
    CGImageRef image = NULL;
    if (CGImageSourceGetStatus(source) == kCGImageStatusComplete)
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result;
}
- (void)refresh {
    if (_request || [UIApplication sharedApplication].applicationState != UIApplicationStateActive) return;
    [self clear];
    _zoom.zoomScale = 1;
    _refresh.enabled = NO; _refresh.alpha = 0.5;
    NSString *ip = self.ip;
    _status.text = [NSString stringWithFormat:@"%@ · 正在通过 ADB 截图…\n请留意投影仪上的调试授权提示。",ip];
    JMCapture *request = _request = [JMCapture new];
    __weak JMPreview *weak = self;
    __weak JMCapture *pending = request;
    request.needsApproval = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            JMPreview *page = weak;
            if (page && page->_request && page->_request == pending)
                page->_status.text = @"请在自己的投影仪上确认 ADB 调试授权。\n授权包含设备控制能力，最多等待 45 秒。";
        });
    };
    NSInteger pixels = UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad ? 1440 : 960;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0), ^{
        @autoreleasepool {
            NSData *png = [request capture:ip identity:[JMKeychain new]];
            UIImage *image = request.cancelled ? nil : thumbnail(png,pixels);
            [request cancel];
            dispatch_async(dispatch_get_main_queue(), ^{
                JMPreview *page = weak;
                if (!page || page->_request != request) return;
                [page clear];
                page->_picture.image = image;
                if (image) {
                    NSString *time = [NSDateFormatter localizedStringFromDate:[NSDate date]
                        dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterMediumStyle];
                    page->_status.text = [NSString stringWithFormat:@"%@ · %@\n静态截图 · 双指缩放，点刷新重新获取",ip,time];
                } else page->_status.text = request.problem;
            });
        }
    });
}
@end
