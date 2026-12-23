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
// Exercise the production editor views and controls. Each screenshot renders
// the native UIKit hierarchy on a neutral test canvas (not a commercial game).
@interface GMLayoutFixture : GMOverlay
@property(nonatomic) UIEdgeInsets fixtureInsets;
@end
@implementation GMLayoutFixture
- (UIEdgeInsets)safeAreaInsets { return self.fixtureInsets; }
@end
static void captureEditor(UIView *canvas, NSString *name) {
    NSString *doc=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    NSString *dir=[doc stringByAppendingPathComponent:@"gm-screenshots"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [canvas layoutIfNeeded];
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat]; format.scale=1; format.opaque=YES;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:canvas.bounds.size format:format];
    UIImage *screen=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [canvas.layer renderInContext:context.CGContext];
    }];
    NSData *png=UIImagePNGRepresentation(screen);
    GMAssertTest(png.length>2000&&[png writeToFile:[dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]] atomically:YES],@"native editor capture failed");
}
static void testEditorSize(CGSize size, UIEdgeInsets insets, NSString *name) {
    CGRect bounds=(CGRect){CGPointZero,size};
    UIWindow *game=[[UIWindow alloc] initWithFrame:bounds]; game.bounds=bounds;
    UIView *canvas=[[UIView alloc] initWithFrame:bounds]; canvas.backgroundColor=[UIColor colorWithRed:.21 green:.28 blue:.31 alpha:1];
    // Neutral game-like controls for a visual test; no external game assets.
    for(NSArray *spot in @[@[@.21,@.75,@"移动"],@[@.82,@.68,@"攻击"],@[@.73,@.45,@"视角"],@[@.91,@.79,@"跳跃"]]) {
        UILabel *label=GMLabel(13); label.text=spot[2]; label.textAlignment=NSTextAlignmentCenter;
        label.frame=CGRectMake(size.width*[spot[0] doubleValue]-30,size.height*[spot[1] doubleValue]-30,60,60);
        label.layer.cornerRadius=30; label.layer.borderWidth=1; label.layer.borderColor=[UIColor colorWithWhite:1 alpha:.35].CGColor; label.clipsToBounds=YES;
        label.backgroundColor=[UIColor colorWithWhite:1 alpha:.08]; [canvas addSubview:label];
    }
    GMMapper *m=[GMMapper new]; m.window=game; m.profile=GMDefaults(); m.orientation=GMOrientation(game);
    m.profile[@"rightPower"]=@2.2; m.touch=[GMRecordingEngine new]; m.down=[NSMutableDictionary new]; m.tapDeadlines=[NSMutableDictionary new];
    GMLayoutFixture *editor=[[GMLayoutFixture alloc] initWithFrame:bounds]; editor.fixtureInsets=insets; editor.mapper=m; m.overlay=editor;
    [canvas addSubview:editor]; editor.editing=YES; m.note=@"添加按键后拖动定位";
    [editor refresh]; [editor layoutIfNeeded];
    GMAssertTest(editor.markers[@"B"].hidden&&!editor.markers[@"A"].hidden,@"unmapped points crowd edit canvas");
    GMAssertTest(editor.palette.hidden&&editor.inspector.hidden&&editor.morePanel.hidden,@"extra settings visible on main canvas");
    GMAssertTest(CGRectContainsRect(UIEdgeInsetsInsetRect(bounds,insets),editor.panel.frame),@"toolbar outside safe area");
    [editor.addButton sendActionsForControlEvents:UIControlEventTouchUpInside]; [editor layoutIfNeeded];
    GMAssertTest(!editor.palette.hidden&&CGRectContainsRect(UIEdgeInsetsInsetRect(bounds,insets),editor.palette.frame),@"key picker outside safe area");
    captureEditor(canvas,[name stringByAppendingString:@"-add"]);
    [editor.paletteKeys[[GMKeys() indexOfObject:@"B"]] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest([m bindingOn:@"B"]&&[m.selectedKey isEqual:@"B"]&&editor.palette.hidden,@"adding B from key picker failed");
    [editor onPalette]; [editor.paletteKeys[[GMKeys() indexOfObject:@"A"]] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest([m bindingOn:@"A2"]&&[m.selectedKey isEqual:@"A2"],@"ABXY duplicate mapping failed");
    [m selectMarker:@"B"]; editor.inspectorOpen=YES; [editor refresh]; [editor layoutIfNeeded];
    [editor.modeButtons[1] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest([m.profile[@"bindings"][@"B"][@"mode"] isEqual:@"hold"],@"direct long-press mode failed");
    [editor.modeButtons[2] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest([m.profile[@"bindings"][@"B"][@"mode"] isEqual:@"fast"],@"direct fast mode failed");
    GMAssertTest(!editor.inspector.hidden&&CGRectContainsRect(UIEdgeInsetsInsetRect(bounds,insets),editor.inspector.frame),@"button inspector outside safe area");
    captureEditor(canvas,[name stringByAppendingString:@"-button"]);
    [editor.selectedDelete sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest(![m bindingOn:@"B"]&&editor.markers[@"B"].hidden&&editor.inspector.hidden,@"delete primary mapping failed");
    [m selectMarker:@"A2"]; [m deleteSelected]; GMAssertTest(m.profile[@"bindings"][@"A2"]==nil,@"delete duplicate failed");
    [m addMapping:@"LS"]; [m addMapping:@"RS"]; editor.inspectorOpen=YES; [editor refresh]; [editor layoutIfNeeded];
    GMAssertTest(!editor.inspector.hidden&&CGRectContainsRect(UIEdgeInsetsInsetRect(bounds,insets),editor.inspector.frame),@"right stick inspector outside safe area");
    [editor.rightModeButtons[0] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest(![m.profile[@"swipeRight"] boolValue],@"explicit right stick mode failed");
    [editor.rightModeButtons[1] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest([m.profile[@"swipeRight"] boolValue],@"explicit swipe mode failed");
    editor.advancedSliders[@"rightSensitivity"].value=1.4;
    [editor.advancedSliders[@"rightSensitivity"] sendActionsForControlEvents:UIControlEventValueChanged];
    GMAssertTest(fabs([m.profile[@"rightSensitivity"] doubleValue]-1.4)<.01,@"adjusting contextual sensitivity failed");
    GMAssertTest(fabs([m.profile[@"rightPower"] doubleValue]-2.2)<.01,@"hidden tuning values were altered");
    captureEditor(canvas,[name stringByAppendingString:@"-stick"]);
    [editor.dismissInspector sendActionsForControlEvents:UIControlEventTouchUpInside]; [editor layoutIfNeeded];
    captureEditor(canvas,[name stringByAppendingString:@"-canvas"]);
    [editor.moreButton sendActionsForControlEvents:UIControlEventTouchUpInside]; [editor layoutIfNeeded];
    GMAssertTest(!editor.morePanel.hidden&&editor.inspector.hidden&&editor.palette.hidden,@"more sheet failed to isolate settings");
    [editor.resetButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest(editor.resetArmed&&[m bindingOn:@"RS"],@"reset must require confirmation");
    [editor.moreButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest(!editor.resetArmed,@"reset confirmation did not clear");
    [editor.enableButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    [editor.saveButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest(m.enabled&&!editor.editing&&editor.panel.hidden&&!editor.bubble.hidden,@"save and apply flow failed");
    NSLog(@"PASS: %@ %@ native editor controls, safe-area layout, UI captures",name,NSStringFromCGSize(size));
}
@interface GMTestPan : UIPanGestureRecognizer
@property(nonatomic) UIGestureRecognizerState fixtureState;
@property(nonatomic,strong) UIView *fixtureView;
@property(nonatomic) CGPoint fixturePoint;
@end
@implementation GMTestPan
- (UIGestureRecognizerState)state { return self.fixtureState; }
- (UIView *)view { return self.fixtureView; }
- (CGPoint)locationInView:(UIView *)view { return self.fixturePoint; }
@end
static void testEditorDrag(void) {
    CGRect rect=CGRectMake(0,0,844,390);
    GMOverlayWindow *window=[[GMOverlayWindow alloc] initWithFrame:rect]; window.bounds=rect;
    GMMapper *m=[GMMapper new]; m.window=window; m.overlayWindow=window; m.profile=GMDefaults(); m.touch=[GMRecordingEngine new];
    GMLayoutFixture *editor=[[GMLayoutFixture alloc] initWithFrame:rect]; m.overlay=editor; editor.mapper=m; window.mapperView=editor;
    [window addSubview:editor]; editor.editing=YES; [editor refresh]; [editor layoutIfNeeded];
    [m addMapping:@"B"]; [editor layoutIfNeeded];
    GMTestPan *pan=[GMTestPan new]; pan.fixtureView=editor.markers[@"B"];
    pan.fixtureState=UIGestureRecognizerStateBegan; pan.fixturePoint=CGPointMake(520,220); [editor onPan:pan];
    pan.fixtureState=UIGestureRecognizerStateChanged; pan.fixturePoint=CGPointMake(610,255); [editor onPan:pan];
    pan.fixtureState=UIGestureRecognizerStateEnded; [editor onPan:pan];
    NSDictionary *b=m.profile[@"bindings"][@"B"];
    GMAssertTest(fabs([b[@"x"] doubleValue]-610.0/844.0)<.02&&fabs([b[@"y"] doubleValue]-255.0/390.0)<.02,@"drag failed to normalize game coordinates");
    pan.fixtureState=UIGestureRecognizerStateBegan; [editor onPan:pan]; [editor layoutIfNeeded];
    CGRect trash=[editor.trashTarget convertRect:editor.trashTarget.bounds toView:editor];
    pan.fixtureState=UIGestureRecognizerStateEnded; pan.fixturePoint=CGPointMake(CGRectGetMidX(trash),CGRectGetMidY(trash)); [editor onPan:pan];
    GMAssertTest(![m bindingOn:@"B"]&&editor.markers[@"B"].hidden&&!editor.dragging,@"drag-to-delete failed");
}
static void testEditorScreens(void) {
    testEditorDrag();
    testEditorSize(CGSizeMake(320,568),UIEdgeInsetsMake(20,0,0,0),@"iphone-portrait");
    testEditorSize(CGSizeMake(844,390),UIEdgeInsetsMake(0,47,21,47),@"iphone-landscape");
    testEditorSize(CGSizeMake(1024,768),UIEdgeInsetsMake(24,0,20,0),@"ipad-landscape");
}
static NSString *test(UIWindow *w) {
    testOverlayRepair(w);
    testEditorScreens();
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
    return @"PASS: native editor layout and control interactions, 12 UIKit screenshots (test canvas); H5GG overlay isolation; iOS simulator GMMapper with recording transport: three simultaneous contacts, delayed start, 60s sustained camera and independent LS/RT, transient LS retry, neutral/cancel, 20s paced rollover ordering";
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
