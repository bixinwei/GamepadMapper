#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <GameController/GameController.h>
#import "GMCore.h"
#import "GMTouchEngine.h"
#import <math.h>

static NSArray<NSString *> *GMKeys(void) { return @[@"A",@"B",@"X",@"Y",@"LB",@"RB",@"LT",@"RT",@"↑",@"↓",@"←",@"→",@"L3",@"R3",@"Menu",@"View",@"LS",@"RS"]; }
static UIColor *GMAccent(void) { return [UIColor colorWithRed:0.25 green:0.86 blue:0.65 alpha:1]; }
static NSString *GMOrientation(UIWindow *w) { return w.bounds.size.width>=w.bounds.size.height?@"landscape":@"portrait"; }
static CGPoint GMClampPoint(CGPoint p, CGRect bounds) { return CGPointMake(gm_clamp(p.x,CGRectGetMinX(bounds)+2,CGRectGetMaxX(bounds)-2),gm_clamp(p.y,CGRectGetMinY(bounds)+2,CGRectGetMaxY(bounds)-2)); }
static NSString *GMProfilePath(void) {
    NSString *doc=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    if (!doc.length) return nil;
    NSString *identifier=NSBundle.mainBundle.bundleIdentifier ?: @"guest";
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"];
    identifier=[[identifier componentsSeparatedByCharactersInSet:allowed.invertedSet] componentsJoinedByString:@"_"];
    NSString *dir=[doc stringByAppendingPathComponent:@"GamepadMapper"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:[identifier stringByAppendingPathExtension:@"json"]];
}
static NSMutableDictionary *GMDefaults(void) {
    NSArray *keys=GMKeys();
    double xy[][2]={{.82,.68},{.91,.79},{.71,.79},{.82,.89},{.10,.13},{.90,.13},{.11,.28},{.89,.28},{.25,.50},{.25,.74},{.15,.62},{.35,.62},{.16,.86},{.70,.60},{.5,.12},{.40,.12},{.21,.75},{.73,.45}};
    NSMutableDictionary *map=[NSMutableDictionary new];
    for (NSUInteger i=0;i<keys.count;i++) map[keys[i]]=[@{@"x":@(xy[i][0]),@"y":@(xy[i][1]),@"on":@([keys[i] isEqualToString:@"A"])} mutableCopy];
    return [@{@"bindings":map,@"enabled":@NO,@"deadzone":@.15,@"sensitivity":@1.0,@"radius":@.115,@"swipeRight":@YES} mutableCopy];
}
static NSMutableDictionary *GMParseProfile(id raw) {
    NSMutableDictionary *p=GMDefaults(); if (![raw isKindOfClass:NSDictionary.class]) return p;
    NSDictionary *r=raw;
    for (NSString *k in @[@"enabled",@"swipeRight"]) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@([r[k] boolValue]);
    if ([r[@"deadzone"] isKindOfClass:NSNumber.class]) p[@"deadzone"]=@(gm_clamp([r[@"deadzone"] doubleValue],.03,.5));
    if ([r[@"sensitivity"] isKindOfClass:NSNumber.class]) p[@"sensitivity"]=@(gm_clamp([r[@"sensitivity"] doubleValue],.3,2.5));
    if ([r[@"radius"] isKindOfClass:NSNumber.class]) p[@"radius"]=@(gm_clamp([r[@"radius"] doubleValue],.04,.25));
    id b=r[@"bindings"];
    if ([b isKindOfClass:NSDictionary.class]) for (NSString *k in GMKeys()) {
        id entry=b[k]; if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *dst=p[@"bindings"][k];
        for (NSString *axis in @[@"x",@"y"]) if ([entry[axis] isKindOfClass:NSNumber.class]) dst[axis]=@(gm_clamp([entry[axis] doubleValue],.02,.98));
        if ([entry[@"on"] isKindOfClass:NSNumber.class]) dst[@"on"]=@([entry[@"on"] boolValue]);
    }
    return p;
}

@class GMMapper;
@interface GMMarker : UILabel
@property(nonatomic,copy) NSString *keyName;
@end
@implementation GMMarker @end
@interface GMOverlay : UIView
@property(nonatomic,weak) GMMapper *mapper;
@property(nonatomic,strong) UIButton *bubble;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) UIButton *enableButton;
@property(nonatomic,strong) UIButton *testButton;
@property(nonatomic,strong) UIButton *rightModeButton;
@property(nonatomic,strong) UILabel *deadLabel;
@property(nonatomic,strong) UILabel *sensitivityLabel;
@property(nonatomic,strong) UILabel *radiusLabel;
@property(nonatomic,strong) UISlider *deadSlider;
@property(nonatomic,strong) UISlider *sensitivitySlider;
@property(nonatomic,strong) UISlider *radiusSlider;
@property(nonatomic,strong) NSMutableDictionary<NSString *,GMMarker *> *markers;
@property(nonatomic,strong) UIButton *testTarget;
@property(nonatomic,strong) UILabel *testResult;
@property(nonatomic,strong) UIButton *exitTest;
@property(nonatomic) BOOL editing;
@property(nonatomic) BOOL testing;
@property(nonatomic) BOOL panelCollapsed;
- (void)refresh;
@end

