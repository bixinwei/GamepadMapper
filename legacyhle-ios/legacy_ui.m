// SPDX-License-Identifier: MPL-2.0
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#include "SDL.h"
#include <stdbool.h>
#include <string.h>
extern UIWindow *touchhle_ios_window(SDL_Window *);

extern void legacy_request_stop(void);

@interface LegacyCloseButton : UIButton
- (void)closeGame;
@end

@implementation LegacyCloseButton
- (void)closeGame {
    self.enabled = NO;
    legacy_request_stop();
}
@end

@interface LegacyHUD : UIWindow <UITextFieldDelegate>
@property(nonatomic, retain) UITextField *editor;
@property(nonatomic, retain) UIImageView *surface;
@property(nonatomic, retain) UIWindow *game;
@property(nonatomic, copy) NSString *submitted;
@end
static LegacyHUD *hud;
@implementation LegacyHUD
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *view = [super hitTest:point withEvent:event];
    return view == self || view == self.rootViewController.view ? nil : view;
}
- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (!field.text.length) return NO;
    self.submitted = field.text;
    [field resignFirstResponder];
    field.hidden = YES;
    [self.game makeKeyWindow];
    return YES;
}
- (void)dealloc {
    [_game release]; [_editor release]; [_submitted release]; [_surface release];
    [super dealloc];
}
@end

void legacy_hud_remove(void) {
    [hud.editor resignFirstResponder];
    hud.hidden = YES;
    hud.rootViewController = nil;
    [hud release]; hud = nil;
}
void legacy_close_attach(SDL_Window *sdl) {
    @autoreleasepool {
        UIWindow *window = touchhle_ios_window(sdl);
        if (!window.windowScene || hud) return;
        hud = [[LegacyHUD alloc] initWithWindowScene:window.windowScene];
        hud.game = window;
        hud.frame = window.windowScene.coordinateSpace.bounds;
        hud.windowLevel = UIWindowLevelNormal + 20;
        hud.backgroundColor = UIColor.clearColor;
        hud.rootViewController = [[[UIViewController alloc] init] autorelease];
        UIView *root = hud.rootViewController.view;
        root.backgroundColor = UIColor.clearColor;
        hud.surface = [[[UIImageView alloc] initWithFrame:root.bounds] autorelease];
        hud.surface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        hud.surface.contentMode = UIViewContentModeScaleAspectFit;
        hud.surface.userInteractionEnabled = NO;
        [root addSubview:hud.surface];
        hud.hidden = NO;
        LegacyCloseButton *button = [[[LegacyCloseButton alloc] initWithFrame:CGRectZero] autorelease];
        button.translatesAutoresizingMaskIntoConstraints = NO;
        button.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
        button.layer.cornerRadius = 22;
        button.tintColor = UIColor.whiteColor;
        UIImageSymbolConfiguration *symbol = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
        [button setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:symbol] forState:UIControlStateNormal];
        button.accessibilityLabel = @"结束游戏并返回游戏库";
        button.accessibilityIdentifier = @"LegacyHLE.CloseGame";
        [button addTarget:button action:@selector(closeGame) forControlEvents:UIControlEventTouchUpInside];
        [root addSubview:button];
        UILayoutGuide *safe = root.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [button.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
            [button.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
            [button.widthAnchor constraintEqualToConstant:44],
            [button.heightAnchor constraintEqualToConstant:44],
        ]];
    }
}
void legacy_kart_edit(bool active) {
    if (!active) {
        [hud.editor resignFirstResponder];
        hud.editor.hidden = YES;
        if (hud.isKeyWindow) [hud.game makeKeyWindow];
        hud.submitted = nil;
        return;
    }
    if (!hud.editor) {
        UITextField *field = [[[UITextField alloc] initWithFrame:CGRectZero] autorelease];
        hud.editor = field;
        field.delegate = hud;
        field.translatesAutoresizingMaskIntoConstraints = NO;
        field.borderStyle = UITextBorderStyleRoundedRect;
        field.placeholder = @"Player name";
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.returnKeyType = UIReturnKeyDone;
        field.enablesReturnKeyAutomatically = YES;
        UIView *root = hud.rootViewController.view;
        [root addSubview:field];
        [NSLayoutConstraint activateConstraints:@[
            [field.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:8],
            [field.centerXAnchor constraintEqualToAnchor:root.centerXAnchor],
            [field.widthAnchor constraintEqualToAnchor:root.widthAnchor multiplier:0.5],
            [field.heightAnchor constraintEqualToConstant:38]
        ]];
    }
    hud.editor.hidden = NO;
    [hud makeKeyWindow];
    [hud.editor becomeFirstResponder];
}
bool legacy_kart_submit(char *buffer, size_t size) {
    if (!hud.submitted) return false;
    if (![hud.submitted getCString:buffer maxLength:size encoding:NSUTF8StringEncoding]) return false;
    hud.submitted = nil;
    return true;
}
// Invert the same aspect fit and quarter turn used by the displayed GL image.
// SDL coordinates are normalized to the game window, including the black bars.
int legacy_surface_touch(float *x, float *y, bool release) {
    UIImage *image = hud.surface.image;
    if (!image || image.imageOrientation != UIImageOrientationRightMirrored) return 0;
    CGSize view = hud.surface.bounds.size;
    CGFloat w = CGImageGetHeight(image.CGImage), h = CGImageGetWidth(image.CGImage);
    if (view.width <= 0 || view.height <= 0 || !w || !h) return 0;
    CGFloat scale = MIN(view.width / w, view.height / h);
    CGFloat u = (*x - 0.5) * view.width / (w * scale) + 0.5;
    CGFloat v = (*y - 0.5) * view.height / (h * scale) + 0.5;
    if (!release && (u < 0 || u > 1 || v < 0 || v > 1)) return -1;
    *x = 1 - MIN(1, MAX(0, v));
    *y = MIN(1, MAX(0, u));
    return 1;
}
void legacy_surface(const unsigned char *pixels, unsigned w, unsigned h) {
    if (!hud || !pixels || !w || !h) return;
    @autoreleasepool {
        CFDataRef data = CFDataCreate(NULL, pixels, (CFIndex)w*h*4);
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGImageRef frame = CGImageCreate(w,h,8,32,w*4,space,kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big,provider,NULL,false,kCGRenderingIntentDefault);
        if (frame) {
            BOOL landscape = hud.bounds.size.width > hud.bounds.size.height;
            UIImageOrientation orientation = landscape && w<h ? UIImageOrientationRightMirrored : UIImageOrientationDownMirrored;
            hud.surface.image = [UIImage imageWithCGImage:frame scale:1 orientation:orientation];
            CGImageRelease(frame);
        }
        CGColorSpaceRelease(space);
        CGDataProviderRelease(provider);
        CFRelease(data);
    }
}

