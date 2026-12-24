#import "GMTouchEngine.h"
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

// Private UIKit implementation details are looked up dynamically; fail closed if absent.
// No system HID service/client dispatch, entitlements, cross-app events or memory-offset writes.
#define GMSEL(s) NSSelectorFromString(@s)
#define GMVOID(o,s) ((void(*)(id,SEL))objc_msgSend)((o),GMSEL(s))
#define GMOBJ(o,s,v) ((void(*)(id,SEL,id))objc_msgSend)((o),GMSEL(s),(v))
#define GMINT(o,s,v) ((void(*)(id,SEL,NSInteger))objc_msgSend)((o),GMSEL(s),(v))
#define GMBOOL(o,s,v) ((void(*)(id,SEL,BOOL))objc_msgSend)((o),GMSEL(s),(v))
#define GMDUB(o,s,v) ((void(*)(id,SEL,double))objc_msgSend)((o),GMSEL(s),(v))
#define GMPOINT(o,p,r) ((void(*)(id,SEL,CGPoint,BOOL))objc_msgSend)((o),GMSEL("_setLocationInWindow:resetPrevious:"),(p),(r))
#define GMPTR(o,s,v) ((void(*)(id,SEL,CFTypeRef))objc_msgSend)((o),GMSEL(s),(v))
static BOOL Has(id obj, NSString *s) { return [obj respondsToSelector:NSSelectorFromString(s)]; }

// ARM64 IOKit ABI, only for creating CF objects consumed by UIKit inside this app.
typedef CFTypeRef (*GMFingerFn)(CFAllocatorRef,uint64_t,uint32_t,uint32_t,uint32_t,double,double,double,double,double,Boolean,Boolean,uint32_t);
typedef CFTypeRef (*GMHandFn)(CFAllocatorRef,uint64_t,uint32_t,uint32_t,uint32_t,uint32_t,uint32_t,double,double,double,double,double,Boolean,Boolean,uint32_t);
typedef void (*GMAppendFn)(CFTypeRef,CFTypeRef,uint32_t);
typedef void (*GMIntegerFn)(CFTypeRef,uint32_t,CFIndex);
static GMFingerFn fingerFn; static GMHandFn handFn; static GMAppendFn appendFn; static GMIntegerFn integerFn;
static BOOL ResolveHID(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *scope=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY|RTLD_LOCAL);
        if (!scope) scope=RTLD_DEFAULT;
        fingerFn=(GMFingerFn)dlsym(scope,"IOHIDEventCreateDigitizerFingerEvent");
        handFn=(GMHandFn)dlsym(scope,"IOHIDEventCreateDigitizerEvent");
        appendFn=(GMAppendFn)dlsym(scope,"IOHIDEventAppendEvent");
        integerFn=(GMIntegerFn)dlsym(scope,"IOHIDEventSetIntegerValue");
    });
    return fingerFn && handFn && appendFn && integerFn;
}
@interface GMContact : NSObject
@property(nonatomic,strong) UITouch *touch;
@property(nonatomic) CGPoint point;
@property(nonatomic) UITouchPhase phase;
@property(nonatomic) uint32_t identifier;
@property(nonatomic) BOOL emitted;
@end
@implementation GMContact @end

