// SPDX-License-Identifier: MPL-2.0
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <Security/Security.h>
#include "SDL.h"
#include <stdbool.h>
#include <string.h>
extern UIWindow *touchhle_ios_window(SDL_Window *);

// The report endpoint is fixed to the owner's test repository. Never include
// a game, save file, account credential or unsanitized host path.
static NSString * const ReportAPI=@"https://api.github.com/repos/bixinwei/GamepadMapper/issues";
static NSString * const ReportWeb=@"https://github.com/bixinwei/GamepadMapper/issues/new";
static NSString *Redact(NSString *s, NSString *pattern, NSString *replacement) {
    NSRegularExpression *r=[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    return r?[r stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0,s.length) withTemplate:replacement]:s;
}
static NSString *ReportTail(NSString *s, NSUInteger limit) {
    if(s.length<=limit)return s;
    NSRange range=[s rangeOfComposedCharacterSequencesForRange:NSMakeRange(s.length-limit,limit)];
    return [s substringWithRange:range];
}
static NSString *ReportHead(NSString *s, NSUInteger limit) {
    if(s.length<=limit)return s;
    return [s substringWithRange:[s rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,limit)]];
}
static NSString *ReportSanitize(NSString *log) {
    log=[log stringByReplacingOccurrencesOfString:NSHomeDirectory() withString:@"<APP_HOME>"];
    log=Redact(log,@"(?im)^.*(?:authorization|password|passwd|secret|access.token|github_pat_|ghp_|gho_|ghs_|ghu_|bearer ).*$",@"<redacted credential line>");
    log=Redact(log,@"(?i)(?:/private)?/var/(?:mobile|containers|root)/[^\\s\\\"'<>]+",@"<HOST_PATH>");
    log=Redact(log,@"(?i)[A-F0-9]{8}-(?:[A-F0-9]{4}-){3}[A-F0-9]{12}",@"<UUID>");
    log=Redact(log,@"(?i)[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}",@"<EMAIL>");
    log=Redact(log,@"(?i)https?://[^\\s\\\"'<>]+",@"<URL>");
    return [log stringByReplacingOccurrencesOfString:@"```" withString:@"'''"];
}
static NSString *ReadLogSlice(NSFileHandle *file,unsigned long long offset,NSUInteger count) {
    [file seekToFileOffset:offset];
    NSData *data=[file readDataOfLength:count];
    for(NSUInteger first=0;first<4 && first<data.length;first++) {
        for(NSUInteger last=0;last<4 && first+last<data.length;last++) {
            NSString *s=[[[NSString alloc]initWithBytes:(const char *)data.bytes+first length:data.length-first-last encoding:NSUTF8StringEncoding]autorelease];
            if(s)return s;
        }
    }
    return @"";
}
extern uint64_t legacy_guest_frame_count(void);
static NSString *ReportBody(BOOL compact,NSUInteger budget) {
    NSString *docs=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    NSString *path=[docs stringByAppendingPathComponent:@"host-log.txt"];
    NSData *metadata=[NSData dataWithContentsOfFile:[docs stringByAppendingPathComponent:@"legacy-last-launch.json"]];
    NSDictionary *game=nil;
    if(metadata.length>0 && metadata.length<65536) {
        id parsed=[NSJSONSerialization JSONObjectWithData:metadata options:0 error:nil];
        if([parsed isKindOfClass:NSDictionary.class])game=parsed;
    }
    NSString *name=ReportHead([game[@"title"] description]?:@"Unknown",80);
    NSString *identity=ReportHead([game[@"id"] description]?:@"Unknown",120);
    NSString *version=ReportHead([game[@"version"] description]?:@"?",32);
    NSString *orientation=ReportHead([game[@"orientation"] description]?:@"?",24);
    NSString *header=[NSString stringWithFormat:@"LegacyHLE 1.0.3 | iOS %@\nGame: %@ (%@) %@\nProfile: %@; orientation=%@; current-process present calls=%llu\n",
        UIDevice.currentDevice.systemVersion,name,identity,version,
        [game[@"compatibility"] boolValue]?@"Compatibility":@"Standard",orientation,(unsigned long long)legacy_guest_frame_count()];
    header=ReportSanitize(header);
    NSString *log=@"No host log was available.";
    @try {
        NSFileHandle *f=[NSFileHandle fileHandleForReadingAtPath:path];
        if(f) {
            unsigned long long end=[f seekToEndOfFile];
            unsigned long long offset=[game[@"log_offset"] unsignedLongLongValue];
            if(!game || offset>end)offset=end>65536?end-65536:0;
            unsigned long long tailStart=end>65536?MAX(offset,end-65536):offset;
            if(tailStart>offset) {
                NSUInteger first=(NSUInteger)MIN((unsigned long long)24000,tailStart-offset);
                log=[NSString stringWithFormat:@"%@\n[...middle omitted...]\n%@",ReadLogSlice(f,offset,first),ReadLogSlice(f,tailStart,65536)];
            } else log=ReadLogSlice(f,offset,65536);
            [f closeFile];
        }
    } @catch(NSException *e) {}
    log=ReportSanitize(log);
    if(!compact) {
        NSString *body=log.length>28000?[NSString stringWithFormat:@"%@\n[...middle omitted...]\n%@",ReportHead(log,8000),ReportTail(log,20000)]:log;
        return [NSString stringWithFormat:@"%@\n```text\n%@\n```",header,body];
    }
    // Preserve decisive milestones in the URL draft rather than taking only
    // the tail, which hid the game identity and the reason for the first error.
    NSMutableString *summary=[NSMutableString string];
    NSArray *keys=@[@"guest window ready",@"presentRenderbuffer:] first call",@"render loop is alive",
        @"First glDrawElements",@"audio rate resolved",@"mixer bus rate resolved",@"non_silent=",@"playing=",
        @"NETWORK ERROR",@"NULL-PAGE READ",@"nil isa",@"panicked at",@"fatal",@"first glTexImage2D",@"[texdbg] glTexImage2D"];
    for(NSString *key in keys) {
        NSRange hit=[log rangeOfString:key options:NSCaseInsensitiveSearch|NSBackwardsSearch];
        if(hit.location==NSNotFound)continue;
        if([key isEqualToString:@"NULL-PAGE READ"])hit=[log rangeOfString:key options:NSCaseInsensitiveSearch];
        NSString *line=ReportHead([[log substringWithRange:[log lineRangeForRange:hit]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],150);
        if([summary rangeOfString:line].location!=NSNotFound)continue;
        if(summary.length+line.length+1>budget)continue;
        [summary appendFormat:@"%@\n",line];
    }
    NSUInteger remaining=budget>summary.length+40?budget-summary.length-40:0;
    if(remaining>=150)[summary appendFormat:@"--- recent tail ---\n%@",ReportTail(log,remaining)];
    return [NSString stringWithFormat:@"%@\nCompact report (prioritized milestones)\n```text\n%@\n```",header,summary];
}
static NSDictionary *TokenQuery(void) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService:@"com.bixinwei.legacyhle.report",
             (__bridge id)kSecAttrAccount:@"github-issues"};
}
static NSString *ReportToken(void) {
    NSMutableDictionary *q=[NSMutableDictionary dictionaryWithDictionary:TokenQuery()];
    q[(__bridge id)kSecReturnData]=@YES;
    CFTypeRef result=NULL;
    if(SecItemCopyMatching((__bridge CFDictionaryRef)q,&result)!=errSecSuccess||!result)return nil;
    NSData *data=(NSData *)result;
    NSString *token=[[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding]autorelease];
    CFRelease(result);return token;
}
static BOOL SaveReportToken(NSString *token) {
    SecItemDelete((__bridge CFDictionaryRef)TokenQuery());
    if(!token.length)return YES;
    NSMutableDictionary *q=[NSMutableDictionary dictionaryWithDictionary:TokenQuery()];
    q[(__bridge id)kSecValueData]=[token dataUsingEncoding:NSUTF8StringEncoding];
    q[(__bridge id)kSecAttrAccessible]=(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)q,NULL)==errSecSuccess;
}
@interface LegacyLogSender:NSObject
@property(nonatomic,retain) UIWindow *window;
@property(nonatomic,retain) UIButton *button;
@property(nonatomic) BOOL sending;
- (void)place;
- (void)configure:(UILongPressGestureRecognizer *)gesture;
- (void)send;
@end
@implementation LegacyLogSender
- (instancetype)init {
    if(!(self=[super init]))return nil;
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor=[UIColor colorWithRed:.12 green:.30 blue:.56 alpha:.86];
    b.layer.cornerRadius=18;b.clipsToBounds=YES;
    [b setTitle:@"Send" forState:UIControlStateNormal];[b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont boldSystemFontOfSize:14];b.accessibilityLabel=@"Send diagnostic log to public GitHub issue";
    [b addTarget:self action:@selector(send) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *hold=[[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(configure:)]autorelease];
    [b addGestureRecognizer:hold];self.button=b;
    [NSTimer scheduledTimerWithTimeInterval:2.0 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    return self;
}
- (void)tick:(NSTimer *)timer {[self place];}
- (void)place {
    UIView *root=self.window.rootViewController.view;
    if(!root || self.window.hidden){[self.button removeFromSuperview];return;}
    if(self.button.superview!=root){[self.button removeFromSuperview];[root addSubview:self.button];}
    UIEdgeInsets safe=root.safeAreaInsets;
    self.button.frame=CGRectMake(MAX(0,root.bounds.size.width-safe.right-78),MAX(0,root.bounds.size.height-safe.bottom-50),66,36);
    if(root.subviews.lastObject!=self.button)[root bringSubviewToFront:self.button];
}
- (UIViewController *)presenter {
    UIViewController *vc=self.window.rootViewController;
    while(vc.presentedViewController&&!vc.presentedViewController.isBeingDismissed)vc=vc.presentedViewController;
    return vc;
}
- (void)alert:(NSString *)title text:(NSString *)message {
    UIViewController *vc=[self presenter];if(!vc)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)configure:(UILongPressGestureRecognizer *)gesture {
    if(gesture.state!=UIGestureRecognizerStateBegan||self.sending)return;
    UIViewController *vc=[self presenter];if(!vc)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"GitHub 日志直传" message:@"一次设置仓库 Issues 写权限 Token，之后点击 Send 直接提交公开日志。留空保存可清除 Token。未设置时打开预填 GitHub Issue。" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"GitHub fine-grained token";f.secureTextEntry=YES;f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        NSString *token=[a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!SaveReportToken(token))[self alert:@"无法保存" text:@"Keychain 不可用，可继续用 GitHub 网页提交。"];
    }]];
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)draft {
    NSURLComponents *c=[NSURLComponents componentsWithString:ReportWeb];
    for(NSInteger budget=1900;budget>=300;budget-=200) {
        NSString *body=ReportBody(YES,(NSUInteger)budget);
        c.queryItems=@[[NSURLQueryItem queryItemWithName:@"title" value:@"LegacyHLE 1.0.3 diagnostic"],[NSURLQueryItem queryItemWithName:@"body" value:body]];
        if(c.URL.absoluteString.length<=6500)break;
    }
    [UIApplication.sharedApplication openURL:c.URL options:@{} completionHandler:^(BOOL ok){
        if(!ok)[self alert:@"Send" text:@"无法打开 GitHub。请检查网络或浏览器。"];
    }];
}
- (void)send {
    if(self.sending)return;
    NSString *token=ReportToken();
    if(!token.length){[self draft];return;}
    NSString *body=ReportBody(NO,0);
    self.sending=YES;[self.button setTitle:@"…" forState:UIControlStateNormal];
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:ReportAPI] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    req.HTTPMethod=@"POST";
    [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody=[NSJSONSerialization dataWithJSONObject:@{@"title":@"LegacyHLE 1.0.3 diagnostic",@"body":body} options:0 error:nil];
    NSURLSessionDataTask *task=[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSInteger code=[(NSHTTPURLResponse *)response statusCode];
        dispatch_async(dispatch_get_main_queue(),^{
            self.sending=NO;[self.button setTitle:@"Send" forState:UIControlStateNormal];
            if(!error && code==201){
                NSDictionary *json=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                [self alert:@"已上传" text:[NSString stringWithFormat:@"GitHub Issue #%@ 已创建。",json[@"number"]?:@"?"]];
            } else {
                [self alert:@"上传失败" text:[NSString stringWithFormat:@"HTTP %ld。长按 Send 可更新 Token；清除 Token 后可使用网页提交。",(long)code]];
            }
        });
    }];
    [task resume];
}
@end
static LegacyLogSender *sender;
void legacy_log_attach(SDL_Window *sdl) {
    @autoreleasepool {
        UIWindow *window=touchhle_ios_window(sdl);
        if(!window)return;
        if(!sender)sender=[[LegacyLogSender alloc]init];
        sender.window=window;[sender place];
    }
}
static void legacy_log_detach(UIWindow *window) {
    if(sender.window==window){sender.window=nil;[sender.button removeFromSuperview];}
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
        [view.table reloadData];legacy_log_attach(sdl);return true;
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
    @autoreleasepool {UIWindow *window=touchhle_ios_window(sdl);legacy_log_detach(window);[legacyOverlay(sdl) removeFromSuperview];if(window)objc_setAssociatedObject(window,&legacyKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
