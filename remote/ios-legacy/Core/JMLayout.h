#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

typedef struct {
    CGRect header, modes, pad, keys;
} JMLayout;

// Dimensions are UIKit points after the status bar. iPad landscape has two columns.
static inline JMLayout JMLayoutForSize(CGSize size) {
    CGFloat w = size.width, h = size.height;
    BOOL wide = w > h && w >= 768;
    BOOL tablet = w >= 600;
    CGFloat width = MIN(w - (tablet ? 80 : 16), wide ? 944 : 566);
    CGFloat x = floor((w-width)/2), y = tablet ? 32 : 3;
    CGFloat header = tablet ? 76 : 54, modes = tablet ? 48 : 38;
    CGFloat row = wide ? 90 : MIN(tablet ? 84 : 56, floor(h/10));
    CGFloat left = wide ? floor(width/2) : width;
    CGFloat top = y+header+(tablet ? 22 : 4);
    CGRect keys = wide ? CGRectMake(x+left+32, floor((h+top-4*row)/2), width-left-32, 4*row)
                       : CGRectMake(x, h-y-4*row, width, 4*row);
    CGFloat bottom = wide ? h-y : keys.origin.y;
    CGFloat space = bottom-top-modes;
    CGFloat diameter = floor(MIN(left,space-4)/2)*2;
    CGFloat padY = floor(top+modes+(space-diameter)/2);
    return (JMLayout){CGRectMake(x,y,width,header), CGRectMake(x+4,top,left-8,modes),
        CGRectMake(x+floor((left-diameter)/2),padY,diameter,diameter), keys};
}

typedef struct {
    CGRect search, results, manual;
} JMPickerLayout;

// Separate regions: no number of result rows can move the manual connection panel.
static inline JMPickerLayout JMPickerLayoutForSize(CGSize size, CGFloat keyboardHeight) {
    CGFloat w=size.width, h=MAX(0,size.height-MAX(0,keyboardHeight));
    CGFloat footer=MIN(94,h), bottom=h-footer;
    CGFloat top=MIN(244,floor(h*0.43));
    top=MIN(top,MAX(0,bottom-(h<300 ? 60 : 112)));
    return (JMPickerLayout){CGRectMake(8,4,MAX(0,w-16),top),
        CGRectMake(0,top+8,w,MAX(0,bottom-top-16)),
        CGRectMake(8,bottom,MAX(0,w-16),footer)};
}
