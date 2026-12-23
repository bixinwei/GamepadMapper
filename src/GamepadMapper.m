#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <GameController/GameController.h>
#import "GMCore.h"
#import "GMProfile.h"
#import "GMTouchEngine.h"
#import "GMTouchRepair.h"
#import <math.h>
#import <objc/runtime.h>
#import <stdlib.h>

static NSArray<NSString *> *GMMarkersForButton(NSString *key) {
    static NSDictionary *groups; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *all=[NSMutableDictionary new];
        for (NSString *k in GMKeys()) {
            NSMutableArray *names=[NSMutableArray arrayWithObject:k];
            if([GMFaceKeys() containsObject:k]) for(NSUInteger i=2;i<=GMMaxFacePoints;i++) [names addObject:[NSString stringWithFormat:@"%@%lu",k,(unsigned long)i]];
            all[k]=[names copy];
        }
        groups=[all copy];
    });
    return groups[key]?:@[];
}
static UIColor *GMAccent(void) { return [UIColor colorWithRed:0.25 green:0.86 blue:0.65 alpha:1]; }
static NSString *GMOrientation(UIWindow *w) { return w.bounds.size.width>=w.bounds.size.height?@"landscape":@"portrait"; }
// UIInterfaceOrientation uses the opposite landscape naming to UIDeviceOrientation.
static NSString *GMLandscapeSide(UIWindow *w) {
    if (!w || ![GMOrientation(w) isEqual:@"landscape"]) return @"off";
    UIInterfaceOrientation o=w.windowScene.interfaceOrientation;
    if (!UIInterfaceOrientationIsLandscape(o)) o=UIApplication.sharedApplication.statusBarOrientation;
    if (o==UIInterfaceOrientationLandscapeLeft) return @"left";
    if (o==UIInterfaceOrientationLandscapeRight) return @"right";
    UIDeviceOrientation d=UIDevice.currentDevice.orientation;
    if (d==UIDeviceOrientationLandscapeLeft) return @"right";
    if (d==UIDeviceOrientationLandscapeRight) return @"left";
    return @"unknown";
}
static GMTouchSide GMTouchSideForName(NSString *name) {
    if ([name isEqual:@"left"]) return GM_TOUCH_LEFT;
    if ([name isEqual:@"right"]) return GM_TOUCH_RIGHT;
    if ([name isEqual:@"unknown"]) return GM_TOUCH_UNKNOWN;
    return GM_TOUCH_OFF;
}
static CGPoint GMClampPoint(CGPoint p, CGRect bounds) { return CGPointMake(gm_clamp(p.x,CGRectGetMinX(bounds)+2,CGRectGetMaxX(bounds)-2),gm_clamp(p.y,CGRectGetMinY(bounds)+2,CGRectGetMaxY(bounds)-2)); }
static NSValue *GMGuestViewport(UIWindow *w) {
    id value=w?objc_getAssociatedObject(w,(const void *)sel_registerName("legacyhle.mapper.viewport.v1")):nil;
    return [value isKindOfClass:NSValue.class]?value:nil;
}
static CGRect GMGameBounds(UIWindow *w) {
    CGRect b=w.bounds; NSValue *value=GMGuestViewport(w);
    if(!value)return b;
    CGRect n=value.CGRectValue;
    GMRect r=gm_viewport_rect((GMRect){CGRectGetMinX(b),CGRectGetMinY(b),CGRectGetMaxX(b),CGRectGetMaxY(b)},
        (GMRect){CGRectGetMinX(n),CGRectGetMinY(n),CGRectGetMaxX(n),CGRectGetMaxY(n)});
    return CGRectMake(r.minX,r.minY,r.maxX-r.minX,r.maxY-r.minY);
}
static NSString *GMProfileIdentifier(UIWindow *w) {
    NSString *host=NSBundle.mainBundle.bundleIdentifier?:@"guest";
    const char *idstr=GMGuestViewport(w)?getenv("LEGACYHLE_GUEST_ID"):NULL;
    NSString *guest=idstr?[NSString stringWithUTF8String:idstr]:nil;
    return guest.length?[host stringByAppendingFormat:@".guest.%@",guest]:host;
}
static NSString *GMProfilePath(NSString *identifier) {
    NSString *doc=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    if (!doc.length) return nil;
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"];
    identifier=[[identifier componentsSeparatedByCharactersInSet:allowed.invertedSet] componentsJoinedByString:@"_"];
    NSString *dir=[doc stringByAppendingPathComponent:@"GamepadMapper"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:[identifier stringByAppendingPathExtension:@"json"]];
}

@class GMMapper;
@interface GMProbeView : UIView
@property(nonatomic,weak) GMMapper *mapper;
@property(nonatomic,strong) UILabel *label;
@property(nonatomic,strong) UIView *dot;
@property(nonatomic,copy) NSString *name;
@property(nonatomic) NSUInteger starts;
@property(nonatomic) NSUInteger moves;
@property(nonatomic) NSUInteger ends;
@property(nonatomic) NSUInteger cancels;
- (void)reset;
@end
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
@property(nonatomic,strong) UIButton *touchRepairButton;
@property(nonatomic,strong) UILabel *selectionLabel;
@property(nonatomic,strong) UIButton *selectedEnable;
@property(nonatomic,strong) UIButton *selectedMode;
@property(nonatomic,strong) UIButton *selectedDelete;
@property(nonatomic,strong) UIButton *pageButton;
@property(nonatomic,strong) NSArray<UIButton *> *stickButtons;
@property(nonatomic,strong) UILabel *stickLive;
@property(nonatomic,strong) UILabel *stickHelp;
@property(nonatomic,strong) UIView *rangePreview;
@property(nonatomic,strong) NSMutableDictionary<NSString *,UISlider *> *advancedSliders;
@property(nonatomic,strong) NSMutableDictionary<NSString *,UILabel *> *advancedLabels;
@property(nonatomic) NSUInteger settingsPage;
@property(nonatomic,strong) NSMutableDictionary<NSString *,GMMarker *> *markers;
@property(nonatomic,strong) UIButton *testTarget;
@property(nonatomic,strong) GMProbeView *testLS;
@property(nonatomic,strong) GMProbeView *testRS;
@property(nonatomic,strong) UILabel *testResult;
@property(nonatomic,strong) UIButton *exitTest;
@property(nonatomic) BOOL editing;
@property(nonatomic) BOOL testing;
@property(nonatomic) BOOL panelCollapsed;
- (void)refresh;
- (void)syncMarkers;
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

@interface GMMapper : NSObject <UIDocumentPickerDelegate,UIAdaptivePresentationControllerDelegate>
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
@property(nonatomic,copy) NSString *profileIdentifier;
@property(nonatomic) CGRect lastGameRect;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *down;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *tapDeadlines;
@property(nonatomic,copy) NSString *selectedKey;
@property(nonatomic,strong) UIDocumentPickerViewController *filePicker;
@property(nonatomic) BOOL pickerExporting;
@property(nonatomic) CFTimeInterval pickerStarted;
@property(nonatomic) BOOL waitNeutral;
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL touchRepairActive;
@property(nonatomic) BOOL touchRepairUnavailable;
@property(nonatomic,copy) NSString *lastLandscapeSide;
@property(nonatomic) NSUInteger testHits;
@property(nonatomic) NSUInteger testFrames;
@property(nonatomic) BOOL testPressed;
@property(nonatomic) BOOL inTestDispatch;
@property(nonatomic) CGPoint rightPoint;
@property(nonatomic) GMStickFilter leftFilter;
@property(nonatomic) GMStickFilter rightFilter;
@property(nonatomic) CFTimeInterval rightLastMove;
@property(nonatomic) unsigned long long inputFrame;
@property(nonatomic) unsigned long long inputEpoch;
@property(nonatomic) unsigned long long leftBeganFrame;
@property(nonatomic) unsigned long long rightBeganFrame;
@property(nonatomic) BOOL rightPacePending;
@property(nonatomic) GMPoint rawLeft;
@property(nonatomic) GMPoint rawRight;
@property(nonatomic) GMStickSample liveLeft;
@property(nonatomic) GMStickSample liveRight;
@property(nonatomic) CFTimeInterval lastLive;
@property(nonatomic) CFTimeInterval calibrationStart;
@property(nonatomic) NSUInteger calibrationCount;
@property(nonatomic) GMPoint calibrationLSum;
@property(nonatomic) GMPoint calibrationRSum;
@property(nonatomic) GMPoint calibrationLFirst;
@property(nonatomic) GMPoint calibrationRFirst;
@property(nonatomic) BOOL calibrationInvalid;
@property(nonatomic) NSUInteger staleContacts;
@property(nonatomic) NSUInteger rightBeginMisses;
@property(nonatomic) NSUInteger rightPacedRollovers;
@property(nonatomic) CFTimeInterval controllerCheck;
@property(nonatomic,strong) NSTimer *saveTimer;
@property(nonatomic) NSUInteger rightRollovers;
@property(nonatomic) CFTimeInterval leftLastMove;
@property(nonatomic) NSUInteger leftStarts;
@property(nonatomic) NSUInteger leftEnds;
@property(nonatomic) NSUInteger leftKeepalives;
@property(nonatomic) NSUInteger leftBeginMisses;
@property(nonatomic) CFTimeInterval lastTick;
@property(nonatomic) CFTimeInterval lastStatus;
@property(nonatomic) CGSize lastSize;
@property(nonatomic,copy) NSString *note;
- (void)install;
- (void)loadProfilesFor:(UIWindow *)w;
- (void)save;
- (void)toggleEditor;
- (void)toggleEnabled;
- (void)startTest;
- (void)stopTest;
- (void)recordHit;
- (void)writeDiagnostic;
- (void)resetProfile;
- (void)flipRightMode;
- (void)toggleTouchRepair;
- (void)syncTouchRepair;
- (BOOL)touchRepairSelected;
- (void)disableTouchRepair;
- (CGPoint)pointFor:(NSString *)key;
- (CGPoint)markerPointFor:(NSString *)key;
- (void)ensureTop;
- (void)repairTopFor:(UIWindow *)game;
- (void)attachTo:(UIWindow *)w;
- (void)detachOverlay;
- (UIWindow *)findWindow;
- (void)marker:(NSString *)key moved:(CGPoint)p;
- (void)toggleBinding:(NSString *)key;
- (void)selectMarker:(NSString *)key;
- (void)addFacePoint:(NSString *)face;
- (void)deleteSelected;
- (void)toggleSelectedMode;
- (void)toggleSelectedEnabled;
- (void)moveBubble:(CGPoint)p save:(BOOL)save;
- (void)exportProfile;
- (void)importProfileFile;
- (void)importClipboard;
- (void)advancedChanged:(NSString *)key value:(double)value;
- (void)stickAction:(NSUInteger)index right:(BOOL)right;
- (void)requestCalibration;
- (void)updateCalibration:(CFTimeInterval)now;
- (void)saveSoon;
- (void)clearInputs;
- (BOOL)bindingOn:(NSString *)key;
- (void)refreshLive;
- (NSString *)statusText;
@end

