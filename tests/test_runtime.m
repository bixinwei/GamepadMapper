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
@property(nonatomic) BOOL missRS;
@property(nonatomic) BOOL missRSMove;
@property(nonatomic) BOOL dirtyMock;
@property(nonatomic) NSUInteger frame;
@property(nonatomic) NSUInteger lastRSEndFrame;
@property(nonatomic) BOOL paced;
@property(nonatomic) BOOL watchRightHold;
@property(nonatomic) NSUInteger rightOverlapBatches;
@property(nonatomic) GMPoint rsTravel;
@property(nonatomic) GMPoint frameTravel;
@property(nonatomic) CFTimeInterval testNow;
@end
@implementation GMRecordingEngine
- (instancetype)init { if((self=[super init])) { _records=[NSMutableDictionary new]; } return self; }
- (NSUInteger)activeCount { return self.records.count; }
- (NSUInteger)sentFrames { return self.batches; }
- (BOOL)has:(NSString *)key { return self.records[key]!=nil; }
- (BOOL)begin:(NSString *)key at:(CGPoint)p inWindow:(UIWindow *)w {
    GMAssertTest(!self.records[key],@"duplicate contact identity");
    if(self.missLS&&[key isEqual:@"LS"]) { self.missLS=NO; return NO; }
    if(self.missRS&&[key isEqual:@"RS"]) { self.missRS=NO; return NO; }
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
    if([key hasPrefix:@"RS"]) {
        if(self.missRSMove) { self.missRSMove=NO; return NO; }
        GMPoint move={p.x-old.x,p.y-old.y}, total=self.rsTravel, frame=self.frameTravel;
        self.rsTravel=(GMPoint){total.x+move.x,total.y+move.y};
        self.frameTravel=(GMPoint){frame.x+move.x,frame.y+move.y};
    }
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
    NSUInteger rightContacts=0;
    for(NSString *key in self.records)
        if([key hasPrefix:@"RS"]&&![self.records[key][@"phase"] isEqual:@"ended"])rightContacts++;
    if(self.watchRightHold) {
        GMAssertTest(rightContacts>0,@"camera handoff released all contacts while the stick was held");
        if(rightContacts==2)self.rightOverlapBatches++;
    }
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
    e.frameTravel=(GMPoint){0}; e.testNow+=dt;
    [m updateSticksLeft:ls right:rs dt:dt now:10+e.testNow];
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
@interface GMPinchFixture : UIPinchGestureRecognizer
@property(nonatomic) UIGestureRecognizerState phase;
@property(nonatomic) CGPoint midpoint;
@end
@implementation GMPinchFixture
- (UIGestureRecognizerState)state { return self.phase; }
- (NSUInteger)numberOfTouches { return 2; }
- (CGPoint)locationInView:(UIView *)view { return self.midpoint; }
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
    for(UIButton *tool in @[editor.addButton,editor.moreButton,editor.collapseButton]) {
        GMAssertTest([tool imageForState:UIControlStateNormal]!=nil&&tool.accessibilityLabel.length>0,@"toolbar icon or accessible name missing");
        GMAssertTest(CGRectContainsRect(editor.panel.bounds,tool.frame)&&!CGRectIntersectsRect(tool.frame,editor.saveButton.frame),@"tool overlaps apply action");
    }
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
    GMAssertTest(!editor.rangePreview.hidden,@"fixed right stick should show its radius");
    [editor.rightModeButtons[1] sendActionsForControlEvents:UIControlEventTouchUpInside];
    GMAssertTest([m.profile[@"swipeRight"] boolValue],@"explicit swipe mode failed");
    [editor layoutIfNeeded];
    GMAssertTest(!editor.rangePreview.hidden&&fabs(editor.rangePreview.layer.cornerRadius*2-editor.rangePreview.bounds.size.width)<.01,
        @"selected swipe camera should display a circle");
    GMPinchFixture *pinch=[GMPinchFixture new];
    pinch.midpoint=editor.markers[@"RS"].center;
    pinch.phase=UIGestureRecognizerStateBegan;
    double speed=[m.profile[@"rightRadius"] doubleValue];
    [editor onStickPinch:pinch];
    pinch.phase=UIGestureRecognizerStateChanged; pinch.scale=.5;
    [editor onStickPinch:pinch];
    GMAssertTest(fabs([m.profile[@"cameraRange"] doubleValue]-.275)<.001&&
        [m.profile[@"rightRadius"] doubleValue]==speed,@"RS pinch should resize without changing swipe speed");
    pinch.phase=UIGestureRecognizerStateEnded;
    [editor onStickPinch:pinch];
    pinch.midpoint=editor.markers[@"LS"].center;
    pinch.phase=UIGestureRecognizerStateBegan;
    [editor onStickPinch:pinch];
    pinch.phase=UIGestureRecognizerStateChanged; pinch.scale=1.5;
    [editor onStickPinch:pinch];
    GMAssertTest(fabs([m.profile[@"radius"] doubleValue]-.1725)<.001,@"LS pinch should change stick travel");
    pinch.phase=UIGestureRecognizerStateEnded;
    [editor onStickPinch:pinch];
    [m selectMarker:@"RS"];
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
// The recording transport checks production GMMapper scheduling, not private
// UIKit delivery. A single hit surface models a game-rendering viewport.
@interface GMRecordingWindow : UIWindow @end
@implementation GMRecordingWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event { return CGRectContainsPoint(self.bounds,p)?self:nil; }
@end
static GMMapper *joystickMapper(UIWindow *w,GMTouchEngine *engine) {
    GMMapper *m=[GMMapper new];m.window=w;m.enabled=YES;m.active=YES;m.profile=GMDefaults();
    m.down=[NSMutableDictionary new];m.tapDeadlines=[NSMutableDictionary new];m.touch=engine;
    m.profile[@"bindings"][@"LS"][@"on"]=@YES;m.profile[@"bindings"][@"RS"][@"on"]=@YES;
    return m;
}
static NSString *testJoystickMatrix(void) {
    CGSize sizes[]={CGSizeMake(320,568),CGSizeMake(844,390),CGSizeMake(844,390),CGSizeMake(1024,768)};
    GMPoint dirs[]={{1,0},{-1,0},{0,1},{0,-1},{.70710678,.70710678},{-.70710678,.70710678},{.70710678,-.70710678},{-.70710678,-.70710678}};
    GMStickSample left={{.8,-.2},true},neutral={0};
    NSUInteger cases=0,frames=0,rollovers=0;double worst=0,peak=0;
    for(unsigned z=0;z<4;z++) {
        GMRecordingWindow *w=[[GMRecordingWindow alloc] initWithFrame:(CGRect){CGPointZero,sizes[z]}];
        w.bounds=(CGRect){CGPointZero,sizes[z]};
        if(z==2) {
            double fraction=sizes[z].height*4./3/sizes[z].width;
            objc_setAssociatedObject(w,(const void *)sel_registerName("legacyhle.mapper.viewport.v1"),
                [NSValue valueWithCGRect:CGRectMake((1-fraction)/2,0,fraction,1)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        for(int hz=30;hz<=120;hz*=2) for(int mode=0;mode<3;mode++) for(unsigned d=0;d<8;d++) {
            @autoreleasepool {
                GMRecordingEngine *e=[GMRecordingEngine new];GMMapper *m=joystickMapper(w,e);
                m.profile[@"rightLong"]=@(mode==1);m.profile[@"rightPaced"]=@(mode==2);e.paced=mode==2;
                [e begin:@"RT" at:CGPointMake(100,100) inWindow:w];
                GMStickSample right={dirs[d],true};GMPoint input=gm_camera_delta(right.vector,[m stickRadius:@"RS"],1,1./hz);
                double distance=hypot(input.x,input.y);
                for(int f=0;f<hz*5;f++) {
                    step(m,e,left,right,1./hz);
                    double ratio=hypot(e.frameTravel.x,e.frameTravel.y)/distance;peak=MAX(peak,ratio);
                    GMAssertTest(ratio<=1.25001,@"camera catch-up exceeded speed budget");
                    GMAssertTest([e has:@"LS"]&&[e has:@"RT"]&&m.leftStarts==1,@"camera broke LS or held button");
                    frames++;
                }
                double err=hypot(input.x*hz*5-e.rsTravel.x,input.y*hz*5-e.rsTravel.y);
                GMAssertTest(err<=distance*3.01,@"production camera lost more than bounded pending distance");
                worst=MAX(worst,err/(distance*hz*5));
                step(m,e,left,neutral,1./hz);
                GMAssertTest(![e has:@"RS"]&&[e has:@"LS"]&&[e has:@"RT"]&&hypot(m.rightCarry.x,m.rightCarry.y)==0,@"RS release disturbed LS or left debt");
                step(m,e,neutral,neutral,1./hz);
                GMAssertTest(e.activeCount==1&&[e has:@"RT"],@"LS release did not preserve other contact");
                [m clearInputs];GMAssertTest(!e.activeCount,@"cancel leaked contacts");
                rollovers+=m.rightRollovers;cases++;
            }
        }
    }
    GMRecordingWindow *w=[[GMRecordingWindow alloc] initWithFrame:CGRectMake(0,0,844,390)];
    GMRecordingEngine *e=[GMRecordingEngine new];GMMapper *m=joystickMapper(w,e);
    m.profile[@"rightWarm"]=@NO; e.missRS=YES;
    GMStickSample fine={ {.0002,0},true},right={{1,0},true},reverse={{-1,0},true};
    step(m,e,left,fine,1./120);GMAssertTest(![e has:@"RS"]&&[e has:@"LS"],@"RS transient begin fault not injected");
    step(m,e,left,fine,1./120);GMAssertTest([e has:@"RS"]&&e.rsTravel.x>0&&e.rsTravel.x<.25,@"sub-point aim lost on retry");
    e.missRSMove=YES;step(m,e,left,right,1./120);
    GMAssertTest(m.rightCarry.x>0&&[e has:@"LS"],@"rejected RS move did not retain bounded carry");
    step(m,e,left,reverse,1./120);GMAssertTest(e.frameTravel.x<0&&fabs(e.frameTravel.y)<1e-7,@"old camera debt leaked into reversal");
    step(m,e,left,neutral,1./120);GMAssertTest(![e has:@"RS"]&&[e has:@"LS"],@"neutral failed after fault recovery");
    // Fixed RS mode, distinct contact identity, direction change and neutral.
    m.profile[@"swipeRight"]=@NO;
    step(m,e,left,right,1./60);GMAssertTest([e has:@"LS"]&&[e has:@"RS"],@"dual fixed sticks did not start");
    CGPoint center=[m stickCenter:@"RS"];CGPoint position=[e.records[@"RS"][@"point"] CGPointValue];
    GMAssertTest(position.x>center.x,@"fixed RS right did not move right");
    step(m,e,left,reverse,1./60);position=[e.records[@"RS"][@"point"] CGPointValue];
    GMAssertTest(position.x<center.x,@"fixed RS reversal failed");
    [m clearInputs];GMAssertTest(!e.activeCount,@"fixed mode cancellation leaked");
    return [NSString stringWithFormat:@"PASS: %lu production GMMapper recording cases, %lu frames, %lu RS rollovers, max end-of-hold error %.4f%% over 5s, peak step/input %.3f; independent LS/RT, RS release, fault retry, sub-point aim, reversal, fixed RS and cancellation",
        (unsigned long)cases,(unsigned long)frames,(unsigned long)rollovers,worst*100,peak];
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
    e.watchRightHold=YES;
    for(int i=0;i<3600;i++)step(m,e,left,right,1./60);
    GMAssertTest(e.rightOverlapBatches>2,@"camera never established the next contact before releasing the previous one");
    e.watchRightHold=NO;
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
    step(m,e,left,(GMStickSample){{0,0},true},1./120);
    GMAssertTest([e has:@"RS"]&&[e has:@"LS"]&&hypot(m.rightCarry.x,m.rightCarry.y)==0,
        @"camera hysteresis should hold the last touch without applying stale displacement");
    step(m,e,neutral,neutral,1./120);GMAssertTest(!e.activeCount,@"paced release leaked a touch");
    NSString *matrix=testJoystickMatrix();
    return [@"PASS: native editor layout and control interactions, 12 UIKit screenshots (test canvas); H5GG overlay isolation; iOS simulator GMMapper with recording transport: three simultaneous contacts, delayed start, 60s sustained camera and independent LS/RT, transient LS retry, neutral/cancel, 20s paced rollover ordering\n" stringByAppendingString:matrix];
}

// Actual UIKit event reception on a single multitouch view, using the unmodified
// production GMTouchEngine. No recording transport. A display link drives the
// scripted sticks in real simulator time; no claim of physical/game validation.
@interface GMNativeSurface : UIView
@property(nonatomic,strong) NSMapTable<UITouch *,NSNumber *> *roles;
@property(nonatomic,strong) NSMapTable<UITouch *,NSValue *> *lastPoints;
@property(nonatomic) NSUInteger leftBegins,leftMoves,leftEnds,rightBegins,rightMoves,rightEnds,unexpected;
@property(nonatomic) double receivedRight;
@end
@implementation GMNativeSurface
- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])) { self.multipleTouchEnabled=YES;self.backgroundColor=UIColor.blackColor;
        _roles=[NSMapTable strongToStrongObjectsMapTable];_lastPoints=[NSMapTable strongToStrongObjectsMapTable]; }
    return self;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for(UITouch *t in touches) {
        CGPoint p=[t locationInView:self];BOOL rs=p.x>CGRectGetMidX(self.bounds);
        if([self.roles objectForKey:t])self.unexpected++;
        [self.roles setObject:@(rs) forKey:t];[self.lastPoints setObject:[NSValue valueWithCGPoint:p] forKey:t];
        if(rs)self.rightBegins++;else self.leftBegins++;
    }
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for(UITouch *t in touches) {
        NSNumber *r=[self.roles objectForKey:t];NSValue *old=[self.lastPoints objectForKey:t];
        if(!r||!old){self.unexpected++;continue;}
        CGPoint p=[t locationInView:self],previous=old.CGPointValue;
        if(r.boolValue){self.rightMoves++;self.receivedRight+=hypot(p.x-previous.x,p.y-previous.y);}
        else self.leftMoves++;
        [self.lastPoints setObject:[NSValue valueWithCGPoint:p] forKey:t];
    }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for(UITouch *t in touches) {
        NSNumber *r=[self.roles objectForKey:t];if(!r){self.unexpected++;continue;}
        if(r.boolValue)self.rightEnds++;else self.leftEnds++;
        [self.roles removeObjectForKey:t];[self.lastPoints removeObjectForKey:t];
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.unexpected+=touches.count;[self touchesEnded:touches withEvent:event];
}
@end
static void writeTestFile(NSString *name,NSString *result) {
    NSString *dir=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    [result writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"%@",result);
}
@interface GMNativeRunner : NSObject
@property(nonatomic,strong) GMMapper *mapper;
@property(nonatomic,strong) GMNativeSurface *surface;
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic) CFTimeInterval last,started,maxGap;
@property(nonatomic) NSUInteger frames;
- (void)start:(UIWindow *)window;
@end
@implementation GMNativeRunner
- (void)start:(UIWindow *)window {
    UIView *root=window.rootViewController.view;
    self.surface=[[GMNativeSurface alloc] initWithFrame:root.bounds];self.surface.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [root addSubview:self.surface];[root layoutIfNeeded];
    self.mapper=joystickMapper(window,[GMTouchEngine new]);
    self.link=[CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    self.link.preferredFramesPerSecond=60;
    [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)finish:(NSString *)reason {
    [self.link invalidate]; self.link=nil;
    GMNativeSurface *s=self.surface; GMMapper *m=self.mapper;
    double accepted=m.rightDeliveredDistance,difference=fabs(s.receivedRight-accepted);
    BOOL ok=!reason.length&&!m.touch.failure&&m.touch.activeCount==0&&s.roles.count==0&&s.unexpected==0&&
        s.leftBegins==1&&s.leftEnds==1&&s.leftMoves>=30&&s.rightBegins>=2&&s.rightEnds==s.rightBegins&&s.rightMoves>=100&&
        accepted>50&&difference<=MAX(2,accepted*.01);
    NSString *result=[NSString stringWithFormat:@"%@: actual UIKit touches with production GMTouchEngine, scripted display-link input (simulator only)\n"
        @"Reason: %@\nFrames: %lu\nMax observed display gap: %.2f ms\nTransport frames: %lu\n"
        @"UIKit LS begin/move/end: %lu/%lu/%lu\nUIKit RS begin/move/end: %lu/%lu/%lu\n"
        @"RS transport accepted: %.3f pt; UIKit received: %.3f pt; difference: %.3f pt\n"
        @"Unexpected phases: %lu; live UIKit contacts: %lu; live transport contacts: %lu\nEngine error: %@",
        ok?@"PASS":@"FAIL",reason?:@"phase/count/distance acceptance criteria", (unsigned long)self.frames,self.maxGap*1000,
        (unsigned long)m.touch.sentFrames,(unsigned long)s.leftBegins,(unsigned long)s.leftMoves,(unsigned long)s.leftEnds,
        (unsigned long)s.rightBegins,(unsigned long)s.rightMoves,(unsigned long)s.rightEnds,accepted,s.receivedRight,difference,
        (unsigned long)s.unexpected,(unsigned long)s.roles.count,(unsigned long)m.touch.activeCount,m.touch.failure?:@"none"];
    writeTestFile(@"gm-native-result.txt",result);
}
- (void)frame:(CADisplayLink *)link {
    @try {
        double elapsed=self.last?link.timestamp-self.last:0;self.last=link.timestamp;
        if(!self.started)self.started=link.timestamp;
        if(elapsed>self.maxGap)self.maxGap=elapsed;
        double now=link.timestamp-self.started,dt=gm_frame_dt(elapsed,link.targetTimestamp-link.timestamp);
        GMMapper *m=self.mapper; m.inputFrame++;self.frames++;
        // Both sticks active for 8s, with four deliberate camera directions.
        GMStickSample ls={0},rs={0};
        if(now<8) {
            ls=(GMStickSample){{cos(now*1.2),sin(now*1.2)},true};
            GMPoint directions[]={{1,0},{0,-1},{-1,0},{0,1}};
            rs=(GMStickSample){directions[MIN(3,(int)(now/2))],true};
        }
        [m updateSticksLeft:ls right:rs dt:dt now:link.timestamp];[m.touch flush];
        if(m.touch.failure){[self finish:@"production touch transport failed"];return;}
        if(now>=8.1)[self finish:nil];
    } @catch(NSException *ex) { [self finish:ex.reason?:ex.name]; }
}
@end

@interface GMTestDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) GMNativeRunner *nativeRunner;
@end
@implementation GMTestDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=[UIViewController new];[self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{
        if([NSProcessInfo.processInfo.arguments containsObject:@"--native-touch"]) {
            self.nativeRunner=[GMNativeRunner new];[self.nativeRunner start:self.window];return;
        }
        NSString *result;
        @try { result=test(self.window); }
        @catch(NSException *ex) { result=[@"FAIL: " stringByAppendingString:ex.reason?:ex.name]; }
        writeTestFile(@"gm-result.txt",result);
    });
    return YES;
}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(GMTestDelegate.class)); } }