@interface LegacyLibrary : UIView <UITableViewDataSource,UITableViewDelegate,UIDocumentPickerDelegate>
@property(nonatomic,retain) UITableView *table;
@property(nonatomic,retain) UILabel *status;
@property(nonatomic,retain) UIButton *importButton;
@property(nonatomic,retain) UIButton *refreshButton;
@property(nonatomic,retain) NSArray *games;
@property(nonatomic,retain) UISegmentedControl *mode;
@property(nonatomic,copy) NSString *picked;
@property(nonatomic) NSInteger selected;
@property(nonatomic) BOOL refresh, busy;
@end
@implementation LegacyLibrary
- (instancetype)initWithFrame:(CGRect)frame {
    if(!(self=[super initWithFrame:frame]))return nil;
    _selected=-1;
    self.backgroundColor=[UIColor colorWithRed:.055 green:.075 blue:.11 alpha:1];
    self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    UILabel *title=[[[UILabel alloc]init]autorelease];
    title.text=@"LegacyHLE";title.font=[UIFont systemFontOfSize:28 weight:UIFontWeightBold];title.textColor=UIColor.whiteColor;
    UILabel *subtitle=[[[UILabel alloc]init]autorelease];
    subtitle.text=@"32 位 iOS 游戏库  ·  无需 JIT";subtitle.font=[UIFont systemFontOfSize:14];subtitle.textColor=UIColor.secondaryLabelColor;
    UIButton *import=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *primary=[UIButtonConfiguration filledButtonConfiguration];
    primary.title=@"导入 IPA";primary.image=[UIImage systemImageNamed:@"square.and.arrow.down"];primary.imagePadding=8;primary.cornerStyle=UIButtonConfigurationCornerStyleMedium;
    primary.baseBackgroundColor=[UIColor colorWithRed:.16 green:.46 blue:.85 alpha:1];import.configuration=primary;
    [import addTarget:self action:@selector(chooseGame) forControlEvents:UIControlEventTouchUpInside];self.importButton=import;
    UIButton *refresh=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *secondary=[UIButtonConfiguration tintedButtonConfiguration];secondary.title=@"刷新";secondary.image=[UIImage systemImageNamed:@"arrow.clockwise"];secondary.imagePadding=6;refresh.configuration=secondary;
    [refresh addTarget:self action:@selector(reloadGames) forControlEvents:UIControlEventTouchUpInside];self.refreshButton=refresh;
    UIStackView *toolbar=[[[UIStackView alloc]initWithArrangedSubviews:@[import,refresh]]autorelease];toolbar.axis=UILayoutConstraintAxisHorizontal;toolbar.spacing=10;toolbar.distribution=UIStackViewDistributionFillProportionally;
    [toolbar.heightAnchor constraintEqualToConstant:44].active=YES;
    UISegmentedControl *mode=[[[UISegmentedControl alloc]initWithItems:@[@"自动",@"标准",@"兼容"]]autorelease];
    mode.selectedSegmentIndex=0;self.mode=mode;
    UILabel *status=[[[UILabel alloc]init]autorelease];status.font=[UIFont systemFontOfSize:13];status.textColor=UIColor.secondaryLabelColor;status.numberOfLines=2;self.status=status;
    [status setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    UITableView *table=[[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStylePlain]autorelease];table.delegate=self;table.dataSource=self;table.rowHeight=64;table.backgroundColor=[UIColor colorWithRed:.09 green:.12 blue:.17 alpha:1];table.layer.cornerRadius=12;table.clipsToBounds=YES;self.table=table;
    UIStackView *stack=[[[UIStackView alloc]initWithArrangedSubviews:@[title,subtitle,toolbar,mode,status,table]]autorelease];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=12;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self addSubview:stack];UILayoutGuide *safe=self.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
        [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
    ]];
    return self;
}
- (void)dealloc {[_mode release];[_table release];[_status release];[_importButton release];[_refreshButton release];[_games release];[_picked release];[super dealloc];}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return self.games.count;}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *ident=@"game";
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:ident];
    if(!cell)cell=[[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:ident]autorelease];
    NSDictionary *game=self.games[indexPath.row];BOOL valid=[game[@"valid"] boolValue];
    cell.textLabel.text=game[@"title"];cell.textLabel.textColor=valid?UIColor.whiteColor:UIColor.secondaryLabelColor;
    cell.detailTextLabel.text=game[@"subtitle"];cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.imageView.image=[UIImage systemImageNamed:valid?@"gamecontroller.fill":@"exclamationmark.triangle"];
    cell.imageView.tintColor=valid?UIColor.systemBlueColor:UIColor.systemOrangeColor;
    cell.accessoryType=valid?UITableViewCellAccessoryDisclosureIndicator:UITableViewCellAccessoryNone;
    cell.backgroundColor=table.backgroundColor;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [table deselectRowAtIndexPath:indexPath animated:YES];
    if(self.busy || indexPath.row>=self.games.count || ![self.games[indexPath.row][@"valid"] boolValue])return;
    self.selected=indexPath.row;
}
- (void)reloadGames { if(!self.busy)self.refresh=YES; }
- (void)chooseGame {
    if(self.busy)return;
    UIViewController *root=self.window.rootViewController;
    if(!root || root.presentedViewController)return;
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    picker.delegate=self;picker.allowsMultipleSelection=NO;
    [root presentViewController:picker animated:YES completion:nil];[picker release];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url=urls.firstObject;if(url.isFileURL)self.picked=url.path;
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {}
@end
static char legacyKey;
static LegacyLibrary *legacyOverlay(SDL_Window *sdl) {
    UIWindow *window=touchhle_ios_window(sdl);
    return window?objc_getAssociatedObject(window,&legacyKey):nil;
}
bool legacy_ui_set(SDL_Window *sdl,const char *json,const char *status,bool busy) {
    @autoreleasepool {
        UIWindow *window=touchhle_ios_window(sdl);UIView *root=window.rootViewController.view;if(!root)return false;
        LegacyLibrary *view=legacyOverlay(sdl);
        if(!view) {
            view=[[[LegacyLibrary alloc]initWithFrame:root.bounds]autorelease];
            view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
            objc_setAssociatedObject(window,&legacyKey,view,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if(view.superview!=root){[view removeFromSuperview];view.frame=root.bounds;[root addSubview:view];}
        [root bringSubviewToFront:view];
        NSData *data=[NSData dataWithBytes:json length:strlen(json)];
        id entries=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        view.games=[entries isKindOfClass:NSArray.class]?entries:@[];
        view.busy=busy;view.importButton.enabled=!busy;view.refreshButton.enabled=!busy;
        view.table.userInteractionEnabled=!busy;
        NSString *notice=[NSString stringWithUTF8String:status];
        view.status.text=notice.length?notice:(view.games.count?@"点击游戏启动  ·  文件共享：Games 文件夹":@"暂无游戏。点击“导入 IPA”或将文件放入 Games 文件夹。");
        view.mode.enabled=!busy;
        [view.table reloadData];return true;
    }
}
bool legacy_ui_import(SDL_Window *sdl,char *path,size_t capacity) {
    @autoreleasepool {
        LegacyLibrary *v=legacyOverlay(sdl);if(!v.picked)return false;
        const char *p=v.picked.fileSystemRepresentation;if(!p||strlen(p)>=capacity){v.picked=nil;return false;}
        memcpy(path,p,strlen(p)+1);v.picked=nil;v.selected=-1;return true;
    }
}
int32_t legacy_ui_play(SDL_Window *sdl) {
    LegacyLibrary *v=legacyOverlay(sdl);if(!v)return -1;
    int32_t selected=(int32_t)v.selected;v.selected=-1;return selected;
}
int32_t legacy_ui_mode(SDL_Window *sdl) {return (int32_t)legacyOverlay(sdl).mode.selectedSegmentIndex;}
bool legacy_ui_reload(SDL_Window *sdl) {
    LegacyLibrary *v=legacyOverlay(sdl);BOOL should=v.refresh;v.refresh=NO;return should;
}
void legacy_ui_remove(SDL_Window *sdl) {
    @autoreleasepool {UIWindow *window=touchhle_ios_window(sdl);[legacyOverlay(sdl) removeFromSuperview];if(window)objc_setAssociatedObject(window,&legacyKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