static UIButton *GMButton(NSString *title,id target,SEL action) {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; b.titleLabel.adjustsFontSizeToFitWidth=YES; b.titleLabel.minimumScaleFactor=.7;
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; b.backgroundColor=[UIColor colorWithWhite:.25 alpha:.95];
    b.layer.cornerRadius=9; [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
static NSArray<NSString *> *GMLeftOptions(void) { return @[@"deadzone",@"sensitivity",@"radius",@"leftPower",@"leftMin",@"outer",@"smoothing"]; }
static NSArray<NSString *> *GMRightOptions(void) { return @[@"rightDeadzone",@"rightSensitivity",@"rightRadius",@"rightPower",@"rightVertical",@"rightOuter",@"rightSmoothing",@"cameraRange"]; }
static NSArray<NSString *> *GMExtraRightOptions(void) { return @[@"rightDeadzone",@"rightSensitivity",@"rightRadius",@"rightPower",@"rightVertical",@"rightOuter",@"rightSmoothing",@"rightMin"]; }
static NSDictionary *GMOptionRanges(void) { return @{
    @"deadzone":@[@.03,@.5],@"sensitivity":@[@.3,@2.5],@"radius":@[@.04,@.25],@"leftPower":@[@.5,@3],@"leftMin":@[@0,@.5],
    @"outer":@[@.8,@1],@"smoothing":@[@0,@45],@"rightDeadzone":@[@.03,@.5],@"rightSensitivity":@[@.3,@2.5],@"rightRadius":@[@.04,@.25],
    @"rightPower":@[@.5,@3],@"rightVertical":@[@.4,@2],@"rightOuter":@[@.8,@1],@"rightSmoothing":@[@0,@45],@"cameraRange":@[@.15,@.90],
    @"rightMin":@[@0,@.5]}; }
static UILabel *GMLabel(CGFloat size) { UILabel *l=[UILabel new]; l.font=[UIFont systemFontOfSize:size weight:UIFontWeightMedium]; l.textColor=UIColor.whiteColor; return l; }
@implementation GMProbeView
- (instancetype)initWithFrame:(CGRect)r {
    if(!(self=[super initWithFrame:r])) return nil;
    self.backgroundColor=[UIColor colorWithWhite:.15 alpha:1]; self.layer.cornerRadius=12; self.layer.borderWidth=1; self.layer.borderColor=GMAccent().CGColor;
    self.multipleTouchEnabled=YES;
    _label=GMLabel(10); _label.numberOfLines=2; _label.textAlignment=NSTextAlignmentCenter; _label.userInteractionEnabled=NO; [self addSubview:_label];
    _dot=[UIView new]; _dot.userInteractionEnabled=NO; _dot.backgroundColor=GMAccent(); _dot.layer.cornerRadius=6; _dot.hidden=YES; [self addSubview:_dot];
    return self;
}
- (void)layoutSubviews { [super layoutSubviews]; _label.frame=CGRectMake(2,2,self.bounds.size.width-4,30); }
- (void)updateLabel { self.label.text=[NSString stringWithFormat:@"%@  按下:%lu  移动:%lu\n结束:%lu  取消:%lu",self.name?:@"",(unsigned long)self.starts,(unsigned long)self.moves,(unsigned long)self.ends,(unsigned long)self.cancels]; }
- (void)reset { self.starts=self.moves=self.ends=self.cancels=0; self.dot.hidden=YES; [self updateLabel]; }
- (void)show:(NSSet<UITouch *> *)touches { CGPoint p=[touches.anyObject locationInView:self]; self.dot.frame=CGRectMake(p.x-6,p.y-6,12,12); self.dot.hidden=NO; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if(self.mapper.inTestDispatch) { self.starts+=touches.count; [self show:touches]; [self updateLabel]; } }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if(self.mapper.inTestDispatch) { self.moves+=touches.count; [self show:touches]; [self updateLabel]; } }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if(self.mapper.inTestDispatch) { self.ends+=touches.count; self.dot.hidden=YES; [self updateLabel]; } }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if(self.mapper.inTestDispatch) { self.cancels+=touches.count; self.dot.hidden=YES; [self updateLabel]; } }
@end

