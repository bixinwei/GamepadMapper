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
static UIColor *GMAccent(void) { return [UIColor colorWithRed:0.16 green:0.90 blue:0.98 alpha:1]; }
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
@interface GMOverlay : UIView <UIGestureRecognizerDelegate>
@property(nonatomic,weak) GMMapper *mapper;
@property(nonatomic,strong) UIButton *bubble;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) UIButton *enableButton;
@property(nonatomic,strong) UIButton *addButton;
@property(nonatomic,strong) UIButton *moreButton;
@property(nonatomic,strong) UIButton *saveButton;
@property(nonatomic,strong) UIButton *collapseButton;
@property(nonatomic,strong) UIView *palette;
@property(nonatomic,strong) UIView *morePanel;
@property(nonatomic,strong) UIView *inspector;
@property(nonatomic,strong) UILabel *paletteLabel;
@property(nonatomic,strong) NSArray<UIButton *> *paletteKeys;
@property(nonatomic,strong) NSArray<UIButton *> *moreActions;
@property(nonatomic,strong) UIButton *touchRepairButton;
@property(nonatomic,strong) UIButton *resetButton;
@property(nonatomic,strong) UILabel *selectionLabel;
@property(nonatomic,strong) UIButton *selectedDelete;
@property(nonatomic,strong) UIButton *dismissInspector;
@property(nonatomic,strong) NSArray<UIButton *> *modeButtons;
@property(nonatomic,strong) NSArray<UIButton *> *rightModeButtons;
@property(nonatomic,strong) UIButton *trashTarget;
@property(nonatomic,strong) UIView *rangePreview;
@property(nonatomic,strong) NSMutableDictionary<NSString *,UISlider *> *advancedSliders;
@property(nonatomic,strong) NSMutableDictionary<NSString *,UILabel *> *advancedLabels;
@property(nonatomic) BOOL paletteOpen;
@property(nonatomic) BOOL moreOpen;
@property(nonatomic) BOOL inspectorOpen;
@property(nonatomic) BOOL dragging;
@property(nonatomic,copy) NSString *pinchStick;
@property(nonatomic) CGFloat pinchRadius;
@property(nonatomic) BOOL resetArmed;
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
- (void)closeSubpanels;
- (void)onStickPinch:(UIPinchGestureRecognizer *)pinch;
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
@property(nonatomic) GMPoint rightCarry;
@property(nonatomic) double rightRequestedDistance;
@property(nonatomic) double rightDeliveredDistance;
@property(nonatomic) NSUInteger rightNoProgressFrames;
@property(nonatomic) GMStickFilter leftFilter;
@property(nonatomic) GMStickFilter rightFilter;
@property(nonatomic) CFTimeInterval rightLastMove;
@property(nonatomic) unsigned long long inputFrame;
@property(nonatomic) unsigned long long inputEpoch;
@property(nonatomic) unsigned long long leftBeganFrame;
@property(nonatomic) unsigned long long rightBeganFrame;
@property(nonatomic) BOOL rightPacePending;
@property(nonatomic) BOOL rightRelayContact;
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
- (void)addMapping:(NSString *)key;
- (void)setSelectedMode:(NSString *)mode;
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
- (NSString *)statusText;
@end

