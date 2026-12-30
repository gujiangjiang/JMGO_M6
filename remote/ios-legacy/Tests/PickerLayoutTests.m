#import "JMLayout.h"
#include <assert.h>

void testPickerLayout(void) {
    const CGSize screens[]={{320,416},{320,504},{375,559},{540,576},{768,960},{1024,704}};
    const CGFloat keyboards[]={0,216,260,352};
    for (unsigned i=0;i<sizeof(screens)/sizeof(*screens);i++) {
        for (unsigned k=0;k<sizeof(keyboards)/sizeof(*keyboards);k++) {
            if (screens[i].height-keyboards[k]<180) continue;
            JMPickerLayout layout=JMPickerLayoutForSize(screens[i],keyboards[k]);
            CGFloat available=screens[i].height-keyboards[k];
            assert(layout.manual.size.height==94 && layout.manual.size.width>=288);
            assert(CGRectGetMaxY(layout.manual)==available);
            assert(CGRectContainsRect((CGRect){CGPointZero,screens[i]},layout.manual));
            assert(!CGRectIntersectsRect(layout.results,layout.manual));
            assert(!CGRectIntersectsRect(layout.search,layout.results));
            assert(CGRectGetMaxY(layout.results)<=CGRectGetMinY(layout.manual));
            assert(layout.results.size.height>=44);
            if (keyboards[k]==0) assert(layout.search.size.height>=160);
        }
    }
    puts("Picker layout: fixed manual panel, scrollable results and keyboard clearance passed (6 sizes)");
}