@implementation GMOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.backgroundColor=UIColor.clearColor; self.multipleTouchEnabled=YES;
    _markers=[NSMutableDictionary new];
    _bubble=GMButton(@"GM",self,@selector(onBubble)); _bubble.backgroundColor=[UIColor colorWithRed:.10 green:.16 blue:.21 alpha:.82]; _bubble.layer.borderWidth=1.0; _bubble.layer.borderColor=GMAccent().CGColor;
    [self addSubview:_bubble];
    UIPanGestureRecognizer *bubblePan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onBubblePan:)];
    bubblePan.cancelsTouchesInView=YES; [_bubble addGestureRecognizer:bubblePan];
    _panel=[UIView new]; _panel.backgroundColor=[UIColor colorWithRed:.07 green:.11 blue:.15 alpha:.94]; _panel.layer.cornerRadius=14; _panel.hidden=YES; [self addSubview:_panel];
    _status=GMLabel(11); _status.numberOfLines=2; [_panel addSubview:_status];
    _enableButton=GMButton(@"启用",self,@selector(onEnable)); [_panel addSubview:_enableButton];
    _testButton=GMButton(@"多点自检",self,@selector(onTest)); [_panel addSubview:_testButton];
    _rightModeButton=GMButton(@"右摇杆",self,@selector(onRight)); [_panel addSubview:_rightModeButton];
    _touchRepairButton=GMButton(@"触摸修复",self,@selector(onTouchRepair)); _touchRepairButton.titleLabel.minimumScaleFactor=.60; [_panel addSubview:_touchRepairButton];
    UIButton *reset=GMButton(@"重置",self,@selector(onReset)); reset.tag=101; [_panel addSubview:reset];
    UIButton *close=GMButton(@"保存关闭",self,@selector(onClose)); close.tag=102; [_panel addSubview:close];
    UIButton *collapse=GMButton(@"收起",self,@selector(onCollapse)); collapse.tag=103; [_panel addSubview:collapse];
    _pageButton=GMButton(@"左摇杆",self,@selector(onSettingsPage)); [_panel addSubview:_pageButton];
    _advancedSliders=[NSMutableDictionary new]; _advancedLabels=[NSMutableDictionary new];
    NSDictionary *ranges=GMOptionRanges();
    for (NSString *key in ranges) {
        UILabel *label=GMLabel(10); label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.72; [_panel addSubview:label]; _advancedLabels[key]=label;
        UISlider *slider=[UISlider new]; slider.minimumValue=[ranges[key][0] floatValue]; slider.maximumValue=[ranges[key][1] floatValue];
        slider.minimumTrackTintColor=GMAccent(); [slider addTarget:self action:@selector(onAdvancedSlider:) forControlEvents:UIControlEventValueChanged];
        [_panel addSubview:slider]; _advancedSliders[key]=slider;
    }
    NSMutableArray *actions=[NSMutableArray new];
    for (NSUInteger i=0;i<8;i++) { UIButton *b=GMButton(@"",self,@selector(onStickAction:)); b.tag=301+i; [_panel addSubview:b]; [actions addObject:b]; }
    _stickButtons=actions; _stickLive=GMLabel(10); _stickLive.adjustsFontSizeToFitWidth=YES; _stickLive.minimumScaleFactor=.7; [_panel addSubview:_stickLive];
    _stickHelp=GMLabel(10); _stickHelp.adjustsFontSizeToFitWidth=YES; _stickHelp.minimumScaleFactor=.7; [_panel addSubview:_stickHelp];
    _rangePreview=[UIView new]; _rangePreview.userInteractionEnabled=NO; _rangePreview.layer.borderWidth=1.5; _rangePreview.layer.borderColor=GMAccent().CGColor;
    _rangePreview.backgroundColor=[GMAccent() colorWithAlphaComponent:.05]; _rangePreview.hidden=YES; [self insertSubview:_rangePreview belowSubview:_panel];
    for (NSUInteger i=0;i<GMFaceKeys().count;i++) {
        UIButton *button=GMButton([@"+" stringByAppendingString:GMFaceKeys()[i]],self,@selector(onAddFace:)); button.tag=(NSInteger)(201+i); [_panel addSubview:button];
    }
    _selectionLabel=GMLabel(11); [_panel addSubview:_selectionLabel];
    _selectedEnable=GMButton(@"启/禁",self,@selector(onSelectedEnable)); [_panel addSubview:_selectedEnable];
    _selectedMode=GMButton(@"点按",self,@selector(onSelectedMode)); _selectedMode.titleLabel.minimumScaleFactor=.5; [_panel addSubview:_selectedMode];
    _selectedDelete=GMButton(@"删除",self,@selector(onSelectedDelete)); [_panel addSubview:_selectedDelete];
    UIButton *export=GMButton(@"导出方案",self,@selector(onExport)); export.tag=211; [_panel addSubview:export];
    UIButton *import=GMButton(@"文件导入",self,@selector(onImport)); import.tag=212; [_panel addSubview:import];
    UIButton *paste=GMButton(@"粘贴导入",self,@selector(onPaste)); paste.tag=213; [_panel addSubview:paste];
    _testLS=[GMProbeView new]; _testLS.name=@"LS"; _testLS.hidden=YES; [self addSubview:_testLS];
    _testRS=[GMProbeView new]; _testRS.name=@"RS"; _testRS.hidden=YES; [self addSubview:_testRS];
    _testTarget=GMButton(@"按手柄 A 点击这里",self,@selector(onHit)); _testTarget.hidden=YES; _testTarget.backgroundColor=[UIColor colorWithRed:.04 green:.42 blue:.32 alpha:1]; [self addSubview:_testTarget];
    _testResult=GMLabel(15); _testResult.numberOfLines=0; _testResult.textAlignment=NSTextAlignmentCenter; _testResult.hidden=YES; [self addSubview:_testResult];
    _exitTest=GMButton(@"结束自检",self,@selector(onExitTest)); _exitTest.hidden=YES; [self addSubview:_exitTest];
    return self;
}
- (void)syncMarkers {
    NSDictionary *bindings=self.mapper.profile[@"bindings"];
    for (NSString *key in [self.markers.allKeys copy]) if (!bindings[key]) { [self.markers[key] removeFromSuperview]; [self.markers removeObjectForKey:key]; }
    for (NSString *k in bindings) {
        if (self.markers[k]) continue;
        GMMarker *m=[GMMarker new]; m.keyName=k; m.text=k; m.textColor=UIColor.whiteColor; m.textAlignment=NSTextAlignmentCenter; m.font=[UIFont boldSystemFontOfSize:12]; m.userInteractionEnabled=YES; m.layer.borderWidth=2;
        UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)]; [m addGestureRecognizer:pan];
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onMarkerTap:)]; [tap requireGestureRecognizerToFail:pan]; [m addGestureRecognizer:tap];
        m.hidden=YES; self.markers[k]=m; [self insertSubview:m belowSubview:self.panel];
    }
}
- (void)onBubblePan:(UIPanGestureRecognizer *)pan {
    if (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged || pan.state==UIGestureRecognizerStateEnded) {
        [self.mapper moveBubble:[pan locationInView:self] save:pan.state==UIGestureRecognizerStateEnded];
    }
}
- (void)onAddFace:(UIButton *)sender { NSInteger i=sender.tag-201; if (i>=0 && i<(NSInteger)GMFaceKeys().count) [self.mapper addFacePoint:GMFaceKeys()[(NSUInteger)i]]; }
- (void)onSelectedEnable { [self.mapper toggleSelectedEnabled]; }
- (void)onSelectedMode { [self.mapper toggleSelectedMode]; }
- (void)onSelectedDelete { [self.mapper deleteSelected]; }
- (void)onExport { [self.mapper exportProfile]; }
- (void)onImport { [self.mapper importProfileFile]; }
- (void)onPaste { [self.mapper importClipboard]; }
- (void)onSettingsPage { self.settingsPage=(self.settingsPage+1)%3; [self refresh]; }
- (void)onAdvancedSlider:(UISlider *)sender {
    for (NSString *key in self.advancedSliders) if (self.advancedSliders[key]==sender) {
        [self.mapper advancedChanged:key value:sender.value]; break;
    }
}
- (void)onStickAction:(UIButton *)sender { [self.mapper stickAction:sender.tag-301 right:self.settingsPage==2]; }
- (void)onBubble { if (self.editing) { self.panelCollapsed=NO; [self refresh]; } else [self.mapper toggleEditor]; }
- (void)onClose { [self.mapper toggleEditor]; }
- (void)onCollapse { self.panelCollapsed=YES; [self refresh]; }
- (void)onEnable { [self.mapper toggleEnabled]; }
- (void)onTest { [self.mapper startTest]; }
- (void)onRight { [self.mapper flipRightMode]; }
- (void)onTouchRepair { [self.mapper toggleTouchRepair]; }
- (void)onReset { [self.mapper resetProfile]; }
- (void)onExitTest { [self.mapper stopTest]; }
- (void)onHit { [self.mapper recordHit]; }
- (void)onPan:(UIPanGestureRecognizer *)pan { GMMarker *m=(GMMarker *)pan.view; if (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged || pan.state==UIGestureRecognizerStateEnded) { [self.mapper marker:m.keyName moved:[pan locationInView:self]]; if (pan.state==UIGestureRecognizerStateEnded) [self.mapper save]; } }
- (void)onMarkerTap:(UITapGestureRecognizer *)tap { [self.mapper selectMarker:((GMMarker *)tap.view).keyName]; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event { if (self.hidden || self.alpha<.01 || !self.userInteractionEnabled) return nil; UIView *hit=[super hitTest:p withEvent:event]; return (!self.editing && !self.testing && hit==self)?nil:hit; }
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width,h=self.bounds.size.height; UIEdgeInsets safe=self.safeAreaInsets;
    CGFloat bx=gm_clamp(w*[self.mapper.profile[@"bubbleX"] doubleValue],safe.left+23,MAX(safe.left+23,w-safe.right-23));
    CGFloat by=gm_clamp(h*[self.mapper.profile[@"bubbleY"] doubleValue],safe.top+18,MAX(safe.top+18,h-safe.bottom-18));
    _bubble.frame=CGRectMake(bx-21,by-16,42,32);
    CGFloat panelW=MAX(220,MIN(w-safe.left-safe.right-12,470));
    _panel.frame=CGRectMake(MAX(safe.left+4,(w-panelW)/2),safe.top+4,panelW,self.settingsPage==0?167:240);
    _status.frame=CGRectMake(8,3,panelW-140,30);
    _pageButton.frame=CGRectMake(panelW-132,4,78,26);
    [_panel viewWithTag:103].frame=CGRectMake(panelW-50,4,44,26);
    NSArray *buttons=@[_enableButton,_testButton,_rightModeButton,_touchRepairButton,[_panel viewWithTag:101],[_panel viewWithTag:102]];
    CGFloat bw=(panelW-32)/6;
    for (NSUInteger i=0;i<buttons.count;i++) ((UIView *)buttons[i]).frame=CGRectMake(6+i*(bw+4),34,bw,30);
    CGFloat cw=(panelW-28)/4;
    CGFloat aw=(panelW-24)/4;
    for (NSUInteger i=0;i<4;i++) [_panel viewWithTag:201+i].frame=CGRectMake(6+i*(aw+4),72,aw,25);
    _selectionLabel.frame=CGRectMake(6,101,panelW*.32,25);
    CGFloat sw=(panelW*.68-21)/3;
    NSArray *selection=@[_selectedEnable,_selectedMode,_selectedDelete];
    for (NSUInteger i=0;i<3;i++) ((UIView *)selection[i]).frame=CGRectMake(panelW*.32+6+i*(sw+4),101,sw,25);
    CGFloat fw=(panelW-20)/3;
    for (NSUInteger i=0;i<3;i++) [_panel viewWithTag:211+i].frame=CGRectMake(6+i*(fw+4),132,fw,25);
    NSArray *options=self.settingsPage==1?GMLeftOptions():([self.mapper.profile[@"swipeRight"] boolValue]?GMRightOptions():GMExtraRightOptions());
    for (NSUInteger i=0;i<options.count;i++) {
        NSString *key=options[i]; CGFloat xx=8+(i%4)*(cw+4), yy=70+(i/4)*48;
        self.advancedLabels[key].frame=CGRectMake(xx,yy,cw,15);
        self.advancedSliders[key].frame=CGRectMake(xx,yy+15,cw,29);
    }
    CGFloat actionW=(panelW-30)/4;
    for (NSUInteger i=0;i<self.stickButtons.count;i++) self.stickButtons[i].frame=CGRectMake(6+(i%4)*(actionW+6),164+(i/4)*25,actionW,23);
    _stickLive.frame=CGRectMake(8,215,panelW-16,12);
    _stickHelp.frame=CGRectMake(8,227,panelW-16,12);
    NSString *stick=self.settingsPage==1?@"LS":@"RS"; CGPoint cp=[self.mapper markerPointFor:stick];
    CGRect gb=GMGameBounds(self.mapper.window); CGFloat shortSide=MIN(gb.size.width,gb.size.height);
    if (self.settingsPage==2 && [self.mapper.profile[@"swipeRight"] boolValue]) {
        CGPoint gp=[self.mapper pointFor:stick]; double range=shortSide*[self.mapper.profile[@"cameraRange"] doubleValue];
        GMRect lim=gm_camera_bounds((GMPoint){gp.x,gp.y},(GMRect){CGRectGetMinX(gb)+2,CGRectGetMinY(gb)+2,CGRectGetMaxX(gb)-2,CGRectGetMaxY(gb)-2},range);
        CGRect r=CGRectMake(lim.minX,lim.minY,lim.maxX-lim.minX,lim.maxY-lim.minY);
        CGRect wr=[self.mapper.window convertRect:r toWindow:self.mapper.overlayWindow];
        _rangePreview.frame=[self.mapper.overlayWindow convertRect:wr toView:self]; _rangePreview.layer.cornerRadius=8;
    } else {
        CGFloat rad=shortSide*[self.mapper.profile[self.settingsPage==1?@"radius":@"rightRadius"] doubleValue];
        _rangePreview.frame=CGRectMake(cp.x-rad,cp.y-rad,rad*2,rad*2); _rangePreview.layer.cornerRadius=rad;
    }
    for (NSString *k in _markers) { GMMarker *m=_markers[k]; CGFloat size=([k isEqual:@"LS"]||[k isEqual:@"RS"])?54:42; m.bounds=CGRectMake(0,0,size,size); m.center=[self.mapper markerPointFor:k]; m.layer.cornerRadius=size/2; }
    _testResult.frame=CGRectMake(safe.left+12,safe.top+4,w-safe.left-safe.right-24,64);
    CGFloat freeW=w-safe.left-safe.right;
    CGFloat targetW=MIN(freeW*.29,180), padW=MIN(freeW*.31,210), padH=MIN(MAX(h-safe.top-safe.bottom-125,70),160);
    CGFloat midY=(safe.top+h-safe.bottom)/2;
    _testTarget.frame=CGRectMake((w-targetW)/2,midY-27,targetW,54);
    _testLS.frame=CGRectMake(safe.left+5,midY-padH/2,padW,padH);
    _testRS.frame=CGRectMake(w-safe.right-padW-5,midY-padH/2,padW,padH);
    _exitTest.frame=CGRectMake((w-120)/2,MAX(safe.top+126,h-safe.bottom-60),120,40);
}
- (void)refresh {
    [self syncMarkers];
    self.backgroundColor=self.testing?[UIColor colorWithRed:.05 green:.08 blue:.12 alpha:.94]:(self.editing?[UIColor colorWithWhite:0 alpha:.17]:UIColor.clearColor);
    self.panel.hidden=!self.editing||self.panelCollapsed; self.bubble.hidden=self.testing||(self.editing&&!self.panelCollapsed);
    [self.bubble setTitle:self.editing?@"面板":@"GM" forState:UIControlStateNormal];
    if (!self.bubble.hidden) [self bringSubviewToFront:self.bubble];
    self.testTarget.hidden=!self.testing; self.testLS.hidden=!self.testing; self.testRS.hidden=!self.testing; self.testResult.hidden=!self.testing; self.exitTest.hidden=!self.testing;
    [self.enableButton setTitle:self.mapper.enabled?@"已启用":@"启用" forState:UIControlStateNormal];
    self.enableButton.backgroundColor=self.mapper.enabled?[UIColor colorWithRed:.05 green:.40 blue:.29 alpha:1]:[UIColor colorWithWhite:.25 alpha:1];
    [self.rightModeButton setTitle:[self.mapper.profile[@"swipeRight"] boolValue]?@"RS:滑动":@"RS:摇杆" forState:UIControlStateNormal];
    BOOL fixSelected=[self.mapper touchRepairSelected];
    self.touchRepairButton.enabled=[self.mapper.orientation isEqual:@"landscape"];
    NSString *fixTitle=fixSelected?@"修复:开":@"触摸修复";
    if (!fixSelected && ![self.mapper.profile[@"touchFixSide"] isEqual:@"off"]) fixTitle=@"修复:另一侧";
    [self.touchRepairButton setTitle:fixTitle forState:UIControlStateNormal];
    self.touchRepairButton.backgroundColor=fixSelected?[UIColor colorWithRed:.05 green:.40 blue:.29 alpha:1]:[UIColor colorWithWhite:.25 alpha:1];
    self.status.text=[self.mapper statusText];
    NSString *selected=self.mapper.selectedKey;
    NSDictionary *binding=selected?self.mapper.profile[@"bindings"][selected]:nil;
    _selectionLabel.text=selected?[NSString stringWithFormat:@"已选 %@",selected]:@"点击选择标记";
    _selectedEnable.enabled=binding!=nil; [_selectedEnable setTitle:[binding[@"on"] boolValue]?@"停用":@"启用" forState:UIControlStateNormal];
    _selectedMode.enabled=binding!=nil && !GMStickKey(selected); [_selectedMode setTitle:[binding[@"mode"] isEqual:@"hold"]?@"按住":([binding[@"mode"] isEqual:@"fast"]?@"极速点按":@"点按") forState:UIControlStateNormal];
    _selectedDelete.enabled=binding!=nil && ![GMKeys() containsObject:selected];
    BOOL base=self.settingsPage==0, left=self.settingsPage==1;
    [self.pageButton setTitle:base?@"左摇杆":(left?@"右摇杆":@"按键设置") forState:UIControlStateNormal];
    for (UIView *v in @[_selectionLabel,_selectedEnable,_selectedMode,_selectedDelete]) v.hidden=!base;
    for (NSUInteger i=0;i<4;i++) [_panel viewWithTag:201+i].hidden=!base;
    for (NSUInteger i=0;i<3;i++) [_panel viewWithTag:211+i].hidden=!base;
    BOOL swipe=[self.mapper.profile[@"swipeRight"] boolValue];
    NSArray *options=left?GMLeftOptions():(swipe?GMRightOptions():GMExtraRightOptions());
    NSDictionary *names=@{@"deadzone":@"死区",@"sensitivity":@"灵敏度",@"radius":@"半径",@"leftPower":@"曲线",@"leftMin":@"起步幅度",@"outer":@"外圈",@"smoothing":@"平滑",
        @"rightDeadzone":@"死区",@"rightSensitivity":@"灵敏度",@"rightRadius":swipe?@"滑速":@"半径",@"rightPower":@"曲线",@"rightVertical":@"垂直",@"rightOuter":@"外圈",@"rightSmoothing":@"平滑",@"cameraRange":@"滑区",@"rightMin":@"起步幅度"};
    for (NSString *key in self.advancedSliders) {
        BOOL show=!base && [options containsObject:key]; double value=[self.mapper.profile[key] doubleValue];
        self.advancedSliders[key].hidden=!show; self.advancedSliders[key].value=value;
        UILabel *label=self.advancedLabels[key]; label.hidden=!show;
        BOOL percent=[@[@"deadzone",@"radius",@"leftMin",@"outer",@"rightDeadzone",@"rightRadius",@"rightOuter",@"cameraRange",@"rightMin"] containsObject:key];
        BOOL ms=[@[@"smoothing",@"rightSmoothing"] containsObject:key];
        label.text=[NSString stringWithFormat:@"%@ %@",names[key],percent?[NSString stringWithFormat:@"%.0f%%",value*100]:(ms?[NSString stringWithFormat:@"%.0fms",value]:[NSString stringWithFormat:@"%.2f",value])];
    }
    NSDictionary *p=self.mapper.profile;
    NSString *prefix=left?@"left":@"right";
    BOOL ix=[p[[prefix stringByAppendingString:@"InvertX"]] boolValue],iy=[p[[prefix stringByAppendingString:@"InvertY"]] boolValue];
    BOOL warm=[p[[prefix stringByAppendingString:@"Warm"]] boolValue];
    NSArray *titles=@[ix?@"水平:反向":@"水平:正常",iy?@"垂直:反向":@"垂直:正常",warm?@"起步:兼容":@"起步:即时",
        left||!swipe?@"恢复推荐":([p[@"rightLong"] boolValue]?@"滑动:长程":@"滑动:中心"),
        left||!swipe?@"归中校准":([p[@"rightPaced"] boolValue]?@"续滑:分帧":@"续滑:即时"),
        left||!swipe?@"清除校准":@"归中校准",@"恢复推荐",@"清除校准"];
    for(NSUInteger i=0;i<self.stickButtons.count;i++) {
        UIButton *b=self.stickButtons[i]; b.hidden=base||((left||!swipe)&&i>=6); [b setTitle:titles[i] forState:UIControlStateNormal];
    }
    _rangePreview.hidden=!self.editing||base; _stickLive.hidden=base; _stickHelp.hidden=base;
    _stickHelp.text=left?@"兼容起步先按中心再移动；绿色圈为摇杆范围":(swipe?@"绿色区域请避开按钮；长程需确认区域内均可滑动":@"用于游戏自带右侧虚拟摇杆；绿色圈为范围");
    [self.mapper refreshLive];
    for (NSString *k in self.markers) { UILabel *m=self.markers[k]; BOOL on=[self.mapper.profile[@"bindings"][k][@"on"] boolValue]; m.hidden=!self.editing; m.backgroundColor=on?[UIColor colorWithRed:.04 green:.42 blue:.30 alpha:.85]:[UIColor colorWithWhite:.16 alpha:.72]; m.layer.borderColor=([k isEqualToString:self.mapper.selectedKey]?UIColor.yellowColor:(on?GMAccent():[UIColor colorWithWhite:.7 alpha:.6])).CGColor; m.layer.borderWidth=[k isEqualToString:self.mapper.selectedKey]?3:2; }
    self.testResult.text=[NSString stringWithFormat:@"多点触摸自检 · 同时操作 LS / RS / A\nA 实际点击：%lu · 事件帧：%lu\n%@",(unsigned long)self.mapper.testHits,(unsigned long)(self.mapper.touch.sentFrames-self.mapper.testFrames),[self.mapper statusText]];
    if (!CGRectEqualToRect(self.bounds,CGRectZero)) [self setNeedsLayout];
}
@end