// Separate app-local overlay window. Transparent regions must not steal game touches.
@interface GMOverlayWindow : UIWindow
@property(nonatomic,weak) GMOverlay *mapperView;
@end
@implementation GMOverlayWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    GMOverlay *v=self.mapperView;
    if (self.hidden || self.alpha<.01 || !self.userInteractionEnabled || !v || v.hidden || v.alpha<.01) return nil;
    // The overlay itself implements passthrough whenever editor/self-test is closed.
    UIView *hit=[v hitTest:[self convertPoint:point toView:v] withEvent:event];
    return hit;
}
@end
@interface GMOverlayController : UIViewController
@end
@implementation GMOverlayController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end

@interface GMMapper : NSObject
@property(nonatomic,strong) GMTouchEngine *touch;
@property(nonatomic,strong) GMOverlay *overlay;
@property(nonatomic,strong) GMOverlayWindow *overlayWindow;
@property(nonatomic,strong) NSTimer *topTimer;
@property(nonatomic) NSUInteger topChecks;
@property(nonatomic) NSUInteger topRepairs;
@property(nonatomic,strong) CADisplayLink *clock;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,strong) GCController *controller;
@property(nonatomic,strong) NSMutableDictionary *profiles;
@property(nonatomic,strong) NSMutableDictionary *profile;
@property(nonatomic,copy) NSString *orientation;
@property(nonatomic,copy) NSString *profilePath;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *down;
@property(nonatomic) BOOL waitNeutral;
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL active;
@property(nonatomic) NSUInteger testHits;
@property(nonatomic) NSUInteger testFrames;
@property(nonatomic) BOOL testPressed;
@property(nonatomic) BOOL inTestDispatch;
@property(nonatomic) CGPoint rightPoint;
@property(nonatomic) BOOL rightRestart;
@property(nonatomic) CFTimeInterval lastTick;
@property(nonatomic) CFTimeInterval lastStatus;
@property(nonatomic) CGSize lastSize;
@property(nonatomic,copy) NSString *note;
- (void)install;
- (void)save;
- (void)toggleEditor;
- (void)toggleEnabled;
- (void)startTest;
- (void)stopTest;
- (void)recordHit;
- (void)writeDiagnostic;
- (void)resetProfile;
- (void)flipRightMode;
- (CGPoint)pointFor:(NSString *)key;
- (CGPoint)markerPointFor:(NSString *)key;
- (void)ensureTop;
- (void)repairTopFor:(UIWindow *)game;
- (void)attachTo:(UIWindow *)w;
- (void)detachOverlay;
- (UIWindow *)findWindow;
- (void)marker:(NSString *)key moved:(CGPoint)p;
- (void)toggleBinding:(NSString *)key;
- (void)slidersChanged;
- (NSString *)statusText;
@end