@interface GMTouchEngine ()
@property(nonatomic,strong) NSMutableDictionary<NSString *,GMContact *> *contacts;
@property(nonatomic,readwrite) NSUInteger sentFrames;
@property(nonatomic,readwrite,nullable) NSString *failure;
@property(nonatomic) uint32_t nextIdentifier;
@property(nonatomic) BOOL dirty;
@property(nonatomic) BOOL sending;
@property(nonatomic) BOOL cancelPending;
@end
@implementation GMTouchEngine
- (instancetype)init { if ((self=[super init])) { _contacts=[NSMutableDictionary new]; _nextIdentifier=1; } return self; }
- (NSUInteger)activeCount { return self.contacts.count; }
- (BOOL)has:(NSString *)key { return self.contacts[key]!=nil; }
- (void)fail:(NSString *)why { self.failure=why; [self.contacts removeAllObjects]; self.dirty=NO; NSLog(@"[GamepadMapper] %@",why); }
- (void)resetFailure { if (self.contacts.count==0) self.failure=nil; }
- (BOOL)begin:(NSString *)key at:(CGPoint)p inWindow:(UIWindow *)window {
    NSAssert(NSThread.isMainThread,@"GM touch must use main thread");
    if (self.failure || self.sending || !window || self.contacts[key] || !isfinite(p.x) || !isfinite(p.y)) return NO;
    if (self.contacts.count>=16) return NO;
    @try {
        if (!ResolveHID()) { [self fail:@"IOKit 事件对象 API 不可用"]; return NO; }
        UIApplication *app=UIApplication.sharedApplication;
        if (!Has(app,@"_touchesEvent")) { [self fail:@"UIKit _touchesEvent 不可用"]; return NO; }
        UITouch *t=[[UITouch alloc] init];
        NSArray *required=@[@"setWindow:",@"setView:",@"setPhase:",@"setTimestamp:",@"setTapCount:",@"_setLocationInWindow:resetPrevious:",@"_setHidEvent:"];
        for (NSString *s in required) if (!Has(t,s)) { [self fail:[@"UITouch 不支持 " stringByAppendingString:s]]; return NO; }
        UIView *hit=[window hitTest:p withEvent:nil];
        if (!hit) return NO;
        GMOBJ(t,"setWindow:",window);
        GMPOINT(t,p,YES);
        GMOBJ(t,"setView:",hit);
        GMINT(t,"setPhase:",UITouchPhaseBegan);
        GMINT(t,"setTapCount:",1);
        GMDUB(t,"setTimestamp:",NSProcessInfo.processInfo.systemUptime);
        if (Has(t,@"setIsTap:")) GMBOOL(t,"setIsTap:",YES);
        if (Has(t,@"_setIsFirstTouchForView:")) {
            BOOL first=YES;
            for (GMContact *existing in self.contacts.allValues) if (existing.touch.view==hit &&
                existing.phase!=UITouchPhaseCancelled && existing.phase!=UITouchPhaseEnded) { first=NO; break; }
            GMBOOL(t,"_setIsFirstTouchForView:",first);
        }
        if (Has(t,@"setGestureView:")) GMOBJ(t,"setGestureView:",hit);
        GMContact *c=[GMContact new]; c.touch=t; c.point=p; c.phase=UITouchPhaseBegan;
        c.identifier=self.nextIdentifier++; if (!self.nextIdentifier) self.nextIdentifier=1;
        self.contacts[key]=c; self.dirty=YES; return YES;
    } @catch (NSException *e) { [self fail:[NSString stringWithFormat:@"创建触摸失败：%@",e.reason ?: e.name]]; return NO; }
}
- (void)move:(NSString *)key at:(CGPoint)p { [self move:key at:p force:NO]; }
- (BOOL)move:(NSString *)key at:(CGPoint)p force:(BOOL)force {
    GMContact *c=self.contacts[key];
    if (!c || c.phase==UITouchPhaseEnded || c.phase==UITouchPhaseCancelled || !isfinite(p.x) || !isfinite(p.y)) return NO;
    // Began must be sent at the original position before the first move.
    if (!c.emitted || (!force && hypot(c.point.x-p.x,c.point.y-p.y)<0.25)) return NO;
    c.point=p; c.phase=UITouchPhaseMoved; self.dirty=YES; return YES;
}
- (void)end:(NSString *)key {
    GMContact *c=self.contacts[key]; if (!c) return;
    if (!c.emitted) { [self.contacts removeObjectForKey:key]; return; }
    c.phase=UITouchPhaseEnded; self.dirty=YES;
}
- (void)end:(NSString *)key at:(CGPoint)point {
    GMContact *contact=self.contacts[key];
    if(contact && isfinite(point.x) && isfinite(point.y)) contact.point=point;
    [self end:key];
}
- (BOOL)flush {
    if (!self.dirty || !self.contacts.count || self.failure || self.sending) return self.failure==nil;
    self.sending=YES;
    CFTypeRef root=NULL;
    @try {
        UIApplication *app=UIApplication.sharedApplication;
        UIEvent *event=((id(*)(id,SEL))objc_msgSend)(app,GMSEL("_touchesEvent"));
        if (!event || !Has(event,@"_clearTouches") || !Has(event,@"_addTouch:forDelayedDelivery:") || !Has(event,@"_setHIDEvent:")) {
            [self fail:@"UIEvent 触摸构建方法不可用"]; return NO;
        }
        NSArray<NSString *> *keys=[self.contacts.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
            uint32_t x=self.contacts[a].identifier,y=self.contacts[b].identifier;
            return x<y?NSOrderedAscending:(x>y?NSOrderedDescending:NSOrderedSame);
        }];
        uint64_t ts=mach_absolute_time(); BOOL anyDown=NO;
        for (NSString *k in keys) { UITouchPhase p=self.contacts[k].phase; if (p!=UITouchPhaseEnded && p!=UITouchPhaseCancelled) anyDown=YES; }
        // 3 = hand transducer; 0xB0019 = display integrated field.
        root=handFn(kCFAllocatorDefault,ts,3,0,0,0x07,0,0,0,0,0,0,anyDown,anyDown,0);
        if (!root) { [self fail:@"无法构造 HID 手部事件"]; return NO; }
        integerFn(root,0xB0019,1);
        for (NSString *k in keys) {
            GMContact *c=self.contacts[k]; UITouch *t=c.touch; UITouchPhase phase=c.phase;
            BOOL down=phase!=UITouchPhaseEnded && phase!=UITouchPhaseCancelled;
            GMPOINT(t,c.point,!c.emitted);
            GMINT(t,"setPhase:",phase);
            GMDUB(t,"setTimestamp:",NSProcessInfo.processInfo.systemUptime);
            if (phase==UITouchPhaseMoved && Has(t,@"setIsTap:")) GMBOOL(t,"setIsTap:",NO);
            uint32_t mask=(phase==UITouchPhaseMoved)?0x04:(phase==UITouchPhaseStationary?0:0x03);
            if (phase==UITouchPhaseCancelled) mask|=0x80;
            CFTypeRef f=fingerFn(kCFAllocatorDefault,ts,c.identifier,c.identifier,mask,c.point.x,c.point.y,0,0,0,down,down,0);
            if (!f) { [self fail:@"无法构造 HID 手指事件"]; return NO; }
            integerFn(f,0xB0019,1);
            @try { GMPTR(t,"_setHidEvent:",f); appendFn(root,f,0); }
            @finally { CFRelease(f); }
        }
        GMVOID(event,"_clearTouches");
        GMPTR(event,"_setHIDEvent:",root);
        for (NSString *k in keys) ((void(*)(id,SEL,id,BOOL))objc_msgSend)(event,GMSEL("_addTouch:forDelayedDelivery:"),self.contacts[k].touch,NO);
        [app sendEvent:event]; self.sentFrames++;
        for (NSString *k in keys) {
            GMContact *c=self.contacts[k];
            if (c.phase==UITouchPhaseEnded || c.phase==UITouchPhaseCancelled) [self.contacts removeObjectForKey:k];
            else { c.phase=UITouchPhaseStationary; c.emitted=YES; }
        }
        self.dirty=NO; return YES;
    } @catch (NSException *e) { [self fail:[NSString stringWithFormat:@"发送触摸失败：%@",e.reason ?: e.name]]; return NO; }
    @finally { if (root) CFRelease(root); self.sending=NO; if(self.cancelPending) { self.cancelPending=NO; [self cancelAll]; } }
}
- (NSUInteger)retireStaleInWindow:(UIWindow *)window {
    if(self.sending||self.failure||!self.contacts.count) return 0;
    NSUInteger count=0;
    for(NSString *key in [self.contacts.allKeys copy]) {
        GMContact *c=self.contacts[key]; UIView *v=c.touch.view;
        if(c.touch.window==window && v && (v==window||v.window==window)) continue;
        count++;
        if(c.emitted) { c.phase=UITouchPhaseCancelled; self.dirty=YES; }
        else [self.contacts removeObjectForKey:key];
    }
    if(count) [self flush];
    return count;
}
- (void)cancelAll {
    if (self.sending) { self.cancelPending=YES; return; }
    for (NSString *k in [self.contacts.allKeys copy]) {
        GMContact *c=self.contacts[k];
        if (!c.emitted) [self.contacts removeObjectForKey:k];
        else c.phase=UITouchPhaseCancelled;
    }
    self.dirty=YES; [self flush];
    [self.contacts removeAllObjects]; self.dirty=NO;
}
@end
