// SPDX-License-Identifier: MPL-2.0
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#include "SDL.h"
#include <stdbool.h>
#include <string.h>
extern UIWindow *touchhle_ios_window(SDL_Window *);

@interface LegacyLibrary : UIView <UITableViewDataSource,UITableViewDelegate,UIDocumentPickerDelegate>
@property(nonatomic,retain) UITableView *table;
@property(nonatomic,retain) UILabel *status;
@property(nonatomic,retain) UIButton *importButton;
@property(nonatomic,retain) UIButton *refreshButton;
@property(nonatomic,retain) NSArray *games;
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
    UILabel *status=[[[UILabel alloc]init]autorelease];status.font=[UIFont systemFontOfSize:13];status.textColor=UIColor.secondaryLabelColor;status.numberOfLines=2;self.status=status;
    [status setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    UITableView *table=[[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStylePlain]autorelease];table.delegate=self;table.dataSource=self;table.rowHeight=64;table.backgroundColor=[UIColor colorWithRed:.09 green:.12 blue:.17 alpha:1];table.layer.cornerRadius=12;table.clipsToBounds=YES;self.table=table;
    UIStackView *stack=[[[UIStackView alloc]initWithArrangedSubviews:@[title,subtitle,toolbar,status,table]]autorelease];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=12;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self addSubview:stack];UILayoutGuide *safe=self.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
        [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
    ]];
    return self;
}
- (void)dealloc {[_table release];[_status release];[_importButton release];[_refreshButton release];[_games release];[_picked release];[super dealloc];}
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
bool legacy_ui_reload(SDL_Window *sdl) {
    LegacyLibrary *v=legacyOverlay(sdl);BOOL should=v.refresh;v.refresh=NO;return should;
}
void legacy_ui_remove(SDL_Window *sdl) {
    @autoreleasepool {UIWindow *window=touchhle_ios_window(sdl);[legacyOverlay(sdl) removeFromSuperview];if(window)objc_setAssociatedObject(window,&legacyKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