static UIButton *GMButton(NSString *title,id target,SEL action) {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; b.titleLabel.adjustsFontSizeToFitWidth=YES; b.titleLabel.minimumScaleFactor=.7;
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; b.backgroundColor=[UIColor colorWithWhite:.25 alpha:.95];
    b.layer.cornerRadius=9; [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
static UILabel *GMLabel(CGFloat size) { UILabel *l=[UILabel new]; l.font=[UIFont systemFontOfSize:size weight:UIFontWeightMedium]; l.textColor=UIColor.whiteColor; return l; }
static UISlider *GMSlider(float min,float max,id target) { UISlider *s=[UISlider new]; s.minimumValue=min; s.maximumValue=max; s.minimumTrackTintColor=GMAccent(); [s addTarget:target action:@selector(slidersChanged) forControlEvents:UIControlEventValueChanged]; return s; }
@implementation GMOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.backgroundColor=UIColor.clearColor; self.multipleTouchEnabled=YES;
    _markers=[NSMutableDictionary new];
    _bubble=GMButton(@"GM",self,@selector(onBubble)); _bubble.backgroundColor=[UIColor colorWithRed:.10 green:.16 blue:.21 alpha:.82]; _bubble.layer.borderWidth=1.0; _bubble.layer.borderColor=GMAccent().CGColor;
    [self addSubview:_bubble];
    _panel=[UIView new]; _panel.backgroundColor=[UIColor colorWithRed:.07 green:.11 blue:.15 alpha:.94]; _panel.layer.cornerRadius=14; _panel.hidden=YES; [self addSubview:_panel];
    _status=GMLabel(11); _status.numberOfLines=2; [_panel addSubview:_status];
    _enableButton=GMButton(@"启用",self,@selector(onEnable)); [_panel addSubview:_enableButton];
    _testButton=GMButton(@"A 键自检",self,@selector(onTest)); [_panel addSubview:_testButton];
    _rightModeButton=GMButton(@"右摇杆",self,@selector(onRight)); [_panel addSubview:_rightModeButton];
    UIButton *reset=GMButton(@"重置",self,@selector(onReset)); reset.tag=101; [_panel addSubview:reset];
    UIButton *close=GMButton(@"保存关闭",self,@selector(onClose)); close.tag=102; [_panel addSubview:close];
    UIButton *collapse=GMButton(@"收起",self,@selector(onCollapse)); collapse.tag=103; [_panel addSubview:collapse];
    _deadLabel=GMLabel(10); _sensitivityLabel=GMLabel(10); _radiusLabel=GMLabel(10);
    _deadSlider=GMSlider(.03,.50,self); _sensitivitySlider=GMSlider(.30,2.5,self); _radiusSlider=GMSlider(.04,.25,self);
    for (UIView *v in @[_deadLabel,_sensitivityLabel,_radiusLabel,_deadSlider,_sensitivitySlider,_radiusSlider]) [_panel addSubview:v];
    for (NSString *k in GMKeys()) {
        GMMarker *m=[GMMarker new]; m.keyName=k; m.text=k; m.textColor=UIColor.whiteColor; m.textAlignment=NSTextAlignmentCenter; m.font=[UIFont boldSystemFontOfSize:12]; m.userInteractionEnabled=YES; m.layer.borderWidth=2;
        UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)]; [m addGestureRecognizer:pan];
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onMarkerTap:)]; [tap requireGestureRecognizerToFail:pan]; [m addGestureRecognizer:tap];
        m.hidden=YES; _markers[k]=m; [self insertSubview:m belowSubview:_panel];
    }
    _testTarget=GMButton(@"按手柄 A 点击这里",self,@selector(onHit)); _testTarget.hidden=YES; _testTarget.backgroundColor=[UIColor colorWithRed:.04 green:.42 blue:.32 alpha:1]; [self addSubview:_testTarget];
    _testResult=GMLabel(15); _testResult.numberOfLines=0; _testResult.textAlignment=NSTextAlignmentCenter; _testResult.hidden=YES; [self addSubview:_testResult];
    _exitTest=GMButton(@"结束自检",self,@selector(onExitTest)); _exitTest.hidden=YES; [self addSubview:_exitTest];
    return self;
}
- (void)onBubble { if (self.editing) { self.panelCollapsed=NO; [self refresh]; } else [self.mapper toggleEditor]; }
- (void)onClose { [self.mapper toggleEditor]; }
- (void)onCollapse { self.panelCollapsed=YES; [self refresh]; }
- (void)onEnable { [self.mapper toggleEnabled]; }
- (void)onTest { [self.mapper startTest]; }
- (void)onRight { [self.mapper flipRightMode]; }
- (void)onReset { [self.mapper resetProfile]; }
- (void)onExitTest { [self.mapper stopTest]; }
- (void)onHit { [self.mapper recordHit]; }
- (void)slidersChanged { [self.mapper slidersChanged]; }
- (void)onPan:(UIPanGestureRecognizer *)pan { GMMarker *m=(GMMarker *)pan.view; if (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged || pan.state==UIGestureRecognizerStateEnded) { [self.mapper marker:m.keyName moved:[pan locationInView:self]]; if (pan.state==UIGestureRecognizerStateEnded) [self.mapper save]; } }
- (void)onMarkerTap:(UITapGestureRecognizer *)tap { [self.mapper toggleBinding:((GMMarker *)tap.view).keyName]; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event { if (self.hidden || self.alpha<.01 || !self.userInteractionEnabled) return nil; UIView *hit=[super hitTest:p withEvent:event]; return (!self.editing && !self.testing && hit==self)?nil:hit; }
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width,h=self.bounds.size.height; UIEdgeInsets safe=self.safeAreaInsets;
    _bubble.frame=CGRectMake(MAX(safe.left+6,w-safe.right-48),safe.top+5,42,32);
    CGFloat panelW=MIN(w-safe.left-safe.right-12,470); panelW=MAX(270,panelW);
    _panel.frame=CGRectMake(MAX(safe.left+4,(w-panelW)/2),safe.top+4,panelW,128);
    _status.frame=CGRectMake(8,3,panelW-62,30);
    [_panel viewWithTag:103].frame=CGRectMake(panelW-50,4,44,26);
    NSArray *buttons=@[_enableButton,_testButton,_rightModeButton,[_panel viewWithTag:101],[_panel viewWithTag:102]];
    CGFloat bw=(panelW-28)/5;
    for (NSUInteger i=0;i<buttons.count;i++) ((UIView *)buttons[i]).frame=CGRectMake(6+i*(bw+4),34,bw,30);
    NSArray *labels=@[_deadLabel,_sensitivityLabel,_radiusLabel],*sliders=@[_deadSlider,_sensitivitySlider,_radiusSlider];
    CGFloat cw=(panelW-24)/3;
    for (NSUInteger i=0;i<3;i++) { ((UIView *)labels[i]).frame=CGRectMake(8+i*(cw+4),71,cw,14); ((UIView *)sliders[i]).frame=CGRectMake(8+i*(cw+4),88,cw,30); }
    for (NSString *k in _markers) { GMMarker *m=_markers[k]; CGFloat size=([k isEqual:@"LS"]||[k isEqual:@"RS"])?54:42; m.bounds=CGRectMake(0,0,size,size); m.center=[self.mapper markerPointFor:k]; m.layer.cornerRadius=size/2; }
    _testResult.frame=CGRectMake(safe.left+12,safe.top+16,w-safe.left-safe.right-24,100);
    CGFloat targetW=MIN(w-32,220); _testTarget.frame=CGRectMake((w-targetW)/2,(h-70)/2,targetW,70);
    _exitTest.frame=CGRectMake((w-120)/2,MAX(safe.top+126,h-safe.bottom-60),120,40);
}
- (void)refresh {
    self.backgroundColor=self.testing?[UIColor colorWithRed:.05 green:.08 blue:.12 alpha:.94]:(self.editing?[UIColor colorWithWhite:0 alpha:.17]:UIColor.clearColor);
    self.panel.hidden=!self.editing||self.panelCollapsed; self.bubble.hidden=self.testing||(self.editing&&!self.panelCollapsed);
    [self.bubble setTitle:self.editing?@"面板":@"GM" forState:UIControlStateNormal];
    if (!self.bubble.hidden) [self bringSubviewToFront:self.bubble];
    self.testTarget.hidden=!self.testing; self.testResult.hidden=!self.testing; self.exitTest.hidden=!self.testing;
    [self.enableButton setTitle:self.mapper.enabled?@"已启用":@"启用" forState:UIControlStateNormal];
    self.enableButton.backgroundColor=self.mapper.enabled?[UIColor colorWithRed:.05 green:.40 blue:.29 alpha:1]:[UIColor colorWithWhite:.25 alpha:1];
    [self.rightModeButton setTitle:[self.mapper.profile[@"swipeRight"] boolValue]?@"RS:滑动":@"RS:摇杆" forState:UIControlStateNormal];
    self.status.text=[self.mapper statusText];
    self.deadLabel.text=[NSString stringWithFormat:@"死区 %.0f%%",[self.mapper.profile[@"deadzone"] doubleValue]*100]; self.deadSlider.value=[self.mapper.profile[@"deadzone"] floatValue];
    self.sensitivityLabel.text=[NSString stringWithFormat:@"灵敏度 %.1f",[self.mapper.profile[@"sensitivity"] doubleValue]]; self.sensitivitySlider.value=[self.mapper.profile[@"sensitivity"] floatValue];
    self.radiusLabel.text=[NSString stringWithFormat:@"半径 %.0f%%",[self.mapper.profile[@"radius"] doubleValue]*100]; self.radiusSlider.value=[self.mapper.profile[@"radius"] floatValue];
    for (NSString *k in self.markers) { UILabel *m=self.markers[k]; BOOL on=[self.mapper.profile[@"bindings"][k][@"on"] boolValue]; m.hidden=!self.editing; m.backgroundColor=on?[UIColor colorWithRed:.04 green:.42 blue:.30 alpha:.85]:[UIColor colorWithWhite:.16 alpha:.72]; m.layer.borderColor=(on?GMAccent():[UIColor colorWithWhite:.7 alpha:.6]).CGColor; }
    self.testResult.text=[NSString stringWithFormat:@"A 键触摸自检\n已接收目标点击：%lu · 发送事件帧：%lu\n%@",(unsigned long)self.mapper.testHits,(unsigned long)(self.mapper.touch.sentFrames-self.mapper.testFrames),[self.mapper statusText]];
    if (!CGRectEqualToRect(self.bounds,CGRectZero)) [self setNeedsLayout];
}
@end

