#import "GMTouchRepair.h"
#import "GMCore.h"
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

typedef CGPoint (*GMTouchLocationIMP)(UITouch *,SEL,UIView *);
static GMTouchLocationIMP originals[4];
static __weak UIWindow *repairWindow;
static __thread unsigned int locationDepth;
static BOOL installed;

// H5GG places FloatMenu/FloatButton inside the same UIWindow as the game.
// Checking only the UIWindow therefore flips its button and web-content touches.
// Inspect the actual hit view as well as the caller-requested coordinate space.
static BOOL GMProtectedOverlay(UIView *view, UIWindow *window) {
    for (UIView *v=view; v && v!=window; v=v.superview) {
        NSString *marker=v.accessibilityIdentifier;
        if ([marker hasPrefix:@"org.h5gg.livecontainer.overlay."]) return YES;
        // Older H5GG releases lack the explicit identifier. Verify the exact
        // class AND distinctive H5GG selectors (also for subclasses), rather
        // than excluding all web views or UI controls inside the game.
        for (Class c=object_getClass(v); c && c!=UIView.class; c=class_getSuperclass(c)) {
            const char *name=class_getName(c);
            if (!name) continue;
            if (!strcmp(name,"FloatMenu") &&
                [v respondsToSelector:NSSelectorFromString(@"setAction:callback:")] &&
                [v respondsToSelector:NSSelectorFromString(@"evalJS:")]) return YES;
            if (!strcmp(name,"FloatButton") &&
                [v respondsToSelector:NSSelectorFromString(@"setIcon:")] &&
                [v respondsToSelector:NSSelectorFromString(@"setAction:")] &&
                [v respondsToSelector:NSSelectorFromString(@"keepWindow")]) return YES;
        }
    }
    return NO;
}
BOOL GMShouldRepairTouchViews(UIWindow *selected, UIWindow *touchWindow, UIView *source, UIView *destination) {
    if (!selected || touchWindow!=selected) return NO;
    if (destination && destination!=selected && destination.window!=selected) return NO;
    // UITouch.view stays attached to the original hit target for a drag across
    // the screen. Checking it handles locationInView:nil and previous/precise
    // position queries, even when H5GG asks for window-relative coordinates.
    if (GMProtectedOverlay(source,selected) || GMProtectedOverlay(destination,selected)) return NO;
    return YES;
}

static CGPoint GMRepairLocation(UITouch *touch,SEL sel,UIView *view,unsigned index) {
    GMTouchLocationIMP original=originals[index];
    if (locationDepth || !NSThread.isMainThread) return original(touch,sel,view);
    UIWindow *window=repairWindow;
    if (!window) return original(touch,sel,view);
    locationDepth++;
    @try {
        // UITouch's location methods use window coordinates for a nil view.
        // Restrict to the selected game window, not GM or keyboard/system windows.
        if (!GMShouldRepairTouchViews(window,touch.window,touch.view,view)) return original(touch,sel,view);
        CGRect bounds=window.bounds;
        if (CGRectIsEmpty(bounds)) return original(touch,sel,view);
        CGPoint raw=original(touch,sel,nil);
        if (!isfinite(raw.x) || !isfinite(raw.y)) return original(touch,sel,view);
        GMPoint p=gm_touch_point((GMPoint){raw.x,raw.y},(GMRect){CGRectGetMinX(bounds),CGRectGetMinY(bounds),CGRectGetMaxX(bounds),CGRectGetMaxY(bounds)},true);
        CGPoint corrected=CGPointMake(p.x,p.y);
        // Convert precisely once; current, previous, and precise getters use
        // the same reentrancy guard if UIKit delegates from one to another.
        return view && view!=window?[window convertPoint:corrected toView:view]:corrected;
    } @finally { locationDepth--; }
}
static CGPoint GMCurrent(UITouch *t,SEL s,UIView *v) { return GMRepairLocation(t,s,v,0); }
static CGPoint GMPrevious(UITouch *t,SEL s,UIView *v) { return GMRepairLocation(t,s,v,1); }
static CGPoint GMPrecise(UITouch *t,SEL s,UIView *v) { return GMRepairLocation(t,s,v,2); }
static CGPoint GMPrecisePrevious(UITouch *t,SEL s,UIView *v) { return GMRepairLocation(t,s,v,3); }

static BOOL GMInstallTouchRepair(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL selectors[4]={@selector(locationInView:),@selector(previousLocationInView:),@selector(preciseLocationInView:),@selector(precisePreviousLocationInView:)};
        IMP hooks[4]={(IMP)GMCurrent,(IMP)GMPrevious,(IMP)GMPrecise,(IMP)GMPrecisePrevious};
        Method methods[4]={0};
        for (unsigned i=0;i<4;i++) {
            Method m=class_getInstanceMethod(UITouch.class,selectors[i]);
            if (m && method_getNumberOfArguments(m)==3) {
                char type[128]={0}; method_getReturnType(m,type,sizeof(type));
                if (!strcmp(type,@encode(CGPoint))) methods[i]=m;
            }
            if (i<2 && !methods[i]) return; // fail closed before changing any methods
        }
        for (unsigned i=0;i<4;i++) if (methods[i]) originals[i]=(GMTouchLocationIMP)method_getImplementation(methods[i]);
        for (unsigned i=0;i<4;i++) if (methods[i]) method_setImplementation(methods[i],hooks[i]);
        installed=YES;
    });
    return installed;
}
BOOL GMSetTouchRepairWindow(UIWindow *window) {
    if (!NSThread.isMainThread) return NO;
    if (!window) { repairWindow=nil; return YES; }
    if (!GMInstallTouchRepair()) { repairWindow=nil; return NO; }
    repairWindow=window; return YES;
}
