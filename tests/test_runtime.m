// iOS simulator integration test: production GMMapper with a deterministic
// injected recording touch transport. No private touch injection is attempted.
#define GM_RUNTIME_TEST 1
#import "../src/GamepadMapper.m"
#include <stdlib.h>

static void GMAssertTest(BOOL ok, NSString *reason) {
    if(!ok) @throw [NSException exceptionWithName:@"GMTestFailure" reason:reason userInfo:nil];
}
@interface GMRecordingEngine : GMTouchEngine
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSMutableDictionary *> *records;
@property(nonatomic) NSUInteger begins, moves, ends, batches;
@property(nonatomic) NSUInteger firstBatchCount;
@property(nonatomic) BOOL missLS;
@property(nonatomic) BOOL dirtyMock;
@property(nonatomic) NSUInteger frame;
@property(nonatomic) NSUInteger lastRSEndFrame;
@property(nonatomic) BOOL paced;
@end
@implementation GMRecordingEngine
- (instancetype)init { if((self=[super init])) { _records=[NSMutableDictionary new]; } return self; }
- (NSUInteger)activeCount { return self.records.count; }
- (NSUInteger)sentFrames { return self.batches; }
- (BOOL)has:(NSString *)key { return self.records[key]!=nil; }
- (BOOL)begin:(NSString *)key at:(CGPoint)p inWindow:(UIWindow *)w {
    GMAssertTest(!self.records[key],@"duplicate contact identity");
    if(self.missLS&&[key isEqual:@"LS"]) { self.missLS=NO; return NO; }
    if(self.paced&&[key isEqual:@"RS"]&&self.lastRSEndFrame)
        GMAssertTest(self.frame>self.lastRSEndFrame,@"paced right contact re-began in same frame");
    self.records[key]=[@{@"phase":@"began",@"point":[NSValue valueWithCGPoint:p],@"emitted":@NO} mutableCopy];
    self.begins++;self.dirtyMock=YES;return YES;
}
- (BOOL)move:(NSString *)key at:(CGPoint)p force:(BOOL)force {
    NSMutableDictionary *c=self.records[key];GMAssertTest(c!=nil,@"move without contact");
    GMAssertTest([c[@"emitted"] boolValue]&&![c[@"phase"] isEqual:@"ended"],@"move before began dispatch or after end");
    CGPoint old=[c[@"point"] CGPointValue];
    if(!force&&hypot(old.x-p.x,old.y-p.y)<.25) return NO;
    c[@"phase"]=@"moved";c[@"point"]=[NSValue valueWithCGPoint:p];self.moves++;self.dirtyMock=YES;return YES;
}
- (void)end:(NSString *)key {
    NSMutableDictionary *c=self.records[key];if(!c)return;
    if(![c[@"emitted"] boolValue]) { [self.records removeObjectForKey:key];return; }
    c[@"phase"]=@"ended";self.ends++;self.dirtyMock=YES;
    if([key isEqual:@"RS"])self.lastRSEndFrame=self.frame;
}
- (BOOL)flush {
    if(!self.dirtyMock)return YES;
    if(!self.batches)self.firstBatchCount=self.records.count;
    self.batches++;
    for(NSString *k in [self.records.allKeys copy]) {
        NSMutableDictionary *c=self.records[k];
        if([c[@"phase"] isEqual:@"ended"])[self.records removeObjectForKey:k];
        else { c[@"emitted"]=@YES;c[@"phase"]=@"stationary"; }
    }
    self.dirtyMock=NO;return YES;
}
- (void)cancelAll { [self.records removeAllObjects];self.dirtyMock=NO; }
@end
static void step(GMMapper *m,GMRecordingEngine *e,GMStickSample ls,GMStickSample rs,double dt) {
    m.inputFrame++; e.frame=m.inputFrame;
    [m updateSticksLeft:ls right:rs dt:dt now:10+m.inputFrame*dt];
    [e flush];
}
// Model legacy H5GG roots without importing its binary or using private events.
@interface FloatMenu : UIView
- (void)setAction:(id)name callback:(id)cb;
- (id)evalJS:(id)code;
@end
@implementation FloatMenu
- (void)setAction:(id)name callback:(id)cb {}
- (id)evalJS:(id)code { return nil; }
@end
@interface FloatButton : UIView
- (void)setIcon:(id)icon;
- (void)setAction:(id)action;
- (BOOL)keepWindow;
@end
@implementation FloatButton
- (void)setIcon:(id)icon {}
- (void)setAction:(id)action {}
- (BOOL)keepWindow { return YES; }
@end
@interface GMMenuSubclass : FloatMenu @end
@implementation GMMenuSubclass @end
static void testOverlayRepair(UIWindow *w) {
    UIView *game=[UIView new]; [w addSubview:game];
    UIView *menu=[GMMenuSubclass new]; [w addSubview:menu];
    UIView *webChild=[UIView new]; [menu addSubview:webChild];
    UIView *bubble=[FloatButton new]; [w addSubview:bubble];
    UIView *marked=[UIView new]; marked.accessibilityIdentifier=@"org.h5gg.livecontainer.overlay.modal"; [w addSubview:marked];
    UIView *textField=[UITextField new]; [marked addSubview:textField];
    UIWindow *other=[[UIWindow alloc] initWithFrame:w.bounds];
    UIView *otherChild=[UIView new];[other addSubview:otherChild];
    GMAssertTest(GMShouldRepairTouchViews(w,w,game,nil),@"game window-space repair disabled");
    GMAssertTest(GMShouldRepairTouchViews(w,w,game,game),@"game-local repair disabled");
    GMAssertTest(!GMShouldRepairTouchViews(w,w,webChild,nil),@"legacy H5GG child window-space coordinates flipped");
    GMAssertTest(!GMShouldRepairTouchViews(w,w,webChild,w),@"legacy H5GG child explicit UIWindow coordinates flipped");
    GMAssertTest(!GMShouldRepairTouchViews(w,w,game,webChild),@"H5GG destination coordinates flipped");
    GMAssertTest(!GMShouldRepairTouchViews(w,w,bubble,bubble),@"legacy bubble coordinates flipped");
    GMAssertTest(!GMShouldRepairTouchViews(w,w,textField,nil),@"marked H5GG modal child flipped");
    GMAssertTest(!GMShouldRepairTouchViews(w,other,otherChild,nil),@"unrelated window flipped");
    GMAssertTest(!GMShouldRepairTouchViews(nil,w,game,game),@"disabled repair still active");
    for(UIView *v in @[game,menu,bubble,marked]) [v removeFromSuperview];
    NSLog(@"PASS: H5GG touch repair isolation: legacy FloatMenu/FloatButton, tagged modal, nested source and destination, window-space queries, ordinary game and separate windows");
}
static NSString *test(UIWindow *w) {
    testOverlayRepair(w);
    GMMapper *m=[GMMapper new];m.window=w;m.enabled=YES;m.active=YES;m.profile=GMDefaults();
    m.down=[NSMutableDictionary new];m.tapDeadlines=[NSMutableDictionary new];
    m.profile[@"bindings"][@"LS"][@"on"]=@YES;m.profile[@"bindings"][@"RS"][@"on"]=@YES;
    GMRecordingEngine *e=[GMRecordingEngine new];m.touch=e;
    GMStickSample left={{.8,-.2},true},right={{1,0},true},neutral={0};
    // Existing held button plus two joystick starts: one initial Began transport batch.
    [e begin:@"RT" at:CGPointMake(100,100) inWindow:w];
    step(m,e,left,right,1./60);
    GMAssertTest(e.firstBatchCount==3,@"three simultaneous contacts not batched");
    GMAssertTest(e.moves==0,@"compat start should not move in the first frame");
    step(m,e,left,right,1./60);
    GMAssertTest(e.moves>=2&&e.activeCount==3,@"two stick moves and held button missing");
    GMAssertTest(m.leftStarts==1,@"LS unexpected restart");
    // Continuous camera through many rollovers; held LS and button never restart.
    for(int i=0;i<3600;i++)step(m,e,left,right,1./60);
    GMAssertTest(m.rightRollovers>2&&m.leftStarts==1&&[e has:@"RT"]&&[e has:@"LS"],@"rollover interrupted independent contact");
    step(m,e,neutral,neutral,1./60);
    GMAssertTest(e.activeCount==1&&[e has:@"RT"],@"neutral did not release both sticks independently");
    // Drop/retry first LS touch; don't require returning to neutral.
    e.missLS=YES;step(m,e,left,neutral,1./60);GMAssertTest(![e has:@"LS"],@"transient miss not injected");
    step(m,e,left,neutral,1./60);GMAssertTest([e has:@"LS"]&&m.leftBeginMisses==1,@"transient miss not retried");
    [m clearInputs];GMAssertTest(e.activeCount==0,@"cancel left contacts alive");
    // Frame-paced camera rollover exposes end in one tick and begin on a later tick.
    e=[GMRecordingEngine new];e.paced=YES;m.touch=e;m.profile[@"rightPaced"]=@YES;m.profile[@"rightWarm"]=@YES;
    for(int i=0;i<2400;i++)step(m,e,left,right,1./120);
    GMAssertTest(m.rightPacedRollovers>2&&[e has:@"LS"],@"paced continuous camera failed");
    step(m,e,neutral,neutral,1./120);GMAssertTest(!e.activeCount,@"paced release leaked a touch");
    return @"PASS: H5GG overlay isolation; iOS simulator GMMapper with recording transport: three simultaneous contacts, delayed start, 60s sustained camera and independent LS/RT, transient LS retry, neutral/cancel, 20s paced rollover ordering";
}

@interface GMTestDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation GMTestDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=[UIViewController new];[self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *result;
        @try { result=test(self.window); }
        @catch(NSException *ex) { result=[@"FAIL: " stringByAppendingString:ex.reason?:ex.name]; }
        NSString *dir=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
        [result writeToFile:[dir stringByAppendingPathComponent:@"gm-result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSLog(@"%@",result);
    });
    return YES;
}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(GMTestDelegate.class)); } }
