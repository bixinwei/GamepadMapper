#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <GameController/GameController.h>
#import "GMCore.h"
#import "GMTouchEngine.h"
#import "GMTouchRepair.h"
#import <math.h>

static NSArray<NSString *> *GMKeys(void) { return @[@"A",@"B",@"X",@"Y",@"LB",@"RB",@"LT",@"RT",@"↑",@"↓",@"←",@"→",@"L3",@"R3",@"Menu",@"View",@"LS",@"RS"]; }
static NSArray<NSString *> *GMFireKeys(void) { return @[@"RT",@"RB",@"LT",@"LB",@"A",@"B",@"X",@"Y"]; }
static NSArray<NSString *> *GMFaceKeys(void) { return @[@"A",@"B",@"X",@"Y"]; }
static const NSUInteger GMMaxFacePoints=8;
static NSString *GMOwnerForMarker(NSString *key) {
    if (![key isKindOfClass:NSString.class]) return nil;
    if ([GMKeys() containsObject:key]) return key;
    for (NSString *face in GMFaceKeys()) for (NSUInteger n=2;n<=GMMaxFacePoints;n++)
        if ([key isEqualToString:[NSString stringWithFormat:@"%@%lu",face,(unsigned long)n]]) return face;
    return nil;
}
static BOOL GMStickKey(NSString *key) { return [key isEqualToString:@"LS"] || [key isEqualToString:@"RS"]; }
static NSString *GMDefaultMode(NSString *key) { return ([key isEqualToString:@"LT"] || [key isEqualToString:@"RT"] || GMStickKey(key))?@"hold":@"tap"; }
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
static NSDictionary *GMRecoilPreset(id raw) {
    NSDictionary *r=[raw isKindOfClass:NSDictionary.class]?raw:@{};
    return @{@"fireKey":[GMFireKeys() containsObject:r[@"fireKey"]?:@""]?r[@"fireKey"]:@"RT",
             @"recoilStrength":[r[@"recoilStrength"] isKindOfClass:NSNumber.class]?@(gm_clamp([r[@"recoilStrength"] doubleValue],.01,.60)):@.12,
             @"recoilDelay":[r[@"recoilDelay"] isKindOfClass:NSNumber.class]?@(gm_clamp([r[@"recoilDelay"] doubleValue],0,500)):@0,
             @"recoilReverse":[r[@"recoilReverse"] isKindOfClass:NSNumber.class]?@([r[@"recoilReverse"] boolValue]):@NO};
}
static NSMutableDictionary *GMDefaults(void) {
    NSArray *keys=GMKeys();
    double xy[][2]={{.82,.68},{.91,.79},{.71,.79},{.82,.89},{.10,.13},{.90,.13},{.11,.28},{.89,.28},{.25,.50},{.25,.74},{.15,.62},{.35,.62},{.16,.86},{.70,.60},{.5,.12},{.40,.12},{.21,.75},{.73,.45}};
    NSMutableDictionary *map=[NSMutableDictionary new];
    for (NSUInteger i=0;i<keys.count;i++) map[keys[i]]=[@{@"x":@(xy[i][0]),@"y":@(xy[i][1]),@"on":@([keys[i] isEqualToString:@"A"]),@"mode":GMDefaultMode(keys[i])} mutableCopy];
    return [@{@"bindings":map,@"enabled":@NO,@"deadzone":@.15,@"sensitivity":@1.0,@"radius":@.115,@"cameraRange":@.55,@"rightDeadzone":@.15,@"rightSensitivity":@1.0,@"rightRadius":@.115,@"leftPower":@1.0,@"rightPower":@1.45,@"rightVertical":@1.0,@"outer":@.97,@"smoothing":@12.0,@"recoilOn":@NO,@"recoilStrength":@.12,@"recoilDelay":@0,@"recoilReverse":@NO,@"fireKey":@"RT",@"recoilSlot":@0,@"recoilPresets":[NSMutableDictionary new],@"swipeRight":@YES,@"touchFixSide":@"off",@"bubbleX":@.95,@"bubbleY":@.08} mutableCopy];
}
static NSMutableDictionary *GMParseProfile(id raw) {
    NSMutableDictionary *p=GMDefaults(); if (![raw isKindOfClass:NSDictionary.class]) return p;
    NSDictionary *r=raw;
    for (NSString *k in @[@"enabled",@"swipeRight"]) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@([r[k] boolValue]);
    if ([r[@"touchFixSide"] isKindOfClass:NSString.class] && [@[@"off",@"left",@"right",@"unknown"] containsObject:r[@"touchFixSide"]]) p[@"touchFixSide"]=r[@"touchFixSide"];
    if ([r[@"deadzone"] isKindOfClass:NSNumber.class]) p[@"deadzone"]=@(gm_clamp([r[@"deadzone"] doubleValue],.03,.5));
    if ([r[@"sensitivity"] isKindOfClass:NSNumber.class]) p[@"sensitivity"]=@(gm_clamp([r[@"sensitivity"] doubleValue],.3,2.5));
    if ([r[@"radius"] isKindOfClass:NSNumber.class]) p[@"radius"]=@(gm_clamp([r[@"radius"] doubleValue],.04,.25));
    if ([r[@"cameraRange"] isKindOfClass:NSNumber.class]) p[@"cameraRange"]=@(gm_clamp([r[@"cameraRange"] doubleValue],.15,.90));
    // Migrate legacy shared settings without changing the user's existing sensitivities.
    p[@"rightDeadzone"]=p[@"deadzone"]; p[@"rightSensitivity"]=p[@"sensitivity"]; p[@"rightRadius"]=p[@"radius"];
    NSDictionary *ranges=@{@"rightDeadzone":@[@.03,@.5],@"rightSensitivity":@[@.3,@2.5],@"rightRadius":@[@.04,@.25],@"leftPower":@[@.5,@3],@"rightPower":@[@.5,@3],@"rightVertical":@[@.4,@2],@"outer":@[@.8,@1],@"smoothing":@[@0,@45],@"recoilStrength":@[@.01,@.60],@"recoilDelay":@[@0,@500]};
    for (NSString *k in ranges) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@(gm_clamp([r[k] doubleValue],[ranges[k][0] doubleValue],[ranges[k][1] doubleValue]));
    for (NSString *k in @[@"recoilOn",@"recoilReverse"]) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@([r[k] boolValue]);
    if ([GMFireKeys() containsObject:r[@"fireKey"]?:@""]) p[@"fireKey"]=r[@"fireKey"];
    if ([r[@"recoilSlot"] isKindOfClass:NSNumber.class]) p[@"recoilSlot"]=@((NSUInteger)gm_clamp([r[@"recoilSlot"] doubleValue],0,2));
    if ([r[@"recoilPresets"] isKindOfClass:NSDictionary.class])
        for (NSString *slot in @[@"0",@"1",@"2"]) if (r[@"recoilPresets"][slot]) p[@"recoilPresets"][slot]=GMRecoilPreset(r[@"recoilPresets"][slot]);
    for (NSString *k in @[@"bubbleX",@"bubbleY"]) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@(gm_clamp([r[k] doubleValue],0,1));
    id b=r[@"bindings"];
    if ([b isKindOfClass:NSDictionary.class]) for (id rawKey in b) {
        NSString *owner=GMOwnerForMarker(rawKey); if (!owner) continue;
        NSString *k=rawKey; id entry=b[k]; if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *dst=p[@"bindings"][k];
        if (!dst) { dst=[@{@"x":@.5,@"y":@.6,@"on":@YES,@"mode":@"tap"} mutableCopy]; p[@"bindings"][k]=dst; }
        for (NSString *axis in @[@"x",@"y"]) if ([entry[axis] isKindOfClass:NSNumber.class]) dst[axis]=@(gm_clamp([entry[axis] doubleValue],.02,.98));
        if ([entry[@"on"] isKindOfClass:NSNumber.class]) dst[@"on"]=@([entry[@"on"] boolValue]);
        if (!GMStickKey(owner) && [entry[@"mode"] isKindOfClass:NSString.class] && [@[@"tap",@"fast",@"hold"] containsObject:entry[@"mode"]]) dst[@"mode"]=entry[@"mode"];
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
@property(nonatomic,strong) UIButton *touchRepairButton;
@property(nonatomic,strong) UILabel *selectionLabel;
@property(nonatomic,strong) UIButton *selectedEnable;
@property(nonatomic,strong) UIButton *selectedMode;
@property(nonatomic,strong) UIButton *selectedDelete;
@property(nonatomic,strong) UILabel *deadLabel;
@property(nonatomic,strong) UILabel *sensitivityLabel;
@property(nonatomic,strong) UILabel *radiusLabel;
@property(nonatomic,strong) UILabel *cameraRangeLabel;
@property(nonatomic,strong) UISlider *deadSlider;
@property(nonatomic,strong) UISlider *sensitivitySlider;
@property(nonatomic,strong) UISlider *radiusSlider;
@property(nonatomic,strong) UISlider *cameraRangeSlider;
@property(nonatomic,strong) UIButton *pageButton;
@property(nonatomic,strong) UIButton *recoilToggle;
@property(nonatomic,strong) UIButton *fireKeyButton;
@property(nonatomic,strong) UIButton *recoilDirection;
@property(nonatomic,strong) UIButton *recoilPresetButton;
@property(nonatomic,strong) UILabel *recoilHint;
@property(nonatomic,strong) NSMutableDictionary<NSString *,UISlider *> *advancedSliders;
@property(nonatomic,strong) NSMutableDictionary<NSString *,UILabel *> *advancedLabels;
@property(nonatomic) NSUInteger settingsPage;
@property(nonatomic,strong) NSMutableDictionary<NSString *,GMMarker *> *markers;
@property(nonatomic,strong) UIButton *testTarget;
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
@property(nonatomic) GMRecoil recoilState;
@property(nonatomic) CFTimeInterval rightLastMove;
@property(nonatomic) NSUInteger recoilFrames;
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
- (void)slidersChanged;
- (void)advancedChanged:(NSString *)key value:(double)value;
- (void)toggleRecoil;
- (void)cycleFireKey;
- (void)flipRecoilDirection;
- (void)cycleRecoilPreset;
- (void)saveRecoilPreset;
- (BOOL)fireMappingReady;
- (NSString *)statusText;
@end

static UIButton *GMButton(NSString *title,id target,SEL action) {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; b.titleLabel.adjustsFontSizeToFitWidth=YES; b.titleLabel.minimumScaleFactor=.7;
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; b.backgroundColor=[UIColor colorWithWhite:.25 alpha:.95];
    b.layer.cornerRadius=9; [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
static NSArray<NSString *> *GMStickOptions(void) {return @[@"leftPower",@"rightDeadzone",@"rightSensitivity",@"rightPower",@"rightRadius",@"rightVertical",@"outer",@"smoothing"];}
static NSArray<NSString *> *GMRecoilOptions(void) {return @[@"recoilStrength",@"recoilDelay"];}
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
    UIPanGestureRecognizer *bubblePan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onBubblePan:)];
    bubblePan.cancelsTouchesInView=YES; [_bubble addGestureRecognizer:bubblePan];
    _panel=[UIView new]; _panel.backgroundColor=[UIColor colorWithRed:.07 green:.11 blue:.15 alpha:.94]; _panel.layer.cornerRadius=14; _panel.hidden=YES; [self addSubview:_panel];
    _status=GMLabel(11); _status.numberOfLines=2; [_panel addSubview:_status];
    _enableButton=GMButton(@"启用",self,@selector(onEnable)); [_panel addSubview:_enableButton];
    _testButton=GMButton(@"A 键自检",self,@selector(onTest)); [_panel addSubview:_testButton];
    _rightModeButton=GMButton(@"右摇杆",self,@selector(onRight)); [_panel addSubview:_rightModeButton];
    _touchRepairButton=GMButton(@"触摸修复",self,@selector(onTouchRepair)); _touchRepairButton.titleLabel.minimumScaleFactor=.60; [_panel addSubview:_touchRepairButton];
    UIButton *reset=GMButton(@"重置",self,@selector(onReset)); reset.tag=101; [_panel addSubview:reset];
    UIButton *close=GMButton(@"保存关闭",self,@selector(onClose)); close.tag=102; [_panel addSubview:close];
    UIButton *collapse=GMButton(@"收起",self,@selector(onCollapse)); collapse.tag=103; [_panel addSubview:collapse];
    _deadLabel=GMLabel(10); _sensitivityLabel=GMLabel(10); _radiusLabel=GMLabel(10); _cameraRangeLabel=GMLabel(10);
    _deadSlider=GMSlider(.03,.50,self); _sensitivitySlider=GMSlider(.30,2.5,self); _radiusSlider=GMSlider(.04,.25,self); _cameraRangeSlider=GMSlider(.15,.90,self);
    for (UIView *v in @[_deadLabel,_sensitivityLabel,_radiusLabel,_cameraRangeLabel,_deadSlider,_sensitivitySlider,_radiusSlider,_cameraRangeSlider]) [_panel addSubview:v];
    _pageButton=GMButton(@"摇杆设置",self,@selector(onSettingsPage)); [_panel addSubview:_pageButton];
    _advancedSliders=[NSMutableDictionary new]; _advancedLabels=[NSMutableDictionary new];
    NSArray *options=[GMStickOptions() arrayByAddingObjectsFromArray:GMRecoilOptions()];
    NSArray *ranges=@[@[@.5,@3],@[@.03,@.5],@[@.3,@2.5],@[@.5,@3],@[@.04,@.25],@[@.4,@2],@[@.8,@1],@[@0,@45],@[@.01,@.60],@[@0,@500]];
    for (NSUInteger i=0;i<options.count;i++) {
        NSString *key=options[i]; UILabel *label=GMLabel(10); [_panel addSubview:label]; _advancedLabels[key]=label;
        UISlider *slider=[UISlider new]; slider.minimumValue=[ranges[i][0] floatValue];slider.maximumValue=[ranges[i][1] floatValue];slider.minimumTrackTintColor=GMAccent();
        [slider addTarget:self action:@selector(onAdvancedSlider:) forControlEvents:UIControlEventValueChanged]; [_panel addSubview:slider]; _advancedSliders[key]=slider;
    }
    _recoilToggle=GMButton(@"压枪:关",self,@selector(onRecoilToggle)); [_panel addSubview:_recoilToggle];
    _fireKeyButton=GMButton(@"射击:RT",self,@selector(onFireKey)); [_panel addSubview:_fireKeyButton];
    _recoilDirection=GMButton(@"补偿:向下",self,@selector(onRecoilDirection)); [_panel addSubview:_recoilDirection];
    _recoilPresetButton=GMButton(@"枪械1",self,@selector(onRecoilPreset)); [_panel addSubview:_recoilPresetButton];
    _recoilHint=GMLabel(11); _recoilHint.numberOfLines=2; [_panel addSubview:_recoilHint];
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
- (void)onRecoilToggle { [self.mapper toggleRecoil]; }
- (void)onFireKey { [self.mapper cycleFireKey]; }
- (void)onRecoilDirection { [self.mapper flipRecoilDirection]; }
- (void)onRecoilPreset { [self.mapper cycleRecoilPreset]; }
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
- (void)slidersChanged { [self.mapper slidersChanged]; }
- (void)onPan:(UIPanGestureRecognizer *)pan { GMMarker *m=(GMMarker *)pan.view; if (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged || pan.state==UIGestureRecognizerStateEnded) { [self.mapper marker:m.keyName moved:[pan locationInView:self]]; if (pan.state==UIGestureRecognizerStateEnded) [self.mapper save]; } }
- (void)onMarkerTap:(UITapGestureRecognizer *)tap { [self.mapper selectMarker:((GMMarker *)tap.view).keyName]; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event { if (self.hidden || self.alpha<.01 || !self.userInteractionEnabled) return nil; UIView *hit=[super hitTest:p withEvent:event]; return (!self.editing && !self.testing && hit==self)?nil:hit; }
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width,h=self.bounds.size.height; UIEdgeInsets safe=self.safeAreaInsets;
    CGFloat bx=gm_clamp(w*[self.mapper.profile[@"bubbleX"] doubleValue],safe.left+23,MAX(safe.left+23,w-safe.right-23));
    CGFloat by=gm_clamp(h*[self.mapper.profile[@"bubbleY"] doubleValue],safe.top+18,MAX(safe.top+18,h-safe.bottom-18));
    _bubble.frame=CGRectMake(bx-21,by-16,42,32);
    CGFloat panelW=MIN(w-safe.left-safe.right-12,470); panelW=MAX(270,panelW);
    _panel.frame=CGRectMake(MAX(safe.left+4,(w-panelW)/2),safe.top+4,panelW,204);
    _status.frame=CGRectMake(8,3,panelW-140,30);
    _pageButton.frame=CGRectMake(panelW-132,4,78,26);
    [_panel viewWithTag:103].frame=CGRectMake(panelW-50,4,44,26);
    NSArray *buttons=@[_enableButton,_testButton,_rightModeButton,_touchRepairButton,[_panel viewWithTag:101],[_panel viewWithTag:102]];
    CGFloat bw=(panelW-32)/6;
    for (NSUInteger i=0;i<buttons.count;i++) ((UIView *)buttons[i]).frame=CGRectMake(6+i*(bw+4),34,bw,30);
    NSArray *labels=@[_deadLabel,_sensitivityLabel,_radiusLabel,_cameraRangeLabel],*sliders=@[_deadSlider,_sensitivitySlider,_radiusSlider,_cameraRangeSlider];
    CGFloat cw=(panelW-28)/4;
    for (NSUInteger i=0;i<4;i++) { ((UIView *)labels[i]).frame=CGRectMake(8+i*(cw+4),71,cw,14); ((UIView *)sliders[i]).frame=CGRectMake(8+i*(cw+4),88,cw,30); }
    CGFloat aw=(panelW-24)/4;
    for (NSUInteger i=0;i<4;i++) [_panel viewWithTag:201+i].frame=CGRectMake(6+i*(aw+4),119,aw,25);
    _selectionLabel.frame=CGRectMake(6,146,panelW*.32,25);
    CGFloat sw=(panelW*.68-21)/3;
    NSArray *selection=@[_selectedEnable,_selectedMode,_selectedDelete];
    for (NSUInteger i=0;i<3;i++) ((UIView *)selection[i]).frame=CGRectMake(panelW*.32+6+i*(sw+4),146,sw,25);
    CGFloat fw=(panelW-20)/3;
    for (NSUInteger i=0;i<3;i++) [_panel viewWithTag:211+i].frame=CGRectMake(6+i*(fw+4),174,fw,25);
    for (NSUInteger i=0;i<GMStickOptions().count;i++) {
        NSString *key=GMStickOptions()[i]; CGFloat xx=8+(i%4)*(cw+4), yy=72+(i/4)*58;
        self.advancedLabels[key].frame=CGRectMake(xx,yy,cw,15);
        self.advancedSliders[key].frame=CGRectMake(xx,yy+16,cw,29);
    }
    CGFloat rw=(panelW-24)/4;
    NSArray *rButtons=@[_recoilToggle,_fireKeyButton,_recoilDirection,_recoilPresetButton];
    for (NSUInteger i=0;i<rButtons.count;i++) ((UIView *)rButtons[i]).frame=CGRectMake(6+i*(rw+4),70,rw,30);
    CGFloat half=(panelW-24)/2;
    for (NSUInteger i=0;i<GMRecoilOptions().count;i++) {
        NSString *key=GMRecoilOptions()[i]; CGFloat xx=8+i*(half+8);
        self.advancedLabels[key].frame=CGRectMake(xx,108,half,15);
        self.advancedSliders[key].frame=CGRectMake(xx,125,half,30);
    }
    _recoilHint.frame=CGRectMake(8,162,panelW-16,36);
    for (NSString *k in _markers) { GMMarker *m=_markers[k]; CGFloat size=([k isEqual:@"LS"]||[k isEqual:@"RS"])?54:42; m.bounds=CGRectMake(0,0,size,size); m.center=[self.mapper markerPointFor:k]; m.layer.cornerRadius=size/2; }
    _testResult.frame=CGRectMake(safe.left+12,safe.top+16,w-safe.left-safe.right-24,100);
    CGFloat targetW=MIN(w-32,220); _testTarget.frame=CGRectMake((w-targetW)/2,(h-70)/2,targetW,70);
    _exitTest.frame=CGRectMake((w-120)/2,MAX(safe.top+126,h-safe.bottom-60),120,40);
}
- (void)refresh {
    [self syncMarkers];
    self.backgroundColor=self.testing?[UIColor colorWithRed:.05 green:.08 blue:.12 alpha:.94]:(self.editing?[UIColor colorWithWhite:0 alpha:.17]:UIColor.clearColor);
    self.panel.hidden=!self.editing||self.panelCollapsed; self.bubble.hidden=self.testing||(self.editing&&!self.panelCollapsed);
    [self.bubble setTitle:self.editing?@"面板":@"GM" forState:UIControlStateNormal];
    if (!self.bubble.hidden) [self bringSubviewToFront:self.bubble];
    self.testTarget.hidden=!self.testing; self.testResult.hidden=!self.testing; self.exitTest.hidden=!self.testing;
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
    self.deadLabel.text=[NSString stringWithFormat:@"LS死区 %.0f%%",[self.mapper.profile[@"deadzone"] doubleValue]*100]; self.deadSlider.value=[self.mapper.profile[@"deadzone"] floatValue];
    self.sensitivityLabel.text=[NSString stringWithFormat:@"LS灵敏度 %.1f",[self.mapper.profile[@"sensitivity"] doubleValue]]; self.sensitivitySlider.value=[self.mapper.profile[@"sensitivity"] floatValue];
    self.radiusLabel.text=[NSString stringWithFormat:@"LS半径 %.0f%%",[self.mapper.profile[@"radius"] doubleValue]*100]; self.radiusSlider.value=[self.mapper.profile[@"radius"] floatValue];
    self.cameraRangeLabel.text=[NSString stringWithFormat:@"滑程 %.0f%%",[self.mapper.profile[@"cameraRange"] doubleValue]*100];
    self.cameraRangeSlider.value=[self.mapper.profile[@"cameraRange"] floatValue];
    self.cameraRangeSlider.enabled=[self.mapper.profile[@"swipeRight"] boolValue];
    // Same footprint as the existing editor: three compact pages.
    BOOL base=self.settingsPage==0, stick=self.settingsPage==1, recoil=self.settingsPage==2;
    [self.pageButton setTitle:base?@"摇杆设置":(stick?@"压枪设置":@"按键设置") forState:UIControlStateNormal];
    for (UIView *v in @[_deadLabel,_sensitivityLabel,_radiusLabel,_cameraRangeLabel,_deadSlider,_sensitivitySlider,_radiusSlider,_cameraRangeSlider,_selectionLabel,_selectedEnable,_selectedMode,_selectedDelete]) v.hidden=!base;
    for (NSUInteger i=0;i<4;i++) [_panel viewWithTag:201+i].hidden=!base;
    for (NSUInteger i=0;i<3;i++) [_panel viewWithTag:211+i].hidden=!base;
    NSDictionary *names=@{@"leftPower":@"LS曲线",@"rightDeadzone":@"RS死区",@"rightSensitivity":@"RS灵敏度",@"rightPower":@"RS曲线",@"rightRadius":@"RS半径",@"rightVertical":@"RS垂直",@"outer":@"外圈阈值",@"smoothing":@"平滑",@"recoilStrength":@"压枪力度",@"recoilDelay":@"启动延迟"};
    for (NSString *key in self.advancedSliders) {
        BOOL show=([GMStickOptions() containsObject:key] && stick)||([GMRecoilOptions() containsObject:key] && recoil);
        double value=[self.mapper.profile[key] doubleValue]; self.advancedSliders[key].hidden=!show; self.advancedSliders[key].value=value;
        UILabel *label=self.advancedLabels[key]; label.hidden=!show;
        BOOL percent=[@[@"rightDeadzone",@"rightRadius",@"outer",@"recoilStrength"] containsObject:key];
        BOOL ms=[@[@"smoothing",@"recoilDelay"] containsObject:key];
        label.text=[NSString stringWithFormat:@"%@ %@",names[key],percent?[NSString stringWithFormat:@"%.0f%%",value*100]:(ms?[NSString stringWithFormat:@"%.0fms",value]:[NSString stringWithFormat:@"%.2f",value])];
    }
    for (UIView *v in @[_recoilToggle,_fireKeyButton,_recoilDirection,_recoilPresetButton,_recoilHint]) v.hidden=!recoil;
    BOOL recoilOn=[self.mapper.profile[@"recoilOn"] boolValue];
    [_recoilToggle setTitle:recoilOn?@"压枪:开":@"压枪:关" forState:UIControlStateNormal];
    _recoilToggle.backgroundColor=recoilOn?[UIColor colorWithRed:.05 green:.40 blue:.29 alpha:1]:[UIColor colorWithWhite:.25 alpha:1];
    [_fireKeyButton setTitle:[NSString stringWithFormat:@"射击:%@",self.mapper.profile[@"fireKey"]?:@"RT"] forState:UIControlStateNormal];
    [_recoilDirection setTitle:[self.mapper.profile[@"recoilReverse"] boolValue]?@"补偿:向上":@"补偿:向下" forState:UIControlStateNormal];
    [_recoilPresetButton setTitle:[NSString stringWithFormat:@"枪械%lu",(unsigned long)[self.mapper.profile[@"recoilSlot"] unsignedIntegerValue]+1] forState:UIControlStateNormal];
    _recoilHint.text=[self.mapper fireMappingReady]?@"仅单机 · 射击时与右摇杆合并，松开立即停止。":@"先启用 RS 滑动，并将射击键映射为按住模式。";
    for (NSString *k in self.markers) { UILabel *m=self.markers[k]; BOOL on=[self.mapper.profile[@"bindings"][k][@"on"] boolValue]; m.hidden=!self.editing; m.backgroundColor=on?[UIColor colorWithRed:.04 green:.42 blue:.30 alpha:.85]:[UIColor colorWithWhite:.16 alpha:.72]; m.layer.borderColor=([k isEqualToString:self.mapper.selectedKey]?UIColor.yellowColor:(on?GMAccent():[UIColor colorWithWhite:.7 alpha:.6])).CGColor; m.layer.borderWidth=[k isEqualToString:self.mapper.selectedKey]?3:2; }
    self.testResult.text=[NSString stringWithFormat:@"A 键触摸自检\n已接收目标点击：%lu · 发送事件帧：%lu\n%@",(unsigned long)self.mapper.testHits,(unsigned long)(self.mapper.touch.sentFrames-self.mapper.testFrames),[self.mapper statusText]];
    if (!CGRectEqualToRect(self.bounds,CGRectZero)) [self setNeedsLayout];
}
@end

@implementation GMMapper
- (void)install {
    self.touch=[GMTouchEngine new]; self.down=[NSMutableDictionary new]; self.tapDeadlines=[NSMutableDictionary new]; self.waitNeutral=YES; self.note=@"拖动定位 · 点击选择 · +键增加";
    self.profilePath=GMProfilePath(); self.profiles=[NSMutableDictionary new];
    NSData *data=self.profilePath?[NSData dataWithContentsOfFile:self.profilePath]:nil;
    id stored=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    if ([stored isKindOfClass:NSDictionary.class]) for (NSString *k in @[@"portrait",@"landscape"]) if (stored[k]) self.profiles[k]=GMParseProfile(stored[k]);
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(onInactive:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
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
    NSLog(@"[GamepadMapper 1.0] loaded in %@",NSBundle.mainBundle.bundleIdentifier);
}
- (void)onInactive:(NSNotification *)n { self.active=NO; self.clock.paused=YES; [self clearInputs]; [self disableTouchRepair]; self.overlayWindow.hidden=YES; }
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
- (void)clearInputs { [self.touch cancelAll]; [self.down removeAllObjects]; [self.tapDeadlines removeAllObjects]; self.waitNeutral=YES; self.rightPoint=CGPointZero; self.leftLastMove=0; self.rightLastMove=0; self.leftFilter=(GMStickFilter){0}; self.rightFilter=(GMStickFilter){0}; self.recoilState=(GMRecoil){0}; self.testPressed=NO; }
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
    [self disableTouchRepair];
    self.overlayWindow.hidden=YES;
    self.overlayWindow.mapperView=nil;
    self.overlayWindow.rootViewController=nil;
    self.overlayWindow=nil;
    [self.overlay removeFromSuperview]; self.overlay=nil;
}
- (void)attachTo:(UIWindow *)w {
    [self clearInputs]; [self save]; [self detachOverlay]; self.window=w; self.lastSize=w.bounds.size;
    self.selectedKey=nil; self.orientation=GMOrientation(w); self.profile=self.profiles[self.orientation] ?: GMDefaults(); self.profiles[self.orientation]=self.profile;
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
    if (repaired) { self.topRepairs++; NSLog(@"[GamepadMapper 1.0] restored overlay, level=%.1f, repairs=%lu",ow.windowLevel,(unsigned long)self.topRepairs); }
}
- (void)ensureTop {
    if (!self.active || self.filePicker) return;
    UIWindow *w=[self findWindow];
    if (!w) {
        if (self.overlayWindow) { [self clearInputs]; [self detachOverlay]; self.window=nil; }
        return;
    }
    if (w!=self.window || !self.overlayWindow || self.overlayWindow.windowScene!=w.windowScene || ![self.orientation isEqual:GMOrientation(w)]) {
        [self attachTo:w]; return;
    }
    [self syncTouchRepair]; [self repairTopFor:w];
}
- (void)save {
    if (!self.profilePath || !self.profile || !self.orientation) return;
    [self saveRecoilPreset];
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
    NSDictionary *payload=@{@"schema":@4,@"format":@"GamepadMapper",@"profiles":self.profiles?:@{}};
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
    BOOL want=self.active && !self.filePicker && !self.overlay.editing && !self.overlay.testing && [self touchRepairSelected] && !self.touchRepairUnavailable;
    if (want!=self.touchRepairActive) {
        [self clearInputs];
        BOOL ok=GMSetTouchRepairWindow(want?self.window:nil);
        self.touchRepairActive=want && ok;
        if (want && !ok) { self.touchRepairUnavailable=YES; self.note=@"当前系统无法修复触摸"; }
        [self.overlay refresh];
    } else if (changedSide && self.overlay.editing) [self.overlay refresh];
}
- (void)toggleTouchRepair {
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
- (void)slidersChanged { if (!self.overlay.editing) return; self.profile[@"deadzone"]=@(self.overlay.deadSlider.value); self.profile[@"sensitivity"]=@(self.overlay.sensitivitySlider.value); self.profile[@"radius"]=@(self.overlay.radiusSlider.value); self.profile[@"cameraRange"]=@(self.overlay.cameraRangeSlider.value); [self save]; [self.overlay refresh]; }
- (void)advancedChanged:(NSString *)key value:(double)value {
    if (!self.overlay.editing || !self.overlay.advancedSliders[key]) return;
    UISlider *slider=self.overlay.advancedSliders[key]; self.profile[key]=@(gm_clamp(value,slider.minimumValue,slider.maximumValue));
    [self save]; [self.overlay refresh];
}
- (void)toggleRecoil {
    self.profile[@"recoilOn"]=@(![self.profile[@"recoilOn"] boolValue]); self.recoilState=(GMRecoil){0};
    [self save]; [self.overlay refresh];
}
- (void)cycleFireKey {
    NSUInteger i=[GMFireKeys() indexOfObject:self.profile[@"fireKey"]?:@"RT"];
    self.profile[@"fireKey"]=GMFireKeys()[i==NSNotFound?0:(i+1)%GMFireKeys().count];
    self.recoilState=(GMRecoil){0}; [self save]; [self.overlay refresh];
}
- (void)saveRecoilPreset {
    NSMutableDictionary *presets=self.profile[@"recoilPresets"];
    if (![presets isKindOfClass:NSMutableDictionary.class]) { presets=[NSMutableDictionary new]; self.profile[@"recoilPresets"]=presets; }
    NSString *slot=[NSString stringWithFormat:@"%lu",(unsigned long)[self.profile[@"recoilSlot"] unsignedIntegerValue]];
    presets[slot]=GMRecoilPreset(self.profile);
}
- (void)cycleRecoilPreset {
    [self saveRecoilPreset];
    NSUInteger next=([self.profile[@"recoilSlot"] unsignedIntegerValue]+1)%3;
    self.profile[@"recoilSlot"]=@(next);
    NSString *slot=[NSString stringWithFormat:@"%lu",(unsigned long)next];
    [self.profile addEntriesFromDictionary:GMRecoilPreset(self.profile[@"recoilPresets"][slot])];
    self.recoilState=(GMRecoil){0}; [self save]; [self.overlay refresh];
}
- (void)flipRecoilDirection {
    self.profile[@"recoilReverse"]=@(![self.profile[@"recoilReverse"] boolValue]);
    [self save]; [self.overlay refresh];
}
- (BOOL)fireMappingReady {
    if (![self bindingOn:@"RS"] || ![self.profile[@"swipeRight"] boolValue]) return NO;
    NSString *fire=self.profile[@"fireKey"]?:@"RT"; NSDictionary *bindings=self.profile[@"bindings"];
    for (NSString *marker in bindings) if ([GMOwnerForMarker(marker) isEqual:fire] && [self bindingOn:marker] && [bindings[marker][@"mode"] isEqual:@"hold"]) return YES;
    return NO;
}
- (void)startTest { [self clearInputs]; [self.touch resetFailure]; self.testHits=0; self.testFrames=self.touch.sentFrames; self.overlay.editing=NO; self.overlay.testing=YES; [self syncTouchRepair]; [self.overlay refresh]; [self.overlay layoutIfNeeded]; }
- (void)stopTest { [self clearInputs]; [self writeDiagnostic]; self.overlay.testing=NO; self.overlay.editing=YES; self.overlay.panelCollapsed=NO; [self syncTouchRepair]; [self.overlay refresh]; }
- (void)recordHit { if (!self.inTestDispatch) return; self.testHits++; [self.overlay refresh]; }
- (void)writeDiagnostic {
    if (!self.profilePath) return;
    NSString *path=[[self.profilePath stringByDeletingPathExtension] stringByAppendingString:@"-diagnostic.txt"];
    NSString *report=[NSString stringWithFormat:@"GamepadMapper 1.0\nOS: %@\nBundle: %@\nController: %@\nTest dispatch frames: %lu\nConfirmed UIControl clicks: %lu\nOverlay checks: %lu\nOverlay repairs: %lu\nOverlay level: %.1f\nRight swipe rollovers: %lu\nRecoil frames: %lu\nLeft stick starts: %lu\nLeft stick releases: %lu\nLeft stick refreshes: %lu\nLeft stick begin misses: %lu\nTouch repair side: %@\nCurrent landscape side: %@\nTouch repair active: %@\nLast error: %@\n",UIDevice.currentDevice.systemVersion,NSBundle.mainBundle.bundleIdentifier,self.controller.vendorName ?: @"(none)",(unsigned long)(self.touch.sentFrames-self.testFrames),(unsigned long)self.testHits,(unsigned long)self.topChecks,(unsigned long)self.topRepairs,self.overlayWindow.windowLevel,(unsigned long)self.rightRollovers,(unsigned long)self.recoilFrames,(unsigned long)self.leftStarts,(unsigned long)self.leftEnds,(unsigned long)self.leftKeepalives,(unsigned long)self.leftBeginMisses,self.profile[@"touchFixSide"]?:@"off",GMLandscapeSide(self.window),self.touchRepairActive?@"YES":@"NO",self.touch.failure ?: @"(none)"];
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
- (void)handleLeftStick:(GMStickSample)sample now:(CFTimeInterval)now {
    NSString *key=@"LS";
    if (![self bindingOn:key] || !sample.active) {
        if ([self.touch has:key]) { [self.touch end:key]; self.leftEnds++; }
        self.leftLastMove=0;
        return;
    }
    CGPoint center=[self pointFor:key];
    CGRect bounds=self.window.bounds;
    if (![self.touch has:key]) {
        // Always begin at the configured center. Retry transient hit-test or slot failures.
        if ([self.touch begin:key at:center inWindow:self.window]) {
            self.leftStarts++; self.leftLastMove=0;
            if (![self.touch flush]) return;
        } else { self.leftBeginMisses++; return; }
    }
    double radius=MIN(bounds.size.width,bounds.size.height)*[self.profile[@"radius"] doubleValue];
    GMPoint o=gm_offset((GMPoint){center.x,center.y},sample.vector,radius);
    CGPoint target=GMClampPoint(CGPointMake(o.x,o.y),bounds);
    CFTimeInterval prior=self.leftLastMove;
    BOOL force=gm_stick_keepalive_due(now,prior);
    // Refresh a held contact without releasing it, changing its identity, or adding jitter.
    if ([self.touch move:key at:target force:force]) {
        self.leftLastMove=now;
        if (force && prior>0) self.leftKeepalives++;
    }
}
- (void)handleRightStick:(GMStickSample)sample dt:(double)dt now:(CFTimeInterval)now recoil:(double)recoil {
    NSString *key=@"RS"; GMPoint v=sample.vector;
    BOOL swipe=[self.profile[@"swipeRight"] boolValue];
    BOOL motion=gm_stick_active(v) || (swipe && fabs(recoil)>1e-10);
    if (![self bindingOn:key] || (!sample.active && !motion)) { [self.touch end:key]; self.rightLastMove=0; return; }
    CGPoint center=[self pointFor:key]; CGRect bounds=self.window.bounds;
    double radius=MIN(bounds.size.width,bounds.size.height)*[self.profile[@"rightRadius"] doubleValue];
    double vertical=[self.profile[@"rightVertical"] doubleValue];
    if (!swipe) {
        if (![self.touch has:key]) {
            if (![self.touch begin:key at:center inWindow:self.window] || ![self.touch flush]) return;
            self.rightLastMove=0;
        }
        GMPoint adjusted={v.x,v.y*vertical}; double length=hypot(adjusted.x,adjusted.y);
        if (length>1) { adjusted.x/=length; adjusted.y/=length; }
        GMPoint o=gm_offset((GMPoint){center.x,center.y},adjusted,radius);
        BOOL force=gm_stick_keepalive_due(now,self.rightLastMove);
        if ([self.touch move:key at:GMClampPoint(CGPointMake(o.x,o.y),bounds) force:force]) self.rightLastMove=now;
        return;
    }
    // Hysteresis retains an existing swipe at zero movement, never generates drift.
    if (!motion) return;
    // Relative camera: retain the old speed, but allow much longer strokes independently of joystick radius.
    // The mapped center remains the touch-down anchor, so re-seeding doesn't hit an unrelated control.
    double range=MIN(bounds.size.width,bounds.size.height)*[self.profile[@"cameraRange"] doubleValue];
    GMPoint anchor={center.x,center.y};
    GMRect limits=gm_camera_bounds(anchor,(GMRect){CGRectGetMinX(bounds)+2,CGRectGetMinY(bounds)+2,CGRectGetMaxX(bounds)-2,CGRectGetMaxY(bounds)-2},range);
    if (![self.touch has:key]) {
        if (![self.touch begin:key at:center inWindow:self.window]) return;
        self.rightPoint=center;
        if (![self.touch flush]) return; // deliver Began before sending Moved, even on the first input tick
    }
    GMPoint remaining=gm_camera_delta(v,radius,vertical,dt,recoil);
    // Two rollovers at most per input frame. Normally one long contact lasts around a second or more.
    for (NSUInteger roll=0;roll<=2;roll++) {
        GMPoint from={self.rightPoint.x,self.rightPoint.y};
        GMSwipeStep step=gm_swipe_step(from,remaining,limits);
        CGFloat travelled=hypot(step.next.x-from.x,step.next.y-from.y);
        self.rightPoint=CGPointMake(step.next.x,step.next.y);
        [self.touch move:key at:self.rightPoint force:step.clipped && travelled>0.0001];
        if (!step.clipped || hypot(step.remaining.x,step.remaining.y)<.001) break;
        // At the physical edge, re-anchor immediately inside this SAME display-link tick.
        // Flush any final movement first; then end old contact and begin a new one in order.
        if (roll==2 || (travelled<.001 && hypot(from.x-anchor.x,from.y-anchor.y)<.001)) break;
        if (![self.touch flush]) break;
        [self.touch end:key]; if (![self.touch flush]) break;
        if (![self.touch begin:key at:center inWindow:self.window]) break;
        self.rightPoint=center; self.rightRollovers++;
        if (![self.touch flush]) break;
        // Carry the clipped portion across the re-anchor; don't drop that frame's movement.
        remaining=step.remaining;
    }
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
    CFTimeInterval now=link.timestamp; double dt=self.lastTick?gm_clamp(now-self.lastTick,0,.05):gm_clamp(link.targetTimestamp-link.timestamp,1.0/120.0,1.0/30.0); self.lastTick=now;
    // Resolve the game window at input cadence, but stacking is independently checked every 3 seconds.
    UIWindow *w=self.window;
    if (![self isGameWindow:w] || !self.overlayWindow || self.overlayWindow.windowScene!=w.windowScene || ![self.orientation isEqual:GMOrientation(w)]) {
        [self ensureTop]; w=self.window;
    }
    if (!w || !self.overlayWindow) return;
    [self syncTouchRepair]; // before controller detection; works without gamepad
    if (!CGSizeEqualToSize(w.bounds.size,self.lastSize)) { [self clearInputs]; self.lastSize=w.bounds.size; [self repairTopFor:w]; [self.overlay refresh]; }
    GCController *c=nil; for (GCController *candidate in GCController.controllers) if (candidate.extendedGamepad) { if (candidate==self.controller) { c=candidate; break; } if (!c) c=candidate; }
    if (c!=self.controller) { [self clearInputs]; self.controller=c; [self.overlay refresh]; }
    if (now-self.lastStatus>.4) { self.lastStatus=now; if (self.overlay.editing || self.overlay.testing) [self.overlay refresh]; }
    if (!c) return;
    GCExtendedGamepad *p=c.extendedGamepad;
    if (!p) return;
    NSDictionary *buttons=[self buttons:p];
    double outer=[self.profile[@"outer"] doubleValue], smoothing=[self.profile[@"smoothing"] doubleValue];
    GMStickFilter lf=self.leftFilter, rf=self.rightFilter;
    GMStickSample ls=gm_stick_advanced(&lf,p.leftThumbstick.xAxis.value,p.leftThumbstick.yAxis.value,[self.profile[@"deadzone"] doubleValue],outer,[self.profile[@"sensitivity"] doubleValue],[self.profile[@"leftPower"] doubleValue],smoothing,dt);
    GMStickSample rs=gm_stick_advanced(&rf,p.rightThumbstick.xAxis.value,p.rightThumbstick.yAxis.value,[self.profile[@"rightDeadzone"] doubleValue],outer,[self.profile[@"rightSensitivity"] doubleValue],[self.profile[@"rightPower"] doubleValue],smoothing,dt);
    self.leftFilter=lf; self.rightFilter=rf;
    if (self.waitNeutral) { if ([buttons.allValues containsObject:@YES] || ls.active || rs.active) return; self.waitNeutral=NO; }
    [self expireTaps:now];
    if (self.overlay.testing) {
        BOOL pressed=p.buttonA.isPressed;
        if (pressed && !self.testPressed) { CGPoint center=[self.overlay.testTarget convertPoint:CGPointMake(self.overlay.testTarget.bounds.size.width/2,self.overlay.testTarget.bounds.size.height/2) toView:self.overlayWindow]; [self startContact:@"TEST" point:center window:self.overlayWindow mode:([self.profile[@"bindings"][@"A"][@"mode"] isEqual:@"fast"]?@"fast":@"tap") time:now]; }
        self.testPressed=pressed; self.inTestDispatch=YES; [self.touch flush]; self.inTestDispatch=NO; return;
    }
    if (self.overlay.editing || !self.enabled || self.touch.failure) return;
    NSDictionary *bindings=self.profile[@"bindings"];
    for (NSString *k in buttons) {
        BOOL pressed=[buttons[k] boolValue]; BOOL was=[self.down[k] boolValue]; self.down[k]=@(pressed);
        if (pressed==was) continue;
        // Every marker for the same physical key gets its own independent touch identity.
        for (NSString *marker in bindings) {
            if (![GMOwnerForMarker(marker) isEqualToString:k]) continue;
            NSString *mode=bindings[marker][@"mode"];
            if (pressed && [self bindingOn:marker]) [self startContact:marker point:[self pointFor:marker] window:w mode:mode time:now];
            else if (!pressed && [mode isEqual:@"hold"]) [self.touch end:marker];
        }
    }
    NSString *fire=self.profile[@"fireKey"]?:@"RT";
    BOOL firing=NO;
    if ([self.profile[@"recoilOn"] boolValue] && [self bindingOn:@"RS"] &&
        [self.profile[@"swipeRight"] boolValue] && [buttons[fire] boolValue]) {
        // Require a real mapped hold contact rather than blindly compensating a button press.
        for (NSString *marker in bindings) if ([GMOwnerForMarker(marker) isEqual:fire] &&
            [bindings[marker][@"mode"] isEqual:@"hold"] && [self bindingOn:marker] && [self.touch has:marker]) {firing=YES;break;}
    }
    GMRecoil rc=self.recoilState;
    double amount=gm_recoil_delta(&rc,firing,now,dt,[self.profile[@"recoilDelay"] doubleValue],
        MIN(w.bounds.size.width,w.bounds.size.height)*[self.profile[@"recoilStrength"] doubleValue],[self.profile[@"recoilReverse"] boolValue]);
    self.recoilState=rc;
    if (fabs(amount)>1e-10) self.recoilFrames++;
    [self handleLeftStick:ls now:now]; [self handleRightStick:rs dt:dt now:now recoil:amount];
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