@implementation GMMapper
- (void)install {
    self.touch=[GMTouchEngine new]; self.down=[NSMutableDictionary new]; self.waitNeutral=YES; self.note=@"拖动定位 · 点标记启用/禁用";
    self.profilePath=GMProfilePath(); self.profiles=[NSMutableDictionary new];
    NSData *data=self.profilePath?[NSData dataWithContentsOfFile:self.profilePath]:nil;
    id stored=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    if ([stored isKindOfClass:NSDictionary.class]) for (NSString *k in @[@"portrait",@"landscape"]) if (stored[k]) self.profiles[k]=GMParseProfile(stored[k]);
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(onInactive:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    self.active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    self.clock=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)]; self.clock.preferredFramesPerSecond=60; [self.clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    self.clock.paused=!self.active;
    // Timer is independent of the input poll and also runs without a connected gamepad.
    self.topTimer=[NSTimer timerWithTimeInterval:3.0 target:self selector:@selector(onTopTimer:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:self.topTimer forMode:NSRunLoopCommonModes];
    if (self.active) [self ensureTop];
    NSLog(@"[GamepadMapper 0.2] loaded in %@",NSBundle.mainBundle.bundleIdentifier);
}
- (void)onInactive:(NSNotification *)n { self.active=NO; self.clock.paused=YES; [self clearInputs]; self.overlayWindow.hidden=YES; }
- (void)onActive:(NSNotification *)n { self.active=YES; self.lastTick=0; self.clock.paused=NO; self.waitNeutral=YES; [self ensureTop]; }
- (void)onTopTimer:(NSTimer *)timer {
    // Recover if a guest app missed the foreground notification, but never raise while backgrounded.
    BOOL foreground=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    if (foreground && !self.active) { self.active=YES; self.lastTick=0; self.clock.paused=NO; self.waitNeutral=YES; }
    if (foreground && self.active) [self ensureTop];
}
- (void)clearInputs { [self.touch cancelAll]; [self.down removeAllObjects]; self.waitNeutral=YES; self.rightRestart=NO; self.testPressed=NO; }
- (BOOL)isGameWindow:(UIWindow *)w {
    if (!w || w==self.overlayWindow || [w isKindOfClass:GMOverlayWindow.class] || w.hidden || w.alpha<.01 || CGRectIsEmpty(w.bounds)) return NO;
    // Don't attach to system text/keyboard windows, which may become key temporarily.
    NSString *name=NSStringFromClass(w.class);
    if ([name containsString:@"Keyboard"] || [name containsString:@"TextEffects"] || [name containsString:@"InputSet"]) return NO;
    return w.bounds.size.width>=80 && w.bounds.size.height>=80;
}
- (NSArray<UIWindow *> *)candidateWindows {
    UIApplication *app=UIApplication.sharedApplication;
    NSMutableArray<UIWindow *> *windows=[NSMutableArray new];
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || (scene.activationState!=UISceneActivationStateForegroundActive && scene.activationState!=UISceneActivationStateForegroundInactive)) continue;
        [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
    }
    // Older/custom game windows and games that do not supply a root controller are supported too.
    if (!windows.count) [windows addObjectsFromArray:app.windows];
    return windows;
}
- (UIWindow *)findWindow {
    UIWindow *best=nil; double bestScore=-1;
    for (UIWindow *w in [self candidateWindows]) {
        if (![self isGameWindow:w]) continue;
        if (w.isKeyWindow && w.windowLevel<UIWindowLevelAlert) return w;
        double area=w.bounds.size.width*w.bounds.size.height;
        double score=area+(w==self.window?area*.05:0)+(w.rootViewController?area*.03:0);
        if (w.windowLevel==UIWindowLevelNormal) score+=area*.10;
        if (w.isKeyWindow) score+=area*.15;
        if (score>bestScore) { bestScore=score; best=w; }
    }
    return best;
}
- (void)detachOverlay {
    self.overlayWindow.hidden=YES;
    self.overlayWindow.mapperView=nil;
    self.overlayWindow.rootViewController=nil;
    self.overlayWindow=nil;
    [self.overlay removeFromSuperview]; self.overlay=nil;
}
- (void)attachTo:(UIWindow *)w {
    [self clearInputs]; [self save]; [self detachOverlay]; self.window=w; self.lastSize=w.bounds.size;
    self.orientation=GMOrientation(w); self.profile=self.profiles[self.orientation] ?: GMDefaults(); self.profiles[self.orientation]=self.profile;
    self.enabled=[self.profile[@"enabled"] boolValue] && !self.touch.failure;
    // Keep UI in the same scene as the game, but in its own window.
    GMOverlayWindow *ow=w.windowScene ? [[GMOverlayWindow alloc] initWithWindowScene:w.windowScene] : [[GMOverlayWindow alloc] initWithFrame:w.frame];
    if (w.windowScene) ow.frame=w.windowScene.coordinateSpace.bounds;
    ow.backgroundColor=UIColor.clearColor; ow.opaque=NO; ow.userInteractionEnabled=YES;
    ow.windowLevel=UIWindowLevelAlert+1;
    self.overlayWindow=ow;
    self.overlay=[[GMOverlay alloc] initWithFrame:ow.bounds]; self.overlay.mapper=self;
    GMOverlayController *vc=[GMOverlayController new]; vc.view=self.overlay;
    ow.rootViewController=vc; ow.mapperView=self.overlay;
    // Do NOT call makeKeyAndVisible: that can steal the game's existing key window.
    ow.hidden=NO;
    [self.overlay refresh]; [self repairTopFor:w];
}
- (void)repairTopFor:(UIWindow *)game {
    GMOverlayWindow *ow=self.overlayWindow;
    if (!ow || !game || !self.active) return;
    self.topChecks++;
    BOOL repaired=NO;
    CGFloat top=UIWindowLevelAlert;
    NSArray<UIWindow *> *peers=game.windowScene ? game.windowScene.windows : UIApplication.sharedApplication.windows;
    for (UIWindow *peer in peers) {
        if (peer==ow || peer.hidden || peer.alpha<.01 || !isfinite(peer.windowLevel)) continue;
        top=MAX(top,peer.windowLevel);
    }
    // Strictly above every visible peer within the game's application/scene.
    // Don't repeatedly toggle hidden; a level assignment is sufficient, and preserves gestures.
    if (!isfinite(ow.windowLevel) || ow.windowLevel<=top) {
        CGFloat target=top+MAX(1.0,fabs(top)*0.000001);
        if (isfinite(target) && target>top) { ow.windowLevel=target; repaired=YES; }
    }
    CGRect desired=game.windowScene ? game.windowScene.coordinateSpace.bounds : game.frame;
    if (!CGRectIsEmpty(desired) && !CGRectEqualToRect(ow.frame,desired)) {
        ow.frame=desired; [self.overlay setNeedsLayout]; repaired=YES;
    }
    if (ow.rootViewController.view!=self.overlay || ow.mapperView!=self.overlay) {
        GMOverlayController *vc=[GMOverlayController new]; vc.view=self.overlay;
        ow.rootViewController=vc; ow.mapperView=self.overlay; repaired=YES;
    }
    if (ow.hidden) { ow.hidden=NO; repaired=YES; }
    if (ow.alpha<.99) { ow.alpha=1; repaired=YES; }
    if (self.overlay.hidden || self.overlay.alpha<.99) { self.overlay.hidden=NO; self.overlay.alpha=1; repaired=YES; }
    if (!ow.userInteractionEnabled || !self.overlay.userInteractionEnabled) { ow.userInteractionEnabled=YES; self.overlay.userInteractionEnabled=YES; repaired=YES; }
    if (repaired) { self.topRepairs++; NSLog(@"[GamepadMapper 0.2] restored overlay, level=%.1f, repairs=%lu",ow.windowLevel,(unsigned long)self.topRepairs); }
}
- (void)ensureTop {
    if (!self.active) return;
    UIWindow *w=[self findWindow];
    if (!w) {
        if (self.overlayWindow) { [self clearInputs]; [self detachOverlay]; self.window=nil; }
        return;
    }
    if (w!=self.window || !self.overlayWindow || self.overlayWindow.windowScene!=w.windowScene || ![self.orientation isEqual:GMOrientation(w)]) {
        [self attachTo:w]; return;
    }
    [self repairTopFor:w];
}
- (void)save {
    if (!self.profilePath || !self.profile || !self.orientation) return;
    self.profiles[self.orientation]=self.profile;
    NSError *e=nil; NSData *data=[NSJSONSerialization dataWithJSONObject:self.profiles options:NSJSONWritingPrettyPrinted error:&e];
    if (!data || ![data writeToFile:self.profilePath options:NSDataWritingAtomic error:&e]) { self.note=@"配置保存失败"; NSLog(@"[GamepadMapper] save: %@",e); }
}
- (CGPoint)pointFor:(NSString *)key { NSDictionary *b=self.profile[@"bindings"][key]; CGRect r=self.window.bounds; return GMClampPoint(CGPointMake(r.origin.x+[b[@"x"] doubleValue]*r.size.width,r.origin.y+[b[@"y"] doubleValue]*r.size.height),r); }
- (CGPoint)markerPointFor:(NSString *)key {
    CGPoint gamePoint=[self pointFor:key];
    UIWindow *game=self.window; GMOverlayWindow *ow=self.overlayWindow;
    if (!game || !ow) return gamePoint;
    CGPoint overlayPoint=[game convertPoint:gamePoint toWindow:ow];
    return [ow convertPoint:overlayPoint toView:self.overlay];
}
- (BOOL)bindingOn:(NSString *)key { return [self.profile[@"bindings"][key][@"on"] boolValue]; }
- (void)marker:(NSString *)key moved:(CGPoint)p {
    if (!self.overlay.editing) return;
    CGRect r=self.window.bounds; if (CGRectIsEmpty(r) || !self.overlayWindow) return;
    CGPoint overlayPoint=[self.overlay convertPoint:p toView:self.overlayWindow];
    p=[self.overlayWindow convertPoint:overlayPoint toWindow:self.window];
    NSMutableDictionary *b=self.profile[@"bindings"][key]; b[@"x"]=@(gm_clamp((p.x-r.origin.x)/r.size.width,.02,.98)); b[@"y"]=@(gm_clamp((p.y-r.origin.y)/r.size.height,.02,.98)); b[@"on"]=@YES;
    [self.overlay refresh]; [self.overlay layoutIfNeeded];
}
- (void)toggleBinding:(NSString *)key { NSMutableDictionary *b=self.profile[@"bindings"][key]; b[@"on"]=@(![b[@"on"] boolValue]); [self save]; [self.overlay refresh]; }
- (void)toggleEditor { if (self.overlay.testing) { [self stopTest]; return; } [self clearInputs]; self.overlay.editing=!self.overlay.editing; self.overlay.panelCollapsed=NO; if (!self.overlay.editing) [self save]; [self.overlay refresh]; }
- (void)toggleEnabled { [self clearInputs]; if (!self.enabled) [self.touch resetFailure]; self.enabled=!self.enabled; self.profile[@"enabled"]=@(self.enabled); [self save]; [self.overlay refresh]; }
- (void)flipRightMode { self.profile[@"swipeRight"]=@(![self.profile[@"swipeRight"] boolValue]); [self clearInputs]; [self save]; [self.overlay refresh]; }
- (void)resetProfile { [self clearInputs]; self.profile=GMDefaults(); self.enabled=NO; [self.touch resetFailure]; [self save]; [self.overlay refresh]; }
- (void)slidersChanged { if (!self.overlay.editing) return; self.profile[@"deadzone"]=@(self.overlay.deadSlider.value); self.profile[@"sensitivity"]=@(self.overlay.sensitivitySlider.value); self.profile[@"radius"]=@(self.overlay.radiusSlider.value); [self save]; [self.overlay refresh]; }
- (void)startTest { [self clearInputs]; [self.touch resetFailure]; self.testHits=0; self.testFrames=self.touch.sentFrames; self.overlay.editing=NO; self.overlay.testing=YES; [self.overlay refresh]; [self.overlay layoutIfNeeded]; }
- (void)stopTest { [self clearInputs]; [self writeDiagnostic]; self.overlay.testing=NO; self.overlay.editing=YES; self.overlay.panelCollapsed=NO; [self.overlay refresh]; }
- (void)recordHit { if (!self.inTestDispatch) return; self.testHits++; [self.overlay refresh]; }
- (void)writeDiagnostic {
    if (!self.profilePath) return;
    NSString *path=[[self.profilePath stringByDeletingPathExtension] stringByAppendingString:@"-diagnostic.txt"];
    NSString *report=[NSString stringWithFormat:@"GamepadMapper 0.2\nOS: %@\nBundle: %@\nController: %@\nTest dispatch frames: %lu\nConfirmed UIControl clicks: %lu\nOverlay checks: %lu\nOverlay repairs: %lu\nOverlay level: %.1f\nLast error: %@\n",UIDevice.currentDevice.systemVersion,NSBundle.mainBundle.bundleIdentifier,self.controller.vendorName ?: @"(none)",(unsigned long)(self.touch.sentFrames-self.testFrames),(unsigned long)self.testHits,(unsigned long)self.topChecks,(unsigned long)self.topRepairs,self.overlayWindow.windowLevel,self.touch.failure ?: @"(none)"];
    [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
- (NSString *)statusText {
    if (self.touch.failure) return self.touch.failure;
    if (!self.controller) return @"未连接兼容手柄（需扩展手柄模式）";
    return [NSString stringWithFormat:@"%@ · %@",self.controller.vendorName ?: @"手柄",self.note ?: @""];
}
- (NSDictionary<NSString *,NSNumber *> *)buttons:(GCExtendedGamepad *)p {
    BOOL lt=gm_trigger_pressed(p.leftTrigger.value,[self.down[@"LT"] boolValue]);
    BOOL rt=gm_trigger_pressed(p.rightTrigger.value,[self.down[@"RT"] boolValue]);
    BOOL menu=NO,view=NO,l3=NO,r3=NO;
    if (@available(iOS 13.0,*)) { menu=p.buttonMenu.isPressed; l3=p.leftThumbstickButton.isPressed; r3=p.rightThumbstickButton.isPressed; }
    if (@available(iOS 13.0,*)) view=p.buttonOptions.isPressed;
    return @{@"A":@(p.buttonA.isPressed),@"B":@(p.buttonB.isPressed),@"X":@(p.buttonX.isPressed),@"Y":@(p.buttonY.isPressed),@"LB":@(p.leftShoulder.isPressed),@"RB":@(p.rightShoulder.isPressed),@"LT":@(lt),@"RT":@(rt),@"↑":@(p.dpad.up.isPressed),@"↓":@(p.dpad.down.isPressed),@"←":@(p.dpad.left.isPressed),@"→":@(p.dpad.right.isPressed),@"L3":@(l3),@"R3":@(r3),@"Menu":@(menu),@"View":@(view)};
}
- (void)handleStick:(NSString *)key vector:(GMPoint)v dt:(double)dt {
    if (![self bindingOn:key] || !gm_stick_active(v)) { [self.touch end:key]; if ([key isEqual:@"RS"]) self.rightRestart=NO; return; }
    CGPoint center=[self pointFor:key]; CGRect bounds=self.window.bounds;
    double radius=MIN(bounds.size.width,bounds.size.height)*[self.profile[@"radius"] doubleValue];
    BOOL swipe=[key isEqual:@"RS"] && [self.profile[@"swipeRight"] boolValue];
    if (![self.touch has:key]) {
        [self.touch begin:key at:center inWindow:self.window]; if (swipe) { self.rightPoint=center; self.rightRestart=NO; } return;
    }
    if (!swipe) { GMPoint o=gm_offset((GMPoint){center.x,center.y},v,radius); [self.touch move:key at:GMClampPoint(CGPointMake(o.x,o.y),bounds)]; return; }
    // Relative camera mode: continuous short swipes, lift and restart around anchor.
    if (self.rightRestart) { [self.touch end:key]; return; }
    CGFloat speed=radius*4.0; CGPoint next=CGPointMake(self.rightPoint.x+v.x*speed*dt,self.rightPoint.y+v.y*speed*dt);
    CGFloat dx=next.x-center.x,dy=next.y-center.y,dist=hypot(dx,dy);
    if (dist>=radius) { next=CGPointMake(center.x+dx*radius/dist,center.y+dy*radius/dist); self.rightRestart=YES; }
    self.rightPoint=GMClampPoint(next,bounds); [self.touch move:key at:self.rightPoint];
}
- (void)tick:(CADisplayLink *)link {
    if (!self.active) return;
    CFTimeInterval now=link.timestamp; double dt=self.lastTick?gm_clamp(now-self.lastTick,0,.05):1.0/60.0; self.lastTick=now;
    // Resolve the game window at input cadence, but stacking is independently checked every 3 seconds.
    UIWindow *w=self.window;
    if (![self isGameWindow:w] || !self.overlayWindow || self.overlayWindow.windowScene!=w.windowScene || ![self.orientation isEqual:GMOrientation(w)]) {
        [self ensureTop]; w=self.window;
    }
    if (!w || !self.overlayWindow) return;
    if (!CGSizeEqualToSize(w.bounds.size,self.lastSize)) { [self clearInputs]; self.lastSize=w.bounds.size; [self repairTopFor:w]; [self.overlay refresh]; }
    GCController *c=nil; for (GCController *candidate in GCController.controllers) if (candidate.extendedGamepad) { if (candidate==self.controller) { c=candidate; break; } if (!c) c=candidate; }
    if (c!=self.controller) { [self clearInputs]; self.controller=c; [self.overlay refresh]; }
    if (now-self.lastStatus>.4) { self.lastStatus=now; if (self.overlay.editing || self.overlay.testing) [self.overlay refresh]; }
    if (!c) return;
    GCExtendedGamepad *p=c.extendedGamepad;
    if (!p) return;
    NSDictionary *buttons=[self buttons:p]; double deadzone=[self.profile[@"deadzone"] doubleValue],sensitivity=[self.profile[@"sensitivity"] doubleValue];
    GMPoint ls=gm_stick(p.leftThumbstick.xAxis.value,p.leftThumbstick.yAxis.value,deadzone,sensitivity),rs=gm_stick(p.rightThumbstick.xAxis.value,p.rightThumbstick.yAxis.value,deadzone,sensitivity);
    if (self.waitNeutral) { if ([buttons.allValues containsObject:@YES] || gm_stick_active(ls) || gm_stick_active(rs)) return; self.waitNeutral=NO; }
    if (self.overlay.testing) {
        BOOL pressed=p.buttonA.isPressed;
        if (pressed && !self.testPressed) { CGPoint center=[self.overlay.testTarget convertPoint:CGPointMake(self.overlay.testTarget.bounds.size.width/2,self.overlay.testTarget.bounds.size.height/2) toView:self.overlayWindow]; [self.touch begin:@"TEST" at:center inWindow:self.overlayWindow]; }
        if (!pressed && self.testPressed) [self.touch end:@"TEST"];
        self.testPressed=pressed; self.inTestDispatch=YES; [self.touch flush]; self.inTestDispatch=NO; return;
    }
    if (self.overlay.editing || !self.enabled || self.touch.failure) return;
    for (NSString *k in buttons) {
        BOOL pressed=[buttons[k] boolValue]; BOOL was=[self.down[k] boolValue]; self.down[k]=@(pressed);
        if (pressed&&!was&&[self bindingOn:k]) [self.touch begin:k at:[self pointFor:k] inWindow:w];
        else if (!pressed&&was) [self.touch end:k];
    }
    [self handleStick:@"LS" vector:ls dt:dt]; [self handleStick:@"RS" vector:rs dt:dt];
    if (![self.touch flush]) { self.enabled=NO; self.profile[@"enabled"]=@NO; [self save]; [self writeDiagnostic]; [self.overlay refresh]; }
}
@end

// A single instance per guest process, no Substrate/ElleKit hook dependency.
__attribute__((constructor)) static void GMEntry(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static GMMapper *mapper=nil;
        if (mapper) return;
        mapper=[GMMapper new]; [mapper install];
    });
}