static UIButton *GMButton(NSString *title,id target,SEL action) {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; b.titleLabel.adjustsFontSizeToFitWidth=YES; b.titleLabel.minimumScaleFactor=.7;
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; b.backgroundColor=[UIColor colorWithRed:.17 green:.22 blue:.29 alpha:1];
    b.layer.cornerRadius=9; if(action) [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
static void GMSetIcon(UIButton *button, NSString *symbol, NSString *label) {
    UIImageSymbolConfiguration *size=[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:size] forState:UIControlStateNormal];
    [button setTitle:nil forState:UIControlStateNormal];
    button.tintColor=GMAccent();
    button.accessibilityLabel=label;
}
static NSArray<NSString *> *GMLeftOptions(void) { return @[@"deadzone",@"sensitivity",@"radius",@"leftPower",@"leftMin",@"outer",@"smoothing"]; }
static NSArray<NSString *> *GMRightOptions(void) { return @[@"rightDeadzone",@"rightSensitivity",@"rightRadius",@"rightPower",@"rightVertical",@"rightOuter",@"rightSmoothing"]; }
static NSArray<NSString *> *GMExtraRightOptions(void) { return @[@"rightDeadzone",@"rightSensitivity",@"rightRadius",@"rightPower",@"rightVertical",@"rightOuter",@"rightSmoothing",@"rightMin"]; }
static NSDictionary *GMOptionRanges(void) { return @{
    @"deadzone":@[@.03,@.5],@"sensitivity":@[@.3,@2.5],@"radius":@[@.04,@.25],@"leftPower":@[@.5,@3],@"leftMin":@[@0,@.5],
    @"outer":@[@.8,@1],@"smoothing":@[@0,@45],@"rightDeadzone":@[@.03,@.5],@"rightSensitivity":@[@.3,@2.5],@"rightRadius":@[@.04,@.25],
    @"rightPower":@[@.5,@3],@"rightVertical":@[@.4,@2],@"rightOuter":@[@.8,@1],@"rightSmoothing":@[@0,@45],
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

static UIView *GMEditorCard(void) {
    UIView *v=[UIView new]; v.backgroundColor=[UIColor colorWithRed:.10 green:.11 blue:.14 alpha:.97];
    v.layer.cornerRadius=12; v.layer.borderWidth=1; v.layer.borderColor=[UIColor colorWithWhite:1 alpha:.12].CGColor;
    v.hidden=YES; return v;
}
static void GMButtonHighlight(UIButton *b, BOOL selected) {
    b.backgroundColor=selected?[GMAccent() colorWithAlphaComponent:.20]:[UIColor colorWithRed:.17 green:.19 blue:.23 alpha:1];
    [b setTitleColor:selected?GMAccent():UIColor.whiteColor forState:UIControlStateNormal];
}
static void GMButtonRow(NSArray<UIButton *> *buttons, CGRect rect, NSUInteger columns, CGFloat spacing) {
    if (!columns) return;
    NSUInteger rows=(buttons.count+columns-1)/columns;
    CGFloat bw=(rect.size.width-spacing*(columns-1))/columns,bh=(rect.size.height-spacing*(rows-1))/MAX(rows,1);
    for(NSUInteger i=0;i<buttons.count;i++) buttons[i].frame=CGRectMake(rect.origin.x+(i%columns)*(bw+spacing),rect.origin.y+(i/columns)*(bh+spacing),bw,bh);
}
@implementation GMOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.backgroundColor=UIColor.clearColor; self.multipleTouchEnabled=YES;
    _markers=[NSMutableDictionary new];
    _bubble=GMButton(nil,self,@selector(onBubble)); _bubble.backgroundColor=[UIColor colorWithRed:.10 green:.11 blue:.14 alpha:.92];
    GMSetIcon(_bubble,@"gamecontroller",@"手柄映射");
    _bubble.layer.borderWidth=1; _bubble.layer.borderColor=GMAccent().CGColor; [self addSubview:_bubble];
    UIPanGestureRecognizer *bubblePan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onBubblePan:)];
    bubblePan.cancelsTouchesInView=YES; [_bubble addGestureRecognizer:bubblePan];

    _panel=GMEditorCard(); _panel.accessibilityIdentifier=@"gm.editor.toolbar"; [self addSubview:_panel];
    _status=GMLabel(11); _status.adjustsFontSizeToFitWidth=YES; _status.minimumScaleFactor=.75; [_panel addSubview:_status];
    _enableButton=GMButton(@"映射关闭",self,@selector(onEnable)); [_panel addSubview:_enableButton];
    _addButton=GMButton(nil,self,@selector(onPalette)); GMSetIcon(_addButton,@"plus.circle",@"添加按键"); [_panel addSubview:_addButton];
    _moreButton=GMButton(nil,self,@selector(onMore)); GMSetIcon(_moreButton,@"gearshape",@"映射设置"); [_panel addSubview:_moreButton];
    _collapseButton=GMButton(nil,self,@selector(onCollapse)); GMSetIcon(_collapseButton,@"minus.circle",@"收起面板"); [_panel addSubview:_collapseButton];
    _saveButton=GMButton(@"应用",self,@selector(onClose)); [_panel addSubview:_saveButton];
    _trashTarget=GMButton(@"拖到此处删除",self,NULL); _trashTarget.backgroundColor=[UIColor colorWithRed:.55 green:.16 blue:.19 alpha:1];
    _trashTarget.userInteractionEnabled=NO; _trashTarget.hidden=YES; [_panel addSubview:_trashTarget];

    _palette=GMEditorCard(); _palette.accessibilityIdentifier=@"gm.editor.keys"; [self addSubview:_palette];
    _paletteLabel=GMLabel(11); _paletteLabel.text=@"选择手柄按键 · ABXY 可添加多个点"; [_palette addSubview:_paletteLabel];
    NSMutableArray *keyButtons=[NSMutableArray new];
    for(NSString *key in GMKeys()) {
        UIButton *button=GMButton(key,self,@selector(onAddKey:)); button.accessibilityIdentifier=[@"gm.add." stringByAppendingString:key];
        [_palette addSubview:button]; [keyButtons addObject:button];
    }
    _paletteKeys=keyButtons;

    _morePanel=GMEditorCard(); _morePanel.accessibilityIdentifier=@"gm.editor.more"; [self addSubview:_morePanel];
    UIButton *import=GMButton(@"导入方案",self,@selector(onImport)), *export=GMButton(@"导出方案",self,@selector(onExport));
    UIButton *paste=GMButton(@"粘贴导入",self,@selector(onPaste));
    _touchRepairButton=GMButton(@"触摸修复",self,@selector(onTouchRepair));
    UIButton *test=GMButton(@"多点自检",self,@selector(onTest)), *calibrate=GMButton(@"摇杆归中",self,@selector(onCalibrate));
    _resetButton=GMButton(@"重置方案",self,@selector(onReset));
    _moreActions=@[import,export,paste,_touchRepairButton,test,calibrate,_resetButton];
    for(UIButton *button in _moreActions) [_morePanel addSubview:button];

    _inspector=GMEditorCard(); _inspector.accessibilityIdentifier=@"gm.editor.properties"; [self addSubview:_inspector];
    _selectionLabel=GMLabel(14); [_inspector addSubview:_selectionLabel];
    _selectedDelete=GMButton(@"删除",self,@selector(onSelectedDelete)); [_inspector addSubview:_selectedDelete];
    GMSetIcon(_selectedDelete,@"trash",@"删除选中按键"); _selectedDelete.tintColor=UIColor.systemRedColor;
    _dismissInspector=GMButton(@"完成",self,@selector(onDismissInspector)); [_inspector addSubview:_dismissInspector];
    NSMutableArray *modes=[NSMutableArray new];
    for(NSString *title in @[@"点按",@"长按",@"极速点按"]) {
        UIButton *button=GMButton(title,self,@selector(onMode:)); button.tag=401+modes.count;
        [_inspector addSubview:button]; [modes addObject:button];
    }
    _modeButtons=modes;
    NSMutableArray *rightModes=[NSMutableArray new];
    for(NSString *title in @[@"虚拟摇杆",@"滑屏视角"]) {
        UIButton *button=GMButton(title,self,@selector(onRightMode:)); button.tag=411+rightModes.count;
        [_inspector addSubview:button]; [rightModes addObject:button];
    }
    _rightModeButtons=rightModes;
    _advancedSliders=[NSMutableDictionary new]; _advancedLabels=[NSMutableDictionary new];
    NSDictionary *ranges=GMOptionRanges();
    for(NSString *key in @[@"radius",@"sensitivity",@"rightRadius",@"rightSensitivity"]) {
        UILabel *label=GMLabel(11); [_inspector addSubview:label]; _advancedLabels[key]=label;
        UISlider *slider=[UISlider new]; slider.minimumValue=[ranges[key][0] floatValue]; slider.maximumValue=[ranges[key][1] floatValue];
        slider.minimumTrackTintColor=GMAccent(); slider.accessibilityIdentifier=[@"gm.adjust." stringByAppendingString:key];
        [slider addTarget:self action:@selector(onAdvancedSlider:) forControlEvents:UIControlEventValueChanged];
        [_inspector addSubview:slider]; _advancedSliders[key]=slider;
    }
    _rangePreview=[UIView new]; _rangePreview.userInteractionEnabled=NO; _rangePreview.layer.borderWidth=1.5;
    _rangePreview.layer.borderColor=GMAccent().CGColor; _rangePreview.backgroundColor=[GMAccent() colorWithAlphaComponent:.05];
    _rangePreview.hidden=YES; [self insertSubview:_rangePreview belowSubview:_panel];
    UIPinchGestureRecognizer *resize=[[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(onStickPinch:)];
    resize.delegate=self;
    [self addGestureRecognizer:resize];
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
        UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
        pan.maximumNumberOfTouches=1;
        [m addGestureRecognizer:pan];
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onMarkerTap:)]; [tap requireGestureRecognizerToFail:pan]; [m addGestureRecognizer:tap];
        m.hidden=YES; self.markers[k]=m; [self insertSubview:m belowSubview:self.panel];
    }
}
- (void)onBubblePan:(UIPanGestureRecognizer *)pan {
    if (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged || pan.state==UIGestureRecognizerStateEnded) {
        [self.mapper moveBubble:[pan locationInView:self] save:pan.state==UIGestureRecognizerStateEnded];
    }
}
- (void)closeSubpanels {
    self.paletteOpen=NO; self.moreOpen=NO; self.inspectorOpen=NO; self.resetArmed=NO;
}
- (void)onPalette { BOOL next=!self.paletteOpen; [self closeSubpanels]; self.paletteOpen=next; [self refresh]; }
- (void)onMore { BOOL next=!self.moreOpen; [self closeSubpanels]; self.moreOpen=next; [self refresh]; }
- (void)onAddKey:(UIButton *)sender {
    NSUInteger i=[self.paletteKeys indexOfObject:sender]; if(i>=GMKeys().count) return;
    [self closeSubpanels]; [self.mapper addMapping:GMKeys()[i]]; [self refresh];
}
- (void)onSelectedDelete { [self closeSubpanels]; [self.mapper deleteSelected]; }
- (void)onDismissInspector { self.inspectorOpen=NO; [self refresh]; }
- (void)onMode:(UIButton *)sender {
    NSInteger i=sender.tag-401; if(i>=0 && i<3) [self.mapper setSelectedMode:@[@"tap",@"hold",@"fast"][i]];
}
- (void)onRightMode:(UIButton *)sender {
    if((sender.tag==412)!=[self.mapper.profile[@"swipeRight"] boolValue]) [self.mapper flipRightMode];
}
- (void)onExport { [self.mapper exportProfile]; }
- (void)onImport { [self closeSubpanels]; [self.mapper importProfileFile]; [self refresh]; }
- (void)onPaste { [self closeSubpanels]; [self.mapper importClipboard]; }
- (void)onAdvancedSlider:(UISlider *)sender {
    for(NSString *key in self.advancedSliders) if(self.advancedSliders[key]==sender) {
        [self.mapper advancedChanged:key value:sender.value]; break;
    }
}
- (void)onBubble { if(self.editing) { self.panelCollapsed=NO; [self refresh]; } else [self.mapper toggleEditor]; }
- (void)onClose { [self closeSubpanels]; [self.mapper toggleEditor]; }
- (void)onCollapse { [self closeSubpanels]; self.panelCollapsed=YES; [self refresh]; }
- (void)onEnable { [self.mapper toggleEnabled]; }
- (void)onTest { [self closeSubpanels]; [self.mapper startTest]; }
- (void)onCalibrate { [self closeSubpanels]; [self.mapper requestCalibration]; }
- (void)onTouchRepair { [self.mapper toggleTouchRepair]; }
- (void)onReset {
    if(!self.resetArmed) { self.resetArmed=YES; [self refresh]; return; }
    [self closeSubpanels]; [self.mapper resetProfile];
}
- (void)onExitTest { [self.mapper stopTest]; }
- (void)onHit { [self.mapper recordHit]; }
- (NSString *)stickNearPinch:(UIPinchGestureRecognizer *)pinch {
    if(pinch.numberOfTouches<2)return nil;
    CGPoint mid=[pinch locationInView:self];
    NSString *best=nil;
    CGFloat nearest=CGFLOAT_MAX;
    for(NSString *key in @[@"LS",@"RS"]) {
        GMMarker *marker=self.markers[key];
        if(!marker||marker.hidden)continue;
        CGFloat distance=hypot(mid.x-marker.center.x,mid.y-marker.center.y);
        if(distance<nearest&&distance<=38) { best=key; nearest=distance; }
    }
    return best;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return self.editing&&!self.testing&&!self.dragging&&
        [self stickNearPinch:(UIPinchGestureRecognizer *)gesture]!=nil;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    return ([a isKindOfClass:UIPinchGestureRecognizer.class]&&[b isKindOfClass:UIPanGestureRecognizer.class])||
           ([b isKindOfClass:UIPinchGestureRecognizer.class]&&[a isKindOfClass:UIPanGestureRecognizer.class]);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UIView *view=touch.view;
    return self.editing&&(view==self||[view isKindOfClass:GMMarker.class]);
}
- (NSString *)rangeKeyForStick:(NSString *)key {
    if([key isEqual:@"LS"])return @"radius";
    return [self.mapper.profile[@"swipeRight"] boolValue]?@"cameraRange":@"rightRadius";
}
- (double)rangeFractionForStick:(NSString *)key {
    NSString *setting=[self rangeKeyForStick:key];
    return [(self.mapper.profile[setting] ?: @.55) doubleValue];
}
- (void)onStickPinch:(UIPinchGestureRecognizer *)pinch {
    if(pinch.state==UIGestureRecognizerStateBegan) {
        self.pinchStick=[self stickNearPinch:pinch];
        if(!self.pinchStick)return;
        self.pinchRadius=[self rangeFractionForStick:self.pinchStick];
        [self closeSubpanels];
        self.panelCollapsed=NO;
        self.inspectorOpen=YES;
        [self.mapper selectMarker:self.pinchStick];
    }
    if(!self.pinchStick)return;
    if(pinch.state==UIGestureRecognizerStateChanged||pinch.state==UIGestureRecognizerStateEnded) {
        NSString *setting=[self rangeKeyForStick:self.pinchStick];
        double maximum=[setting isEqual:@"cameraRange"]?.90:.25;
        self.mapper.profile[setting]=@(gm_clamp(self.pinchRadius*pinch.scale,.04,maximum));
        [self refresh];
        [self layoutIfNeeded];
    }
    if(pinch.state==UIGestureRecognizerStateEnded||pinch.state==UIGestureRecognizerStateCancelled) {
        self.pinchStick=nil;
        [self.mapper save];
        [self refresh];
    }
}
- (void)onPan:(UIPanGestureRecognizer *)pan {
    if(self.pinchStick)return;
    GMMarker *m=(GMMarker *)pan.view;
    UIGestureRecognizerState state=pan.state;
    if(state==UIGestureRecognizerStateBegan) {
        [self closeSubpanels]; self.dragging=YES; [self.mapper selectMarker:m.keyName]; [self layoutIfNeeded];
    }
    if(state==UIGestureRecognizerStateBegan||state==UIGestureRecognizerStateChanged||state==UIGestureRecognizerStateEnded) {
        CGPoint point=[pan locationInView:self];
        BOOL trash=!self.panelCollapsed && CGRectContainsPoint([self.trashTarget convertRect:self.trashTarget.bounds toView:self],point);
        self.trashTarget.alpha=trash?1:.75;
        if(!trash) [self.mapper marker:m.keyName moved:point];
        if(state==UIGestureRecognizerStateEnded) { self.dragging=NO; if(trash) [self.mapper deleteSelected]; else [self.mapper save]; [self refresh]; }
    } else if(state==UIGestureRecognizerStateCancelled||state==UIGestureRecognizerStateFailed) {
        self.dragging=NO; [self.mapper save]; [self refresh];
    }
}
- (void)onMarkerTap:(UITapGestureRecognizer *)tap {
    [self closeSubpanels]; self.panelCollapsed=NO; self.inspectorOpen=YES;
    [self.mapper selectMarker:((GMMarker *)tap.view).keyName];
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event {
    if(self.hidden||self.alpha<.01||!self.userInteractionEnabled) return nil;
    UIView *hit=[super hitTest:p withEvent:event]; return (!self.editing&&!self.testing&&hit==self)?nil:hit;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width,h=self.bounds.size.height; UIEdgeInsets safe=self.safeAreaInsets;
    CGFloat bx=gm_clamp(w*[self.mapper.profile[@"bubbleX"] doubleValue],safe.left+23,MAX(safe.left+23,w-safe.right-23));
    CGFloat by=gm_clamp(h*[self.mapper.profile[@"bubbleY"] doubleValue],safe.top+18,MAX(safe.top+18,h-safe.bottom-18));
    _bubble.frame=CGRectMake(bx-17,by-17,34,34);
    _bubble.layer.cornerRadius=17;
    CGFloat panelW=MIN(MAX(0,w-safe.left-safe.right-12),420), x=safe.left+(w-safe.left-safe.right-panelW)/2;
    _panel.frame=CGRectMake(x,safe.top+6,panelW,64);
    CGFloat actionW=MIN(42,panelW*.13), gutter=5, leading=7, applyW=MIN(68,panelW*.20);
    CGFloat applyX=panelW-leading-applyW;
    CGFloat controlsX=applyX-2*gutter-3*actionW-9;
    _enableButton.frame=CGRectMake(leading,6,MAX(0,controlsX-leading-7),34);
    GMButtonRow(@[_addButton,_moreButton,_collapseButton],CGRectMake(controlsX,6,3*actionW+2*gutter,34),3,gutter);
    _saveButton.frame=CGRectMake(applyX,6,applyW,34);
    _status.frame=CGRectMake(10,42,panelW-20,16);
    _trashTarget.frame=CGRectMake(6,6,panelW-12,52);
    _palette.frame=CGRectMake(x,CGRectGetMaxY(_panel.frame)+5,panelW,134);
    _paletteLabel.frame=CGRectMake(9,5,panelW-18,20);
    GMButtonRow(_paletteKeys,CGRectMake(6,29,panelW-12,99),6,5);
    _morePanel.frame=CGRectMake(x,CGRectGetMaxY(_panel.frame)+5,panelW,114);
    GMButtonRow(_moreActions,CGRectMake(6,6,panelW-12,102),4,5);

    NSString *selected=self.mapper.selectedKey;
    BOOL ls=[selected isEqual:@"LS"],rs=[selected isEqual:@"RS"],stick=ls||rs;
    CGFloat insH=rs?152:ls?113:84;
    _inspector.frame=CGRectMake(x,MAX(CGRectGetMaxY(_panel.frame)+5,h-safe.bottom-insH-6),panelW,insH);
    _selectionLabel.frame=CGRectMake(12,4,panelW-140,32);
    _selectedDelete.frame=CGRectMake(panelW-122,6,54,28);
    _dismissInspector.frame=CGRectMake(panelW-63,6,57,28);
    GMButtonRow(_modeButtons,CGRectMake(6,40,panelW-12,37),3,5);
    GMButtonRow(_rightModeButtons,CGRectMake(6,40,panelW-12,32),2,5);
    NSArray *keys=ls?@[@"radius",@"sensitivity"]:@[@"rightRadius",@"rightSensitivity"];
    CGFloat rowY=rs?78:40;
    for(NSUInteger i=0;i<keys.count;i++) {
        NSString *k=keys[i]; CGFloat yy=rowY+i*32;
        _advancedLabels[k].frame=CGRectMake(12,yy,110,30);
        _advancedSliders[k].frame=CGRectMake(125,yy,panelW-139,30);
    }

    if(stick) {
        CGPoint cp=[self.mapper markerPointFor:selected]; CGRect gb=GMGameBounds(self.mapper.window);
        CGFloat shortSide=MIN(gb.size.width,gb.size.height);
        CGFloat rad=shortSide*[self rangeFractionForStick:selected];
        _rangePreview.frame=CGRectMake(cp.x-rad,cp.y-rad,rad*2,rad*2);
        _rangePreview.layer.cornerRadius=rad;
        CGRect visible=CGRectInset(gb,2,2);
        if(self.mapper.overlayWindow) {
            CGRect inWindow=[self.mapper.window convertRect:visible toWindow:self.mapper.overlayWindow];
            visible=[self convertRect:inWindow fromView:self.mapper.overlayWindow];
        }
        CAShapeLayer *clip=[CAShapeLayer layer];
        clip.frame=_rangePreview.bounds;
        clip.path=[UIBezierPath bezierPathWithRect:[_rangePreview convertRect:visible fromView:self]].CGPath;
        _rangePreview.layer.mask=clip;
    }
    for(NSString *k in _markers) {
        GMMarker *m=_markers[k]; CGFloat size=GMStickKey(k)?54:42;
        m.bounds=CGRectMake(0,0,size,size); m.center=[self.mapper markerPointFor:k]; m.layer.cornerRadius=size/2;
    }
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
    [self syncMarkers]; BOOL open=self.editing&&!self.panelCollapsed;
    _panel.hidden=!open; _bubble.hidden=self.testing||open;
    _bubble.accessibilityLabel=self.editing?@"展开映射面板":@"手柄映射";
    if(!_bubble.hidden) [self bringSubviewToFront:_bubble];
    _palette.hidden=!open||!self.paletteOpen||self.dragging;
    _morePanel.hidden=!open||!self.moreOpen||self.dragging;
    NSString *selected=self.mapper.selectedKey;
    NSDictionary *binding=selected?self.mapper.profile[@"bindings"][selected]:nil;
    BOOL active=[binding[@"on"] boolValue], ls=[selected isEqual:@"LS"], rs=[selected isEqual:@"RS"];
    _inspector.hidden=!open||!self.inspectorOpen||!active||self.dragging;
    _trashTarget.hidden=!open||!self.dragging;
    for(UIView *v in @[_status,_enableButton,_addButton,_moreButton,_collapseButton,_saveButton]) v.hidden=self.dragging;
    _testTarget.hidden=!self.testing; _testLS.hidden=!self.testing; _testRS.hidden=!self.testing; _testResult.hidden=!self.testing; _exitTest.hidden=!self.testing;
    [_enableButton setTitle:self.mapper.enabled?@"映射开启":@"映射关闭" forState:UIControlStateNormal]; GMButtonHighlight(_enableButton,self.mapper.enabled);
    GMButtonHighlight(_addButton,self.paletteOpen); GMButtonHighlight(_moreButton,self.moreOpen);
    _saveButton.backgroundColor=[UIColor colorWithRed:.12 green:.69 blue:.43 alpha:1];
    [_saveButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _status.text=[self.mapper statusText];
    for(NSUInteger i=0;i<_paletteKeys.count;i++) GMButtonHighlight(_paletteKeys[i],[self.mapper bindingOn:GMKeys()[i]]);
    BOOL fix=[self.mapper touchRepairSelected];
    _touchRepairButton.enabled=[self.mapper.orientation isEqual:@"landscape"];
    [_touchRepairButton setTitle:fix?@"触摸修复:开":@"触摸修复" forState:UIControlStateNormal]; GMButtonHighlight(_touchRepairButton,fix);
    [_resetButton setTitle:self.resetArmed?@"再次点击重置":@"重置方案" forState:UIControlStateNormal];
    _selectionLabel.text=ls?@"左摇杆":rs?@"右摇杆":selected?[NSString stringWithFormat:@"%@ · 按键属性",selected]:@"";
    for(NSUInteger i=0;i<_modeButtons.count;i++) {
        UIButton *b=_modeButtons[i]; b.hidden=ls||rs; GMButtonHighlight(b,[binding[@"mode"] isEqual:@[@"tap",@"hold",@"fast"][i]]);
    }
    BOOL swipe=[self.mapper.profile[@"swipeRight"] boolValue];
    for(NSUInteger i=0;i<_rightModeButtons.count;i++) { _rightModeButtons[i].hidden=!rs; GMButtonHighlight(_rightModeButtons[i],swipe==(i==1)); }
    for(NSString *k in _advancedSliders) {
        BOOL isRight=[k hasPrefix:@"right"], show=(ls&&!isRight)||(rs&&isRight);
        UISlider *slider=_advancedSliders[k]; slider.hidden=!show;
        double v=[self.mapper.profile[k] doubleValue]; if(!slider.tracking) slider.value=v;
        UILabel *label=_advancedLabels[k]; label.hidden=!show;
        BOOL radius=[k.lowercaseString hasSuffix:@"radius"];
        label.text=radius?[NSString stringWithFormat:@"%@ %.0f%%",rs&&swipe?@"滑动速度":@"范围",v*100]:[NSString stringWithFormat:@"灵敏度 %.0f%%",v*100];
    }
    _rangePreview.hidden=!self.editing||!active||!(ls||rs)||(!self.inspectorOpen&&!self.pinchStick);
    for(NSString *k in self.markers) {
        GMMarker *m=self.markers[k]; BOOL on=[self.mapper bindingOn:k], chosen=[k isEqual:selected];
        m.hidden=!self.editing||!on;
        m.backgroundColor=chosen?[UIColor colorWithRed:.06 green:.49 blue:.43 alpha:.95]:[UIColor colorWithRed:.08 green:.16 blue:.22 alpha:.82];
        m.layer.borderColor=chosen?GMAccent().CGColor:[UIColor colorWithWhite:1 alpha:.82].CGColor;
        m.layer.borderWidth=chosen?3:1.5;
        if(chosen) [self insertSubview:m belowSubview:_panel];
    }
    _testResult.text=[NSString stringWithFormat:@"多点触摸自检 · 同时操作 LS / RS / A\nA 实际点击：%lu · 事件帧：%lu\n%@",(unsigned long)self.mapper.testHits,(unsigned long)(self.mapper.touch.sentFrames-self.mapper.testFrames),[self.mapper statusText]];
    if(!CGRectIsEmpty(self.bounds)) [self setNeedsLayout];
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
    self.touch=[GMTouchEngine new]; self.down=[NSMutableDictionary new]; self.tapDeadlines=[NSMutableDictionary new]; self.waitNeutral=YES; self.note=@"添加按键后拖动定位";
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
    NSLog(@"[GamepadMapper 2.0] loaded in %@",NSBundle.mainBundle.bundleIdentifier);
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
- (void)clearInputs { self.inputEpoch++; self.calibrationStart=0; [self.touch cancelAll]; [self.down removeAllObjects]; [self.tapDeadlines removeAllObjects]; self.waitNeutral=YES; self.rightPoint=CGPointZero; self.rightCarry=(GMPoint){0}; self.leftLastMove=0; self.rightLastMove=0; self.leftFilter=(GMStickFilter){0}; self.rightFilter=(GMStickFilter){0}; self.rightPacePending=NO; self.rightRelayContact=NO; self.leftBeganFrame=0; self.rightBeganFrame=0; self.testPressed=NO; }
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
    if (repaired) { self.topRepairs++; NSLog(@"[GamepadMapper 2.0] restored overlay, level=%.1f, repairs=%lu",ow.windowLevel,(unsigned long)self.topRepairs); }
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
- (void)addMapping:(NSString *)key {
    if(![GMKeys() containsObject:key]) return;
    NSMutableDictionary *b=self.profile[@"bindings"][key];
    if([b[@"on"] boolValue] && [GMFaceKeys() containsObject:key]) { [self addFacePoint:key]; return; }
    b[@"on"]=@YES; self.selectedKey=key; self.note=[NSString stringWithFormat:@"%@ · 拖动到游戏按键",key];
    [self save]; [self.overlay refresh];
}
- (void)deleteSelected {
    NSString *key=self.selectedKey; if(!key) return;
    if([GMKeys() containsObject:key]) self.profile[@"bindings"][key][@"on"]=@NO;
    else [self.profile[@"bindings"] removeObjectForKey:key];
    self.note=[NSString stringWithFormat:@"已删除 %@",key]; self.selectedKey=nil; [self save]; [self.overlay refresh];
}
- (void)toggleSelectedEnabled { [self toggleBinding:self.selectedKey]; }
- (void)setSelectedMode:(NSString *)mode {
    NSString *key=self.selectedKey; if(!key||GMStickKey(key)||![@[@"tap",@"hold",@"fast"] containsObject:mode]) return;
    NSMutableDictionary *b=self.profile[@"bindings"][key]; if(!b) return;
    b[@"mode"]=mode; [self save]; [self.overlay refresh];
}
- (void)toggleSelectedMode {
    NSString *mode=self.selectedKey?self.profile[@"bindings"][self.selectedKey][@"mode"]:nil;
    [self setSelectedMode:[mode isEqual:@"hold"]?@"tap":([mode isEqual:@"fast"]?@"hold":@"fast")];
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
- (void)toggleEditor { if (self.overlay.testing) { [self stopTest]; return; } [self clearInputs]; self.overlay.editing=!self.overlay.editing; self.overlay.panelCollapsed=NO; [self.overlay closeSubpanels]; if (!self.overlay.editing) [self save]; [self syncTouchRepair]; [self.overlay refresh]; }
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
            for(NSString *k in GMRightOptions()) if(![@[@"rightRadius",@"rightSensitivity"] containsObject:k]) self.profile[k]=defaults[k];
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
- (void)startTest { [self clearInputs]; [self.touch resetFailure]; self.testHits=0; self.testFrames=self.touch.sentFrames; [self.overlay.testLS reset]; [self.overlay.testRS reset]; self.overlay.editing=NO; self.overlay.testing=YES; [self syncTouchRepair]; [self.overlay refresh]; [self.overlay layoutIfNeeded]; }
- (void)stopTest { [self clearInputs]; [self writeDiagnostic]; self.overlay.testing=NO; self.overlay.editing=YES; self.overlay.panelCollapsed=NO; [self syncTouchRepair]; [self.overlay refresh]; }
- (void)recordHit { if (!self.inTestDispatch) return; self.testHits++; [self.overlay refresh]; }
- (void)writeDiagnostic {
    if (!self.profilePath) return;
    NSString *path=[[self.profilePath stringByDeletingPathExtension] stringByAppendingString:@"-diagnostic.txt"];
    NSString *report=[NSString stringWithFormat:@"GamepadMapper 2.0\nOS: %@\nBundle: %@\nController: %@\nTest dispatch frames: %lu\nConfirmed UIControl clicks: %lu\nUIKit LS begin/move/end: %lu/%lu/%lu\nUIKit RS begin/move/end: %lu/%lu/%lu\nOverlay checks: %lu\nOverlay repairs: %lu\nOverlay level: %.1f\nRight swipe rollovers: %lu\nRight begin misses: %lu\nRight paced rollovers: %lu\nRight requested motion: %.3f pt\nRight accepted motion: %.3f pt\nRight no-progress frames (excluding warmup): %lu\nStale contacts retired: %lu\nLeft stick starts: %lu\nLeft stick releases: %lu\nLeft stick refreshes: %lu\nLeft stick begin misses: %lu\nTouch repair side: %@\nCurrent landscape side: %@\nTouch repair active: %@\nLast error: %@\n",UIDevice.currentDevice.systemVersion,NSBundle.mainBundle.bundleIdentifier,self.controller.vendorName ?: @"(none)",(unsigned long)(self.touch.sentFrames-self.testFrames),(unsigned long)self.testHits,(unsigned long)self.overlay.testLS.starts,(unsigned long)self.overlay.testLS.moves,(unsigned long)self.overlay.testLS.ends,(unsigned long)self.overlay.testRS.starts,(unsigned long)self.overlay.testRS.moves,(unsigned long)self.overlay.testRS.ends,(unsigned long)self.topChecks,(unsigned long)self.topRepairs,self.overlayWindow.windowLevel,(unsigned long)self.rightRollovers,(unsigned long)self.rightBeginMisses,(unsigned long)self.rightPacedRollovers,self.rightRequestedDistance,self.rightDeliveredDistance,(unsigned long)self.rightNoProgressFrames,(unsigned long)self.staleContacts,(unsigned long)self.leftStarts,(unsigned long)self.leftEnds,(unsigned long)self.leftKeepalives,(unsigned long)self.leftBeginMisses,self.profile[@"touchFixSide"]?:@"off",GMLandscapeSide(self.window),self.touchRepairActive?@"YES":@"NO",self.touch.failure ?: @"(none)"];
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
- (NSString *)rightContactKey { return self.rightRelayContact?@"RS.relay":@"RS"; }
- (double)stickRadius:(NSString *)key {
    CGRect r=self.overlay.testing?[self inputWindow].bounds:GMGameBounds(self.window);
    double radius=MIN(r.size.width,r.size.height)*[self.profile[[key isEqual:@"LS"]?@"radius":@"rightRadius"] doubleValue];
    if(self.overlay.testing) {
        GMRect limits=[self stickLimits:key]; radius=MIN(radius,MIN(limits.maxX-limits.minX,limits.maxY-limits.minY)*.38);
    }
    return radius;
}
- (double)cameraRadius {
    CGRect bounds=self.overlay.testing?[self inputWindow].bounds:GMGameBounds(self.window);
    double fraction=[(self.profile[@"cameraRange"] ?: @.55) doubleValue];
    return MIN(bounds.size.width,bounds.size.height)*fraction;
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
    if(!left)key=[self rightContactKey];
    if([self.touch has:key]) return YES;
    CGPoint center=[self stickCenter:key]; UIWindow *w=[self inputWindow];
    if(!left && [self.profile[@"swipeRight"] boolValue]) {
        GMRect limits=[self stickLimits:@"RS"];
        double radius=[self cameraRadius];
        GMPoint d={sample.vector.x,sample.vector.y*[self.profile[@"rightVertical"] doubleValue]};
        GMPoint anchor={center.x,center.y};
        GMSwipeStep probe=gm_circle_swipe_step(anchor,d,limits,anchor,radius);
        if((self.rightPacePending && [self.profile[@"rightLong"] boolValue]) ||
            hypot(probe.next.x-anchor.x,probe.next.y-anchor.y)<1e-7) {
            GMPoint seed=gm_circle_camera_seed(anchor,limits,radius,d,true);
            CGPoint candidate=CGPointMake(seed.x,seed.y);
            if([self longSeedSafe:candidate center:center window:w]) center=candidate;
        }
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
    if(hypot(sample.vector.x,sample.vector.y)<=1e-7) { self.rightCarry=(GMPoint){0}; return; }
    GMPoint input=gm_camera_delta(sample.vector,[self stickRadius:@"RS"],[self.profile[@"rightVertical"] doubleValue],dt);
    GMCameraBudget budget=gm_camera_budget(self.rightCarry,input);
    GMPoint applied={0};
    self.rightRequestedDistance+=hypot(input.x,input.y);
    self.rightCarry=gm_camera_carry(budget,applied);
    if(![self.touch has:[self rightContactKey]]) { self.rightNoProgressFrames++; return; }
    unsigned settle=[self.profile[@"rightWarm"] boolValue]?1:0;
    if(!gm_hold_ready(self.inputFrame,self.rightBeganFrame,settle)) return;
    UIWindow *w=[self inputWindow];
    CGPoint center=[self stickCenter:@"RS"];
    GMPoint anchor={center.x,center.y}; GMRect limits=[self stickLimits:@"RS"];
    double radius=[self cameraRadius];
    GMPoint from={self.rightPoint.x,self.rightPoint.y};
    GMPoint delta=budget.request;
    BOOL longStroke=[self.profile[@"rightLong"] boolValue], paced=[self.profile[@"rightPaced"] boolValue];
    GMCameraPlan plan=gm_circle_camera_plan(from,anchor,delta,limits,radius,longStroke,paced);
    // An anchor exactly on the usable boundary cannot start a new drag toward
    // that edge. Recover only if the alternative lands in the same safe view.
    GMSwipeStep anchorProbe=gm_circle_swipe_step(anchor,delta,limits,anchor,radius);
    if(!longStroke && plan.rolloverNeeded &&
       hypot(anchorProbe.next.x-anchor.x,anchorProbe.next.y-anchor.y)<=1e-7) {
        GMPoint seed=gm_circle_camera_seed(anchor,limits,radius,delta,true);
        if([self longSeedSafe:CGPointMake(seed.x,seed.y) center:center window:w]) {
            longStroke=YES; plan=gm_circle_camera_plan(from,anchor,delta,limits,radius,YES,paced);
        }
    }
    // A fresh down must stay on the same UIKit hit surface as the marked anchor.
    // Within a single game-rendering view the user still needs a control-free region.
    if(longStroke && !paced) {
        for(size_t i=0;i<plan.count;i++) if(plan.segments[i].restart &&
            ![self longSeedSafe:CGPointMake(plan.segments[i].start.x,plan.segments[i].start.y) center:center window:w]) {
            plan=gm_circle_camera_plan(from,anchor,delta,limits,radius,false,false);break;
        }
    }
    unsigned long long epoch=self.inputEpoch;
    for(size_t i=0;i<plan.count;i++) {
        GMCameraSegment seg=plan.segments[i];
        if(seg.restart) {
            if(![self.touch flush]||epoch!=self.inputEpoch) return;
            CGPoint seed=CGPointMake(seg.start.x,seg.start.y);
            NSString *oldKey=[self rightContactKey];
            NSString *nextKey=self.rightRelayContact?@"RS":@"RS.relay";
            if(![self.touch begin:nextKey at:seed inWindow:w]) { self.rightBeginMisses++; return; }
            // The replacement reaches the game while the old contact is still down.
            if(![self.touch flush]||epoch!=self.inputEpoch) return;
            [self.touch end:oldKey];
            self.rightRelayContact=!self.rightRelayContact;
            self.rightPoint=seed; self.rightRollovers++;
            if(![self.touch flush]||epoch!=self.inputEpoch) return;
        }
        CGPoint next=CGPointMake(seg.end.x,seg.end.y);
        // The old .25pt filter quantized small camera motions into jerks.
        // Send every real sub-point displacement, but never fabricate motion.
        CGPoint old=self.rightPoint;
        if(hypot(next.x-old.x,next.y-old.y)>1e-8 &&
           [self.touch move:[self rightContactKey] at:next force:YES]) {
            self.rightPoint=next;
            applied.x+=next.x-old.x; applied.y+=next.y-old.y;
            self.rightDeliveredDistance+=hypot(next.x-old.x,next.y-old.y);
            self.rightCarry=gm_camera_carry(budget,applied);
        }
    }
    if(paced && plan.rolloverNeeded && hypot(plan.remaining.x,plan.remaining.y)>1e-7) {
        GMPoint seed=gm_circle_camera_seed(anchor,limits,radius,plan.remaining,longStroke);
        if(longStroke&&![self longSeedSafe:CGPointMake(seed.x,seed.y) center:center window:w]) seed=anchor;
        GMSwipeStep probe=gm_circle_swipe_step(seed,plan.remaining,limits,anchor,radius);
        if(hypot(probe.next.x-seed.x,probe.next.y-seed.y)<=1e-7) return;
        // Expose End and the next Began in DIFFERENT display-link ticks.
        if(![self.touch flush]||epoch!=self.inputEpoch) return;
        [self.touch end:[self rightContactKey]]; if(![self.touch flush]||epoch!=self.inputEpoch) return;
        self.rightPacePending=YES; self.rightPacedRollovers++; self.rightRollovers++;
    }
    if(hypot(applied.x,applied.y)<=1e-7) self.rightNoProgressFrames++;
}
- (void)updateSticksLeft:(GMStickSample)ls right:(GMStickSample)rs dt:(double)dt now:(CFTimeInterval)now {
    BOOL left=[self stickEnabled:@"LS"]&&ls.active, right=[self stickEnabled:@"RS"]&&rs.active;
    BOOL swipe=[self.profile[@"swipeRight"] boolValue];
    if(!left && [self.touch has:@"LS"]) { [self.touch end:@"LS"]; self.leftEnds++; self.leftLastMove=0; }
    if(!right) {
        [self.touch end:@"RS"];
        [self.touch end:@"RS.relay"];
        self.rightRelayContact=NO;
        self.rightPacePending=NO;
        self.rightLastMove=0;
    }
    if(!right||!swipe) self.rightCarry=(GMPoint){0};
    unsigned long long epoch=self.inputEpoch;
    // Start both touches in the same batch, along with new button contacts.
    if(left) [self startStick:@"LS" sample:ls];
    if(right && (!swipe || hypot(rs.vector.x,rs.vector.y)>1e-7)) [self startStick:@"RS" sample:rs];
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
        if([self bindingOn:@"LS"]&&![self.touch has:@"LS"])reserve++;
        if([self bindingOn:@"RS"]) {
            if(![self.touch has:[self rightContactKey]])reserve++;
            if([self.profile[@"swipeRight"] boolValue]&&![self.profile[@"rightPaced"] boolValue])reserve++;
        }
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
    double elapsed=self.lastTick?now-self.lastTick:0;
    if(elapsed>.05||elapsed<0||!isfinite(elapsed)) self.rightCarry=(GMPoint){0};
    double dt=gm_frame_dt(elapsed,link.targetTimestamp-link.timestamp); self.lastTick=now;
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