@implementation GMMapper
- (void)loadProfilesFor:(UIWindow *)w {
    self.profileIdentifier=GMProfileIdentifier(w); self.profilePath=GMProfilePath(self.profileIdentifier); self.profiles=[NSMutableDictionary new];
    NSData *data=self.profilePath?[NSData dataWithContentsOfFile:self.profilePath]:nil;
    id stored=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    if ([stored isKindOfClass:NSDictionary.class]) for (NSString *k in @[@"portrait",@"landscape"]) if (stored[k]) self.profiles[k]=GMParseProfile(stored[k]);
}
- (void)install {
    self.touch=[GMTouchEngine new]; self.down=[NSMutableDictionary new]; self.tapDeadlines=[NSMutableDictionary new]; self.waitNeutral=YES; self.note=@"拖动定位 · 点击选择 · +键增加";
    [self loadProfilesFor:nil];
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(onInactive:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onControllerChange:) name:GCControllerDidConnectNotification object:nil];
    [nc addObserver:self selector:@selector(onControllerChange:) name:GCControllerDidDisconnectNotification object:nil];
    self.active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    self.clock=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)]; NSInteger hz=MAX(60,UIScreen.mainScreen.maximumFramesPerSecond);
    if (@available(iOS 15.0,*)) self.clock.preferredFrameRateRange=CAFrameRateRangeMake(60,hz,hz);
    else self.clock.preferredFramesPerSecond=hz;
    [self.clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    self.clock.paused=!self.active;
    // Timer is independent of the input poll and also runs without a connected gamepad.
    self.topTimer=[NSTimer timerWithTimeInterval:3.0 target:self selector:@selector(onTopTimer:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:self.topTimer forMode:NSRunLoopCommonModes];
    if (self.active) [self ensureTop];
    NSLog(@"[GamepadMapper 1.3] loaded in %@",NSBundle.mainBundle.bundleIdentifier);
}
- (void)onControllerChange:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.controllerCheck=0;
        if([n.name isEqual:GCControllerDidDisconnectNotification] && n.object==self.controller) {
            [self clearInputs]; self.controller=nil; [self.overlay refresh];
        }
    });
}
- (void)onInactive:(NSNotification *)n { self.active=NO; self.calibrationStart=0; [self save]; self.clock.paused=YES; [self clearInputs]; [self disableTouchRepair]; self.overlayWindow.hidden=YES; }
- (void)onActive:(NSNotification *)n { self.active=YES; self.lastTick=0; self.clock.paused=NO; self.waitNeutral=YES; [self ensureTop]; }
- (void)onTopTimer:(NSTimer *)timer {
    // Recover if a guest app missed the foreground notification, but never raise while backgrounded.
    BOOL foreground=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    if (foreground && !self.active) { self.active=YES; self.lastTick=0; self.clock.paused=NO; self.waitNeutral=YES; }
    if (self.filePicker && !self.filePicker.presentingViewController && CACurrentMediaTime()-self.pickerStarted>2.0) {
        self.filePicker=nil; self.note=@"文件窗口已结束 · 可使用剪贴板导入"; [self clearInputs];
    }
    if (foreground && self.active) [self ensureTop];
}
- (void)clearInputs { self.inputEpoch++; self.calibrationStart=0; [self.touch cancelAll]; [self.down removeAllObjects]; [self.tapDeadlines removeAllObjects]; self.waitNeutral=YES; self.rightPoint=CGPointZero; self.leftLastMove=0; self.rightLastMove=0; self.leftFilter=(GMStickFilter){0}; self.rightFilter=(GMStickFilter){0}; self.rightPacePending=NO; self.leftBeganFrame=0; self.rightBeganFrame=0; self.testPressed=NO; }
- (BOOL)isGameWindow:(UIWindow *)w {
    if (!w || w==self.overlayWindow || [w isKindOfClass:GMOverlayWindow.class] || w.hidden || w.alpha<.01 || CGRectIsEmpty(w.bounds)) return NO;
    // Don't attach to system text/keyboard windows, which may become key temporarily.
    NSString *name=NSStringFromClass(w.class);
    if ([name containsString:@"Keyboard"] || [name containsString:@"TextEffects"] || [name containsString:@"InputSet"] || [name isEqual:@"LegacyHUD"]) return NO;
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
    [self disableTouchRepair];
    self.overlayWindow.hidden=YES;
    self.overlayWindow.mapperView=nil;
    self.overlayWindow.rootViewController=nil;
    self.overlayWindow=nil;
    [self.overlay removeFromSuperview]; self.overlay=nil;
}
- (void)attachTo:(UIWindow *)w {
    [self clearInputs]; [self save]; [self detachOverlay]; self.window=w; self.lastSize=w.bounds.size;
    if (![self.profileIdentifier isEqual:GMProfileIdentifier(w)]) [self loadProfilesFor:w];
    self.lastGameRect=GMGameBounds(w);
    self.selectedKey=nil; self.orientation=GMOrientation(w); self.profile=self.profiles[self.orientation] ?: GMDefaults(); self.profiles[self.orientation]=self.profile;
    self.enabled=[self.profile[@"enabled"] boolValue] && !self.touch.failure;
    // Keep UI in the same scene as the game, but in its own window.
    GMOverlayWindow *ow=w.windowScene ? [[GMOverlayWindow alloc] initWithWindowScene:w.windowScene] : [[GMOverlayWindow alloc] initWithFrame:w.frame];
    if (w.windowScene) ow.frame=w.windowScene.coordinateSpace.bounds;
    ow.backgroundColor=UIColor.clearColor; ow.opaque=NO; ow.userInteractionEnabled=YES;
    ow.windowLevel=UIWindowLevelAlert+1;
    self.overlayWindow=ow;
    self.overlay=[[GMOverlay alloc] initWithFrame:ow.bounds]; self.overlay.mapper=self; self.overlay.testLS.mapper=self; self.overlay.testRS.mapper=self;
    GMOverlayController *vc=[GMOverlayController new]; vc.view=self.overlay;
    ow.rootViewController=vc; ow.mapperView=self.overlay;
    // Do NOT call makeKeyAndVisible: that can steal the game's existing key window.
    ow.hidden=NO;
    [self syncTouchRepair]; [self.overlay refresh]; [self repairTopFor:w];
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
    if (repaired) { self.topRepairs++; NSLog(@"[GamepadMapper 1.3] restored overlay, level=%.1f, repairs=%lu",ow.windowLevel,(unsigned long)self.topRepairs); }
}
- (void)ensureTop {
    if (!self.active || self.filePicker) return;
    UIWindow *w=[self findWindow];
    if (!w) {
        if (self.overlayWindow) { [self clearInputs]; [self detachOverlay]; self.window=nil; }
        return;
    }
    if (w!=self.window || !self.overlayWindow || self.overlayWindow.windowScene!=w.windowScene || ![self.orientation isEqual:GMOrientation(w)] || ![self.profileIdentifier isEqual:GMProfileIdentifier(w)]) {
        [self attachTo:w]; return;
    }
    [self syncTouchRepair]; [self repairTopFor:w];
}
- (void)save {
    [self.saveTimer invalidate]; self.saveTimer=nil;
    if (!self.profilePath || !self.profile || !self.orientation) return;
    self.profiles[self.orientation]=self.profile;
    NSError *e=nil; NSData *data=[NSJSONSerialization dataWithJSONObject:self.profiles options:NSJSONWritingPrettyPrinted error:&e];
    if (!data || ![data writeToFile:self.profilePath options:NSDataWritingAtomic error:&e]) { self.note=@"配置保存失败"; NSLog(@"[GamepadMapper] save: %@",e); }
}
- (CGPoint)pointFor:(NSString *)key { NSDictionary *b=self.profile[@"bindings"][key]; CGRect r=GMGameBounds(self.window); return GMClampPoint(CGPointMake(r.origin.x+[b[@"x"] doubleValue]*r.size.width,r.origin.y+[b[@"y"] doubleValue]*r.size.height),r); }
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
    CGRect r=GMGameBounds(self.window); if (CGRectIsEmpty(r) || !self.overlayWindow) return;
    CGPoint overlayPoint=[self.overlay convertPoint:p toView:self.overlayWindow];
    p=[self.overlayWindow convertPoint:overlayPoint toWindow:self.window];
    NSMutableDictionary *b=self.profile[@"bindings"][key]; if (!b) return; self.selectedKey=key; b[@"x"]=@(gm_clamp((p.x-r.origin.x)/r.size.width,.02,.98)); b[@"y"]=@(gm_clamp((p.y-r.origin.y)/r.size.height,.02,.98)); b[@"on"]=@YES;
    [self.overlay refresh]; [self.overlay layoutIfNeeded];
}
- (void)toggleBinding:(NSString *)key { if (!key) return; NSMutableDictionary *b=self.profile[@"bindings"][key]; if (!b) return; b[@"on"]=@(![b[@"on"] boolValue]); [self save]; [self.overlay refresh]; }
- (void)selectMarker:(NSString *)key { if (!self.profile[@"bindings"][key]) return; self.selectedKey=key; [self.overlay refresh]; }
- (void)addFacePoint:(NSString *)face {
    if (![GMFaceKeys() containsObject:face]) return;
    NSMutableDictionary *bindings=self.profile[@"bindings"];
    for (NSUInteger i=2;i<=GMMaxFacePoints;i++) {
        NSString *key=[NSString stringWithFormat:@"%@%lu",face,(unsigned long)i];
        if (bindings[key]) continue;
        double x=.44+.09*((i-2)%3),y=.57+.09*((i-2)/3);
        bindings[key]=[@{@"x":@(x),@"y":@(y),@"on":@YES,@"mode":@"tap"} mutableCopy];
        self.selectedKey=key; self.note=[NSString stringWithFormat:@"已新增 %@，可拖动定位",key]; [self save]; [self.overlay refresh]; return;
    }
    self.note=@"每个 ABXY 键最多 8 个点"; [self.overlay refresh];
}
- (void)deleteSelected {
    NSString *key=self.selectedKey; if (!key || [GMKeys() containsObject:key]) return;
    [self.profile[@"bindings"] removeObjectForKey:key]; self.selectedKey=nil; [self save]; [self.overlay refresh];
}
- (void)toggleSelectedEnabled { [self toggleBinding:self.selectedKey]; }
- (void)toggleSelectedMode {
    NSString *key=self.selectedKey; if (!key || GMStickKey(key)) return;
    NSMutableDictionary *b=self.profile[@"bindings"][key]; if (!b) return;
    NSString *mode=b[@"mode"]; b[@"mode"]=[mode isEqual:@"hold"]?@"tap":([mode isEqual:@"fast"]?@"hold":@"fast"); [self save]; [self.overlay refresh];
}
- (void)moveBubble:(CGPoint)p save:(BOOL)save {
    CGRect r=self.overlay.bounds; if (CGRectIsEmpty(r)) return;
    UIEdgeInsets safe=self.overlay.safeAreaInsets;
    p.x=gm_clamp(p.x,safe.left+23,MAX(safe.left+23,r.size.width-safe.right-23));
    p.y=gm_clamp(p.y,safe.top+18,MAX(safe.top+18,r.size.height-safe.bottom-18));
    self.profile[@"bubbleX"]=@(p.x/r.size.width); self.profile[@"bubbleY"]=@(p.y/r.size.height);
    self.overlay.bubble.center=p; if (save) [self save];
}
- (NSData *)profileExportData {
    [self save];
    NSDictionary *payload=@{@"schema":@5,@"format":@"GamepadMapper",@"profiles":self.profiles?:@{}};
    return [NSJSONSerialization dataWithJSONObject:payload options:NSJSONWritingPrettyPrinted error:nil];
}
- (BOOL)applyImportedData:(NSData *)data {
    if (!data.length || data.length>256*1024) { self.note=@"配置为空或过大"; [self.overlay refresh]; return NO; }
    id json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![json isKindOfClass:NSDictionary.class]) { self.note=@"无效的 JSON 方案"; [self.overlay refresh]; return NO; }
    id raw=json[@"profiles"]?:json;
    if (![raw isKindOfClass:NSDictionary.class]) { self.note=@"无效的映射方案"; [self.overlay refresh]; return NO; }
    NSMutableDictionary *incoming=[NSMutableDictionary new];
    for (NSString *o in @[@"portrait",@"landscape"]) {
        id candidate=raw[o];
        if (![candidate isKindOfClass:NSDictionary.class] || ![candidate[@"bindings"] isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *parsed=GMParseProfile(candidate); parsed[@"enabled"]=@NO; incoming[o]=parsed;
    }
    if (!incoming.count) { self.note=@"未找到横屏/竖屏映射"; [self.overlay refresh]; return NO; }
    [self clearInputs]; [self.profiles addEntriesFromDictionary:incoming];
    self.profile=self.profiles[self.orientation]?:GMDefaults(); self.profile[@"enabled"]=@NO; self.enabled=NO; self.selectedKey=nil;
    self.note=@"导入成功 · 检查位置后启用"; [self syncTouchRepair]; [self save]; [self.overlay refresh]; return YES;
}
- (void)importClipboard { NSString *text=UIPasteboard.generalPasteboard.string; [self applyImportedData:[text dataUsingEncoding:NSUTF8StringEncoding]]; }
- (BOOL)presentPicker:(UIDocumentPickerViewController *)picker exporting:(BOOL)exporting {
    UIViewController *presenter=self.window.rootViewController;
    while (presenter.presentedViewController && !presenter.presentedViewController.isBeingDismissed) presenter=presenter.presentedViewController;
    if (!presenter || presenter.isBeingDismissed || !presenter.viewIfLoaded.window || self.filePicker) return NO;
    [self clearInputs]; [self disableTouchRepair]; self.filePicker=picker; self.pickerExporting=exporting; self.pickerStarted=CACurrentMediaTime(); picker.delegate=self;
    self.overlayWindow.hidden=YES;
    [presenter presentViewController:picker animated:YES completion:nil];
    picker.presentationController.delegate=self;
    return YES;
}
- (void)exportProfile {
    NSData *data=[self profileExportData]; if (!data.length) { self.note=@"导出失败"; [self.overlay refresh]; return; }
    UIPasteboard.generalPasteboard.string=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *dir=[[self.profilePath stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Exports"];
    NSString *name=[@"GamepadMapper-" stringByAppendingString:self.profilePath.lastPathComponent?:@"profile.json"];
    if (!dir.length) { self.note=@"方案已复制，可粘贴导入"; [self.overlay refresh]; return; }
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path=[dir stringByAppendingPathComponent:name];
    if (![data writeToFile:path atomically:YES]) { self.note=@"方案已复制，文件写入失败"; [self.overlay refresh]; return; }
    self.note=@"方案已复制并保存 JSON";
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForExportingURLs:@[[NSURL fileURLWithPath:path]] asCopy:YES];
    if (![self presentPicker:picker exporting:YES]) [self.overlay refresh];
}
- (void)importProfileFile {
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json",@"public.text"] inMode:UIDocumentPickerModeImport];
    picker.allowsMultipleSelection=NO;
    if (![self presentPicker:picker exporting:NO]) { self.note=@"文件窗口不可用 · 请复制 JSON 后粘贴导入"; [self.overlay refresh]; }
}
- (void)finishPicker {
    self.filePicker=nil; [self clearInputs];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.25*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{ if (self.active) [self ensureTop]; [self.overlay refresh]; });
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (controller!=self.filePicker) return;
    if (self.pickerExporting) self.note=@"方案文件已导出 · 也已复制";
    else {
        NSURL *url=urls.firstObject; BOOL access=[url startAccessingSecurityScopedResource];
        NSNumber *size=nil; [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSData *data=(url && (!size || size.unsignedLongLongValue<=256*1024))?[NSData dataWithContentsOfURL:url]:nil;
        if (access) [url stopAccessingSecurityScopedResource]; [self applyImportedData:data];
    }
    [self finishPicker];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { if (controller==self.filePicker) [self finishPicker]; }
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController { if (presentationController.presentedViewController==self.filePicker) [self finishPicker]; }
- (void)toggleEditor { if (self.overlay.testing) { [self stopTest]; return; } [self clearInputs]; self.overlay.editing=!self.overlay.editing; self.overlay.panelCollapsed=NO; if (!self.overlay.editing) [self save]; [self syncTouchRepair]; [self.overlay refresh]; }
- (void)toggleEnabled { [self clearInputs]; if (!self.enabled) [self.touch resetFailure]; self.enabled=!self.enabled; self.profile[@"enabled"]=@(self.enabled); [self save]; [self.overlay refresh]; }
- (BOOL)touchRepairSelected {
    NSString *side=GMLandscapeSide(self.window);
    return gm_touch_repair_side(GMTouchSideForName(self.profile[@"touchFixSide"]),GMTouchSideForName(side));
}
- (void)disableTouchRepair {
    GMSetTouchRepairWindow(nil);
    self.touchRepairActive=NO;
}
- (void)syncTouchRepair {
    NSString *side=GMLandscapeSide(self.window);
    BOOL changedSide=![side isEqual:self.lastLandscapeSide];
    self.lastLandscapeSide=side;
    BOOL want=!GMGuestViewport(self.window) && self.active && !self.filePicker && !self.overlay.editing && !self.overlay.testing && [self touchRepairSelected] && !self.touchRepairUnavailable;
    if (want!=self.touchRepairActive) {
        [self clearInputs];
        BOOL ok=GMSetTouchRepairWindow(want?self.window:nil);
        self.touchRepairActive=want && ok;
        if (want && !ok) { self.touchRepairUnavailable=YES; self.note=@"当前系统无法修复触摸"; }
        [self.overlay refresh];
    } else if (changedSide && self.overlay.editing) [self.overlay refresh];
}
- (void)toggleTouchRepair {
    if(GMGuestViewport(self.window)){self.note=@"LegacyHLE 已自动转换触摸方向";[self.overlay refresh];return;}
    NSString *side=GMLandscapeSide(self.window);
    if ([side isEqual:@"off"]) return;
    [self clearInputs];
    BOOL was=[self touchRepairSelected];
    self.profile[@"touchFixSide"]=was?@"off":side;
    self.note=was?@"触摸修复已关闭":( [side isEqual:@"unknown"]?@"触摸修复开启 · 方向未知":@"触摸修复已开启 · 当前横屏");
    [self syncTouchRepair]; [self save]; [self.overlay refresh];
}
- (void)flipRightMode { self.profile[@"swipeRight"]=@(![self.profile[@"swipeRight"] boolValue]); [self clearInputs]; [self save]; [self.overlay refresh]; }
- (void)resetProfile { [self clearInputs]; self.selectedKey=nil; self.profile=GMDefaults(); self.enabled=NO; [self.touch resetFailure]; [self syncTouchRepair]; [self save]; [self.overlay refresh]; }
- (void)saveSoon {
    [self.saveTimer invalidate];
    self.saveTimer=[NSTimer scheduledTimerWithTimeInterval:.25 target:self selector:@selector(saveDelayed:) userInfo:nil repeats:NO];
}
- (void)saveDelayed:(NSTimer *)timer { [self save]; }
- (void)advancedChanged:(NSString *)key value:(double)value {
    if (!self.overlay.editing || !self.overlay.advancedSliders[key]) return;
    UISlider *slider=self.overlay.advancedSliders[key];
    self.profile[key]=@(gm_clamp(value,slider.minimumValue,slider.maximumValue));
    [self saveSoon]; [self.overlay refresh];
}
- (void)stickAction:(NSUInteger)i right:(BOOL)right {
    if(!self.overlay.editing) return;
    NSString *prefix=right?@"right":@"left"; BOOL swipe=[self.profile[@"swipeRight"] boolValue];
    if(i<3) {
        NSString *key=[prefix stringByAppendingString:@[@"InvertX",@"InvertY",@"Warm"][i]];
        self.profile[key]=@(![self.profile[key] boolValue]);
    } else if(right && swipe) {
        if(i==3) self.profile[@"rightLong"]=@(![self.profile[@"rightLong"] boolValue]);
        else if(i==4) self.profile[@"rightPaced"]=@(![self.profile[@"rightPaced"] boolValue]);
        else if(i==5) { [self requestCalibration]; return; }
        else if(i==6) {
            NSDictionary *defaults=GMDefaults();
            for(NSString *k in GMRightOptions()) if(![@[@"rightRadius",@"rightSensitivity",@"cameraRange"] containsObject:k]) self.profile[k]=defaults[k];
            self.profile[@"rightWarm"]=@YES; self.profile[@"rightLong"]=@NO; self.profile[@"rightPaced"]=@NO; self.note=@"已恢复推荐右摇杆参数";
        } else {
            for(NSString *k in @[@"leftCenterX",@"leftCenterY",@"rightCenterX",@"rightCenterY"]) self.profile[k]=@0;
            self.profile[@"calibrationDevice"]=@""; self.calibrationStart=0; self.note=@"已清除摇杆校准";
        }
    } else {
        if(i==3) {
            NSDictionary *defaults=GMDefaults(); NSArray *keys=right?GMExtraRightOptions():GMLeftOptions();
            // Preserve physical radius and the user's intended speed.
            for(NSString *k in keys) if(![@[@"radius",@"sensitivity",@"rightRadius",@"rightSensitivity"] containsObject:k]) self.profile[k]=defaults[k];
            self.profile[[prefix stringByAppendingString:@"Warm"]]=@YES;
            self.note=@"已恢复推荐摇杆参数";
        } else if(i==4) { [self requestCalibration]; return; }
        else {
            for(NSString *k in @[@"leftCenterX",@"leftCenterY",@"rightCenterX",@"rightCenterY"]) self.profile[k]=@0;
            self.profile[@"calibrationDevice"]=@""; self.calibrationStart=0; self.note=@"已清除摇杆校准";
        }
    }
    [self clearInputs]; [self save]; [self.overlay refresh];
}
- (void)requestCalibration {
    if(!self.controller) { self.note=@"请先连接手柄"; [self.overlay refresh]; return; }
    self.calibrationStart=CACurrentMediaTime(); self.calibrationCount=0; self.calibrationLSum=(GMPoint){0,0}; self.calibrationRSum=(GMPoint){0,0}; self.calibrationInvalid=NO;
    self.note=@"请松开两个摇杆，保持静止"; [self.overlay refresh];
}
- (void)updateCalibration:(CFTimeInterval)now {
    if(self.calibrationStart<=0) return;
    if(!self.overlay.editing || !self.controller) { self.calibrationStart=0; return; }
    if(now<self.calibrationStart+.15) return;
    GMPoint l=self.rawLeft,r=self.rawRight;
    if(self.calibrationCount==0) { self.calibrationLFirst=l; self.calibrationRFirst=r; }
    if(!isfinite(l.x)||!isfinite(l.y)||!isfinite(r.x)||!isfinite(r.y)||
       hypot(l.x,l.y)>.25||hypot(r.x,r.y)>.25||
       hypot(l.x-self.calibrationLFirst.x,l.y-self.calibrationLFirst.y)>.05||
       hypot(r.x-self.calibrationRFirst.x,r.y-self.calibrationRFirst.y)>.05) self.calibrationInvalid=YES;
    self.calibrationLSum=(GMPoint){self.calibrationLSum.x+l.x,self.calibrationLSum.y+l.y};
    self.calibrationRSum=(GMPoint){self.calibrationRSum.x+r.x,self.calibrationRSum.y+r.y}; self.calibrationCount++;
    if(now<self.calibrationStart+.75) return;
    self.calibrationStart=0;
    if(self.calibrationInvalid||self.calibrationCount<6) self.note=@"校准未通过：松开两个摇杆后重试";
    else {
        double n=self.calibrationCount;
        self.profile[@"leftCenterX"]=@(self.calibrationLSum.x/n); self.profile[@"leftCenterY"]=@(self.calibrationLSum.y/n);
        self.profile[@"rightCenterX"]=@(self.calibrationRSum.x/n); self.profile[@"rightCenterY"]=@(self.calibrationRSum.y/n);
        self.profile[@"calibrationDevice"]=self.controller.vendorName?:@"未知手柄"; self.note=@"归中校准成功";
        [self clearInputs]; [self save];
    }
    [self.overlay refresh];
}
- (void)refreshLive {
    if(!self.overlay || self.overlay.settingsPage==0) return;
    BOOL right=self.overlay.settingsPage==2; GMPoint raw=right?self.rawRight:self.rawLeft;
    GMStickSample result=right?self.liveRight:self.liveLeft;
    self.overlay.stickLive.text=[NSString stringWithFormat:@"输入 %+.2f %+.2f  ·  输出 %+.2f %+.2f  ·  %@",raw.x,raw.y,result.vector.x,result.vector.y,result.active?@"有效":@"归中"];
}
- (void)startTest { [self clearInputs]; [self.touch resetFailure]; self.testHits=0; self.testFrames=self.touch.sentFrames; [self.overlay.testLS reset]; [self.overlay.testRS reset]; self.overlay.editing=NO; self.overlay.testing=YES; [self syncTouchRepair]; [self.overlay refresh]; [self.overlay layoutIfNeeded]; }
- (void)stopTest { [self clearInputs]; [self writeDiagnostic]; self.overlay.testing=NO; self.overlay.editing=YES; self.overlay.panelCollapsed=NO; [self syncTouchRepair]; [self.overlay refresh]; }
- (void)recordHit { if (!self.inTestDispatch) return; self.testHits++; [self.overlay refresh]; }
- (void)writeDiagnostic {
    if (!self.profilePath) return;
    NSString *path=[[self.profilePath stringByDeletingPathExtension] stringByAppendingString:@"-diagnostic.txt"];
    NSString *report=[NSString stringWithFormat:@"GamepadMapper 1.3\nOS: %@\nBundle: %@\nController: %@\nTest dispatch frames: %lu\nConfirmed UIControl clicks: %lu\nUIKit LS begin/move/end: %lu/%lu/%lu\nUIKit RS begin/move/end: %lu/%lu/%lu\nOverlay checks: %lu\nOverlay repairs: %lu\nOverlay level: %.1f\nRight swipe rollovers: %lu\nRight begin misses: %lu\nRight paced rollovers: %lu\nStale contacts retired: %lu\nLeft stick starts: %lu\nLeft stick releases: %lu\nLeft stick refreshes: %lu\nLeft stick begin misses: %lu\nTouch repair side: %@\nCurrent landscape side: %@\nTouch repair active: %@\nLast error: %@\n",UIDevice.currentDevice.systemVersion,NSBundle.mainBundle.bundleIdentifier,self.controller.vendorName ?: @"(none)",(unsigned long)(self.touch.sentFrames-self.testFrames),(unsigned long)self.testHits,(unsigned long)self.overlay.testLS.starts,(unsigned long)self.overlay.testLS.moves,(unsigned long)self.overlay.testLS.ends,(unsigned long)self.overlay.testRS.starts,(unsigned long)self.overlay.testRS.moves,(unsigned long)self.overlay.testRS.ends,(unsigned long)self.topChecks,(unsigned long)self.topRepairs,self.overlayWindow.windowLevel,(unsigned long)self.rightRollovers,(unsigned long)self.rightBeginMisses,(unsigned long)self.rightPacedRollovers,(unsigned long)self.staleContacts,(unsigned long)self.leftStarts,(unsigned long)self.leftEnds,(unsigned long)self.leftKeepalives,(unsigned long)self.leftBeginMisses,self.profile[@"touchFixSide"]?:@"off",GMLandscapeSide(self.window),self.touchRepairActive?@"YES":@"NO",self.touch.failure ?: @"(none)"];
    [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
- (NSString *)statusText {
    if (self.touch.failure) return self.touch.failure;
    if (!self.controller) return [NSString stringWithFormat:@"未连接手柄 · %@",self.note?:@""];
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
- (UIWindow *)inputWindow { return self.overlay.testing?self.overlayWindow:self.window; }
- (GMRect)stickLimits:(NSString *)key {
    UIWindow *w=[self inputWindow]; CGRect r=self.overlay.testing?w.bounds:GMGameBounds(w);
    if(self.overlay.testing) {
        UIView *pad=[key isEqual:@"LS"]?self.overlay.testLS:self.overlay.testRS;
        r=[pad convertRect:pad.bounds toView:w]; r=CGRectInset(r,8,8);
    } else r=CGRectInset(r,2,2);
    return (GMRect){CGRectGetMinX(r),CGRectGetMinY(r),CGRectGetMaxX(r),CGRectGetMaxY(r)};
}
- (CGPoint)stickCenter:(NSString *)key {
    if(!self.overlay.testing) return [self pointFor:key];
    UIView *pad=[key isEqual:@"LS"]?self.overlay.testLS:self.overlay.testRS;
    return [pad convertPoint:CGPointMake(CGRectGetMidX(pad.bounds),CGRectGetMidY(pad.bounds)) toView:self.overlayWindow];
}
- (BOOL)stickEnabled:(NSString *)key { return self.overlay.testing || [self bindingOn:key]; }
- (double)stickRadius:(NSString *)key {
    CGRect r=self.overlay.testing?[self inputWindow].bounds:GMGameBounds(self.window);
    double radius=MIN(r.size.width,r.size.height)*[self.profile[[key isEqual:@"LS"]?@"radius":@"rightRadius"] doubleValue];
    if(self.overlay.testing) {
        GMRect limits=[self stickLimits:key]; radius=MIN(radius,MIN(limits.maxX-limits.minX,limits.maxY-limits.minY)*.38);
    }
    return radius;
}
- (GMRect)cameraLimits:(CGPoint)center {
    GMRect limits=[self stickLimits:@"RS"];
    CGRect r=self.overlay.testing?[self inputWindow].bounds:GMGameBounds(self.window);
    double range=MIN(r.size.width,r.size.height)*[self.profile[@"cameraRange"] doubleValue];
    return gm_camera_bounds((GMPoint){center.x,center.y},limits,range);
}
- (BOOL)longSeedSafe:(CGPoint)seed center:(CGPoint)center window:(UIWindow *)w {
    UIView *target=[w hitTest:center withEvent:nil];
    if(!target||[w hitTest:seed withEvent:nil]!=target) return NO;
    if(self.overlay.testing) return YES;
    NSDictionary *bindings=self.profile[@"bindings"];
    CGRect game=GMGameBounds(w); double clearance=MIN(game.size.width,game.size.height)*.055;
    for(NSString *key in bindings) if(![key isEqual:@"RS"]&&[self bindingOn:key]) {
        CGPoint p=[self pointFor:key];
        double needed=[key isEqual:@"LS"]?MAX(clearance,[self stickRadius:@"LS"]):clearance;
        if(hypot(p.x-seed.x,p.y-seed.y)<needed) return NO;
    }
    return YES;
}
- (BOOL)startStick:(NSString *)key sample:(GMStickSample)sample {
    BOOL left=[key isEqual:@"LS"];
    if([self.touch has:key]) return YES;
    CGPoint center=[self stickCenter:key]; UIWindow *w=[self inputWindow];
    if(!left && self.rightPacePending && [self.profile[@"swipeRight"] boolValue] && [self.profile[@"rightLong"] boolValue]) {
        GMRect limits=[self cameraLimits:center];
        GMPoint d={sample.vector.x,sample.vector.y*[self.profile[@"rightVertical"] doubleValue]};
        GMPoint seed=gm_camera_seed((GMPoint){center.x,center.y},limits,d,true);
        CGPoint candidate=CGPointMake(seed.x,seed.y);
        if([self longSeedSafe:candidate center:center window:w]) center=candidate;
    }
    if(![self.touch begin:key at:center inWindow:w]) {
        if(left) self.leftBeginMisses++; else self.rightBeginMisses++; return NO;
    }
    if(left) { self.leftStarts++; self.leftLastMove=0; self.leftBeganFrame=self.inputFrame; }
    else { self.rightLastMove=0; self.rightBeganFrame=self.inputFrame; self.rightPoint=center; self.rightPacePending=NO; }
    return YES;
}
- (void)moveFixed:(NSString *)key sample:(GMStickSample)sample now:(CFTimeInterval)now {
    BOOL left=[key isEqual:@"LS"];
    unsigned settle=[self.profile[left?@"leftWarm":@"rightWarm"] boolValue]?1:0;
    unsigned long long began=left?self.leftBeganFrame:self.rightBeganFrame;
    if(![self.touch has:key] || !gm_hold_ready(self.inputFrame,began,settle)) return;
    CGPoint center=[self stickCenter:key]; double radius=[self stickRadius:key];
    GMPoint point=gm_drag_target((GMPoint){center.x,center.y},sample.vector,radius,[self stickLimits:key]);
    CFTimeInterval prior=left?self.leftLastMove:self.rightLastMove;
    BOOL force=gm_stick_keepalive_due(now,prior);
    if([self.touch move:key at:CGPointMake(point.x,point.y) force:force]) {
        if(left) { self.leftLastMove=now; if(force && prior>0) self.leftKeepalives++; }
        else self.rightLastMove=now;
    }
}
- (void)moveCamera:(GMStickSample)sample dt:(double)dt {
    if(![self.touch has:@"RS"]||!gm_stick_active(sample.vector)) return;
    unsigned settle=[self.profile[@"rightWarm"] boolValue]?1:0;
    if(!gm_hold_ready(self.inputFrame,self.rightBeganFrame,settle)) return;
    UIWindow *w=[self inputWindow];
    CGPoint center=[self stickCenter:@"RS"];
    GMPoint anchor={center.x,center.y}; GMRect limits=[self cameraLimits:center];
    GMPoint from={self.rightPoint.x,self.rightPoint.y};
    GMPoint delta=gm_camera_delta(sample.vector,[self stickRadius:@"RS"],[self.profile[@"rightVertical"] doubleValue],dt);
    BOOL longStroke=[self.profile[@"rightLong"] boolValue], paced=[self.profile[@"rightPaced"] boolValue];
    GMCameraPlan plan=gm_camera_plan(from,anchor,delta,limits,longStroke,paced);
    // A fresh down must stay on the same UIKit hit surface as the marked anchor.
    // Within a single game-rendering view the user still needs a control-free region.
    if(longStroke && !paced) {
        for(size_t i=0;i<plan.count;i++) if(plan.segments[i].restart &&
            ![self longSeedSafe:CGPointMake(plan.segments[i].start.x,plan.segments[i].start.y) center:center window:w]) {
            plan=gm_camera_plan(from,anchor,delta,limits,false,false);break;
        }
    }
    unsigned long long epoch=self.inputEpoch;
    for(size_t i=0;i<plan.count;i++) {
        GMCameraSegment seg=plan.segments[i];
        if(seg.restart) {
            if(![self.touch flush]||epoch!=self.inputEpoch) return;
            [self.touch end:@"RS"]; if(![self.touch flush]||epoch!=self.inputEpoch) return;
            CGPoint seed=CGPointMake(seg.start.x,seg.start.y);
            if(![self.touch begin:@"RS" at:seed inWindow:w]) { self.rightBeginMisses++; return; }
            self.rightPoint=seed; self.rightRollovers++;
            if(![self.touch flush]||epoch!=self.inputEpoch) return;
        }
        CGPoint next=CGPointMake(seg.end.x,seg.end.y);
        // The old .25pt filter quantized small camera motions into jerks.
        // Send every real sub-point displacement, but never fabricate motion.
        if(hypot(next.x-self.rightPoint.x,next.y-self.rightPoint.y)>1e-8 &&
           [self.touch move:@"RS" at:next force:YES]) self.rightPoint=next;
    }
    if(paced && plan.rolloverNeeded && hypot(plan.remaining.x,plan.remaining.y)>1e-7) {
        GMPoint seed=gm_camera_seed(anchor,limits,plan.remaining,longStroke);
        if(longStroke&&![self longSeedSafe:CGPointMake(seed.x,seed.y) center:center window:w]) seed=anchor;
        GMSwipeStep probe=gm_swipe_step(seed,plan.remaining,limits);
        if(hypot(probe.next.x-seed.x,probe.next.y-seed.y)<=1e-7) return;
        // Expose End and the next Began in DIFFERENT display-link ticks.
        if(![self.touch flush]||epoch!=self.inputEpoch) return;
        [self.touch end:@"RS"]; if(![self.touch flush]||epoch!=self.inputEpoch) return;
        self.rightPacePending=YES; self.rightPacedRollovers++; self.rightRollovers++;
    }
}
- (void)updateSticksLeft:(GMStickSample)ls right:(GMStickSample)rs dt:(double)dt now:(CFTimeInterval)now {
    BOOL left=[self stickEnabled:@"LS"]&&ls.active, right=[self stickEnabled:@"RS"]&&rs.active;
    BOOL swipe=[self.profile[@"swipeRight"] boolValue];
    if(!left && [self.touch has:@"LS"]) { [self.touch end:@"LS"]; self.leftEnds++; self.leftLastMove=0; }
    if(!right) { [self.touch end:@"RS"]; self.rightPacePending=NO; self.rightLastMove=0; }
    unsigned long long epoch=self.inputEpoch;
    // Start both touches in the same batch, along with new button contacts.
    if(left) [self startStick:@"LS" sample:ls];
    if(right && (!swipe || gm_stick_active(rs.vector) || [self.touch has:@"RS"])) [self startStick:@"RS" sample:rs];
    if(![self.touch flush]||epoch!=self.inputEpoch) return;
    if(left) [self moveFixed:@"LS" sample:ls now:now];
    if(right) {
        if(swipe) [self moveCamera:rs dt:dt];
        else [self moveFixed:@"RS" sample:rs now:now];
    }
}
- (GMStickConfig)stickConfig:(BOOL)right {
    NSDictionary *p=self.profile; NSString *prefix=right?@"right":@"left";
    BOOL calibrated=[p[@"calibrationDevice"] length] && [p[@"calibrationDevice"] isEqual:self.controller.vendorName?:@"未知手柄"];
    GMStickConfig c={
        .inner=[p[right?@"rightDeadzone":@"deadzone"] doubleValue],
        .outer=[p[right?@"rightOuter":@"outer"] doubleValue],
        .sensitivity=[p[right?@"rightSensitivity":@"sensitivity"] doubleValue],
        .power=[p[right?@"rightPower":@"leftPower"] doubleValue],
        .smoothingMs=[p[right?@"rightSmoothing":@"smoothing"] doubleValue],
        .centerX=calibrated?[p[[prefix stringByAppendingString:@"CenterX"]] doubleValue]:0,
        .centerY=calibrated?[p[[prefix stringByAppendingString:@"CenterY"]] doubleValue]:0,
        .minimum=right?([p[@"swipeRight"] boolValue]?0:[p[@"rightMin"] doubleValue]):[p[@"leftMin"] doubleValue],
        .vertical=right&&![p[@"swipeRight"] boolValue]?[p[@"rightVertical"] doubleValue]:1,
        .invertX=[p[[prefix stringByAppendingString:@"InvertX"]] boolValue],
        .invertY=[p[[prefix stringByAppendingString:@"InvertY"]] boolValue]
    };
    return c;
}
- (void)expireTaps:(CFTimeInterval)now {
    BOOL changed=NO;
    for (NSString *key in [self.tapDeadlines.allKeys copy]) if ([self.tapDeadlines[key] doubleValue]<=now) {
        [self.touch end:key]; [self.tapDeadlines removeObjectForKey:key]; changed=YES;
    }
    if (changed) { self.inTestDispatch=self.overlay.testing; [self.touch flush]; self.inTestDispatch=NO; }
}
- (void)startContact:(NSString *)key point:(CGPoint)point window:(UIWindow *)window mode:(NSString *)mode time:(CFTimeInterval)now {
    if ([self.touch has:key]) {
        [self.touch end:key]; [self.tapDeadlines removeObjectForKey:key];
        self.inTestDispatch=self.overlay.testing; [self.touch flush]; self.inTestDispatch=NO;
    }
    // Reserve capacity for configured sticks, so large multi-point button groups
    // cannot consume all 16 synthetic contacts before either joystick starts.
    if (![key isEqual:@"TEST"]) {
        NSUInteger reserve=0;
        for (NSString *stick in @[@"LS",@"RS"]) if ([self bindingOn:stick] && ![self.touch has:stick]) reserve++;
        if (self.touch.activeCount>=16-reserve) return;
    }
    // Expiry runs before new presses each tick, so a fast tap ends on the next
    // input frame, after the previous frame has emitted its began event.
    if ([self.touch begin:key at:point inWindow:window] && ![mode isEqual:@"hold"]) self.tapDeadlines[key]=@(gm_tap_deadline(now,[mode isEqual:@"fast"]));
}
- (void)tick:(CADisplayLink *)link {
    if (!self.active || self.filePicker) return;
    self.inputFrame++;
    CFTimeInterval now=link.timestamp;
    double dt=gm_frame_dt(self.lastTick?now-self.lastTick:0,link.targetTimestamp-link.timestamp); self.lastTick=now;
    UIWindow *w=self.window;
    if (![self isGameWindow:w] || !self.overlayWindow || self.overlayWindow.windowScene!=w.windowScene || ![self.orientation isEqual:GMOrientation(w)] || ![self.profileIdentifier isEqual:GMProfileIdentifier(w)]) { [self ensureTop]; w=self.window; }
    if (!w || !self.overlayWindow) return;
    [self syncTouchRepair];
    CGRect gameRect=GMGameBounds(w);
    if (!CGSizeEqualToSize(w.bounds.size,self.lastSize) || !CGRectEqualToRect(gameRect,self.lastGameRect)) {
        [self clearInputs]; self.lastSize=w.bounds.size; self.lastGameRect=gameRect;
        [self repairTopFor:w]; [self.overlay refresh];
    }
    // Use controller notifications + a periodic recovery poll; do not overwrite a game's handlers.
    if(!self.controllerCheck || now-self.controllerCheck>.5) {
        self.controllerCheck=now;
        GCController *c=nil; for(GCController *candidate in GCController.controllers) if(candidate.extendedGamepad) {
            if(candidate==self.controller) { c=candidate; break; } if(!c) c=candidate;
        }
        if(c!=self.controller) { [self clearInputs]; self.controller=c; [self.overlay refresh]; }
    }
    GCController *c=self.controller; GCExtendedGamepad *p=c.extendedGamepad;
    if (!p) {
        if(self.touch.activeCount) [self clearInputs];
        self.rawLeft=self.rawRight=(GMPoint){0,0}; self.liveLeft=self.liveRight=(GMStickSample){0};
        if(now-self.lastLive>.1) { self.lastLive=now; [self refreshLive]; }
        return;
    }
    self.rawLeft=(GMPoint){p.leftThumbstick.xAxis.value,p.leftThumbstick.yAxis.value};
    self.rawRight=(GMPoint){p.rightThumbstick.xAxis.value,p.rightThumbstick.yAxis.value};
    [self updateCalibration:CACurrentMediaTime()];
    GMStickFilter lf=self.leftFilter,rf=self.rightFilter;
    GMStickSample ls=gm_stick_pro(&lf,self.rawLeft.x,self.rawLeft.y,[self stickConfig:NO],dt);
    GMStickSample rs=gm_stick_pro(&rf,self.rawRight.x,self.rawRight.y,[self stickConfig:YES],dt);
    self.leftFilter=lf; self.rightFilter=rf; self.liveLeft=ls; self.liveRight=rs;
    if (now-self.lastStatus>.4) { self.lastStatus=now; if(self.overlay.editing||self.overlay.testing) [self.overlay refresh]; }
    if (self.overlay.editing && now-self.lastLive>.10) { self.lastLive=now; [self refreshLive]; }
    if(self.overlay.editing || (!self.enabled&&!self.overlay.testing) || self.touch.failure) return;
    NSDictionary *buttons=[self buttons:p];
    if (self.waitNeutral) { if ([buttons.allValues containsObject:@YES] || (ls.active&&[self stickEnabled:@"LS"]) || (rs.active&&[self stickEnabled:@"RS"])) return; self.waitNeutral=NO; }
    [self expireTaps:now];
    self.inTestDispatch=self.overlay.testing;
    self.staleContacts+=[self.touch retireStaleInWindow:[self inputWindow]];
    if (self.overlay.testing) {
        BOOL pressed=[buttons[@"A"] boolValue];
        if(pressed&&!self.testPressed) {
            CGPoint center=[self.overlay.testTarget convertPoint:CGPointMake(self.overlay.testTarget.bounds.size.width/2,self.overlay.testTarget.bounds.size.height/2) toView:self.overlayWindow];
            [self startContact:@"TEST" point:center window:self.overlayWindow mode:([self.profile[@"bindings"][@"A"][@"mode"] isEqual:@"fast"]?@"fast":@"tap") time:now];
        }
        self.testPressed=pressed; self.inTestDispatch=YES;
        [self updateSticksLeft:ls right:rs dt:dt now:now];
        [self.touch flush]; self.inTestDispatch=NO; return;
    }
    NSDictionary *bindings=self.profile[@"bindings"];
    // Deterministic button ordering; the two stick slots are reserved. Missing
    // hold contacts are retried without repeating one-shot or fast taps.
    for (NSString *k in GMKeys()) {
        NSNumber *value=buttons[k]; if(!value) continue;
        BOOL pressed=value.boolValue, was=[self.down[k] boolValue]; self.down[k]=@(pressed);
        if(!pressed&&!was) continue;
        NSArray *markers=GMMarkersForButton(k);
        for(NSString *marker in markers) {
            NSString *mode=bindings[marker][@"mode"]; if(!mode) continue;
            BOOL hold=[mode isEqual:@"hold"];
            if(pressed&&[self bindingOn:marker]&&(!was||(hold&&![self.touch has:marker])))
                [self startContact:marker point:[self pointFor:marker] window:w mode:mode time:now];
            else if(!pressed&&was&&hold) [self.touch end:marker];
        }
    }
    [self updateSticksLeft:ls right:rs dt:dt now:now];
    if (![self.touch flush]) { self.enabled=NO; self.profile[@"enabled"]=@NO; [self save]; [self writeDiagnostic]; [self.overlay refresh]; }
}

@end

// A single instance per guest process, no Substrate/ElleKit hook dependency.
#ifndef GM_RUNTIME_TEST
__attribute__((constructor)) static void GMEntry(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static GMMapper *mapper=nil;
        if (mapper) return;
        mapper=[GMMapper new]; [mapper install];
    });
}

#endif
