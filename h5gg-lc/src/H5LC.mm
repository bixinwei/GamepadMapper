#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <QuartzCore/QuartzCore.h>
#include "LCMemory.hpp"
#include <string>
#include <cerrno>
using namespace lcscan;

static NSString *S(const std::string& s){return [NSString stringWithUTF8String:s.c_str()]?:@"";}
static std::string C(NSString *s){return std::string(s.UTF8String?:"");}
static uint64_t A(NSString *s){ if(!s.length)return 0;char *e=nullptr;errno=0;const char *p=s.UTF8String;auto v=strtoull(p,&e,([s hasPrefix:@"0x"]||[s hasPrefix:@"0X"])?16:10);return !errno&&e!=p&&!*e&&![s hasPrefix:@"-"]?v:0;}
static NSString *Hex(uint64_t a){return [NSString stringWithFormat:@"0x%llX",(unsigned long long)a];}

@protocol H5LCExport <JSExport>
JSExportAs(searchNumber,-(void)searchNumber:(NSString *)value type:(NSString *)type from:(NSString *)start to:(NSString *)end);
JSExportAs(searchFresh,-(void)searchFresh:(NSString *)value type:(NSString *)type from:(NSString *)start to:(NSString *)end);
-(void)clearResults;
-(long)getResultsCount;
JSExportAs(getResults,-(NSArray *)getResults:(int)maxCount skip:(int)skip);
JSExportAs(getValue,-(NSString *)getValue:(NSString *)address type:(NSString *)type);
JSExportAs(setValue,-(BOOL)setValue:(NSString *)address value:(NSString *)value type:(NSString *)type);
JSExportAs(editAll,-(int)editAll:(NSString *)value type:(NSString *)type);
-(void)setFloatTolerance:(NSString *)value;
-(BOOL)require:(double)version;
-(NSString *)getDiagnostics;
@end

@interface H5LCModel : NSObject <H5LCExport> { @public Memory mem; }
@property(nonatomic,copy) NSString *message;
@property(nonatomic) uint64_t lastInvalid;
@property(nonatomic) BOOL lastWasFresh;
-(NSString *)selfTest;
-(void)run:(NSString*)value type:(NSString*)type from:(NSString*)start to:(NSString*)end fresh:(BOOL)fresh;
@end
@implementation H5LCModel
-(instancetype)init { if((self=[super init]))_message=@"等待扫描";return self; }
-(void)clearResults {mem.clear();self.lastInvalid=0;self.message=@"已清除结果";}
-(long)getResultsCount {return (long)mem.hits.size();}
-(void)setFloatTolerance:(NSString *)value {double d=value.doubleValue;mem.tolerance=std::isfinite(d)&&d>=0?d:0;}
-(BOOL)require:(double)version { return version<=8.0; } // core API only; not all original H5GG extensions
-(void)run:(NSString*)value type:(NSString*)type from:(NSString*)start to:(NSString*)end fresh:(BOOL)fresh {
 Value v; uint64_t from=A(start),to=A(end);
 BOOL zeroStart=[start isEqualToString:@"0"]||[start isEqualToString:@"0x0"]||[start isEqualToString:@"0x00000000"];
 if(!parse(C(value),kind(C(type)),v)|| (!from&&!zeroStart) || !to || from>=to){self.message=@"输入无效：数值、类型或地址范围";return;}
 if(!fresh&&mem.scanned&&v.type!=mem.resultType){self.message=@"筛选类型须与首次搜索相同；如需改变类型请新搜";return;}
 self.lastInvalid=0;self.lastWasFresh=fresh;
 @try {
  try { if(fresh)mem.fresh(v,from,to); else mem.refine(v,from,to); }
  catch(const std::exception&){self.message=@"扫描未完成：内存不足或引擎异常";mem.stats.limited=true;return;}
 } @catch(NSException *e){self.message=e.reason?:@"扫描异常";return;}
 if(fresh)self.message=mem.hits.empty()?@"新搜无结果":@"新搜完成";
 else if(mem.hits.empty())self.message=@"旧地址无匹配；当前值可点「新搜」重新定位";
 else self.message=@"旧地址筛选完成";
}
-(void)searchFresh:(NSString*)value type:(NSString*)type from:(NSString*)start to:(NSString*)end {[self run:value type:type from:start to:end fresh:YES];}
-(void)searchNumber:(NSString*)value type:(NSString*)type from:(NSString*)start to:(NSString*)end {[self run:value type:type from:start to:end fresh:!mem.scanned];}
-(NSArray*)getResults:(int)maxCount skip:(int)skip{
 NSMutableArray *a=[NSMutableArray new];self.lastInvalid=0;
 size_t from=(size_t)MAX(0,skip),limit=(size_t)MAX(0,MIN(maxCount,10000));
 for(size_t i=from;i<mem.hits.size()&&i-from<limit;i++){
   auto address=mem.hits[i];Kind type=mem.resultType;uint8_t b[8]{};bool ok=mem.readCurrent(address,b,size(type));if(!ok)self.lastInvalid++;
   [a addObject:@{@"address":Hex(address),@"type":S(names[int(type)]),@"value":ok?S(format(b,type)):@"", @"valid":@(ok),@"readonly":@(mem.regionFor(address)&&!mem.regionFor(address)->writable)}];
 }return a;
}
-(NSString*)getValue:(NSString*)address type:(NSString*)type{
 Kind k=kind(C(type));uint8_t b[8]{};if(!size(k)||!mem.readCurrent(A(address),b,size(k)))return @"";return S(format(b,k));
}
-(BOOL)setValue:(NSString*)address value:(NSString*)value type:(NSString*)type{
 Value v;if(!parse(C(value),kind(C(type)),v)){self.message=@"写入参数无效";return NO;}
 BOOL ok=Memory::write(A(address),v);mem.stats.verified=ok?1:0;mem.stats.failed=ok?0:1;
 self.message=ok?@"写入并立即回读验证成功":@"地址失效 / 不可写 / 回读不一致";return ok;
}
-(int)editAll:(NSString*)value type:(NSString*)type{
 Value v;if(!parse(C(value),kind(C(type)),v)||mem.hits.empty()||mem.hits.size()>512){self.message=@"批量修改需先筛选至1～512条";return 0;}
 mem.stats.verified=0;mem.stats.failed=0;
 for(auto address:mem.hits){if(mem.resultType==v.type&&Memory::write(address,v))mem.stats.verified++;else mem.stats.failed++;}
 self.message=@"批量写入完成（仅计回读成功）";return (int)mem.stats.verified;
}
-(NSString*)getDiagnostics{
 auto &s=mem.stats;
 NSString *cover=[NSString stringWithFormat:@"扫描 %.0f/%.0f MB (%llu/%llu区) · 跳过页 %llu",s.freshBytes/1048576.0,s.plannedBytes/1048576.0,(unsigned long long)s.scannedRegions,(unsigned long long)s.regions,(unsigned long long)s.freshUnreadable];
 NSString *refine=self.lastWasFresh?@"":[NSString stringWithFormat:@"｜回读 %llu/%llu",(unsigned long long)s.checked,(unsigned long long)s.oldCount];
 NSString *eng=[NSString stringWithFormat:@"原版范围外：%llu条 · %.0f MB｜初扫映射 %llu / 复制 %llu",(unsigned long long)mem.aboveOriginalCount(),s.aboveOriginalBytes/1048576.0,(unsigned long long)s.freshReads.mapped,(unsigned long long)s.freshReads.copied];
 NSString *extra=[NSString stringWithFormat:@"映射失败 %llu · 不可读 %llu · 只读区 %.0f MB%@",(unsigned long long)s.reads.mapFailed,(unsigned long long)s.unreadable,(s.readOnlyBytes+s.excludedReadOnlyBytes)/1048576.0,mem.includeReadOnly?@"(含)":@"(未扫)"];
 NSString *warning=s.limited?@"\n扫描不完整：达到候选或资源上限":(s.enumerationIncomplete?@"\n内存区域枚举未完成。":@"");
 return [NSString stringWithFormat:@"%@\n结果 %zu%@ · 列表失效 %llu\n%@\n%@\n%@%@",self.message,mem.hits.size(),refine,(unsigned long long)self.lastInvalid,cover,eng,extra,warning];
}
-(NSString*)selfTest{
 vm_address_t p=0; if(vm_allocate(mach_task_self(),&p,vm_page_size,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS)return @"自检失败：无法分配测试页";
 Value oldv,newv;parse("100",Kind::I32,oldv);parse("125",Kind::I32,newv);
 auto runMode=[&](ReadMode mode,bool& mapped){
    Memory tmp;tmp.mode=mode;uint64_t moving=p+3,unchanged=p+64;
    bool ok=Memory::write(moving,oldv)&&Memory::write(unchanged,oldv);
    tmp.fresh(oldv,p,p+vm_page_size);ok=ok&&tmp.hits.size()==2;
    mapped=tmp.stats.reads.mapped>0;
    ok=ok&&Memory::write(moving,newv);
    uint8_t b[8]{};bool refreshed=tmp.readCurrent(moving,b,4)&&matches(b,newv);
    ok=ok&&refreshed&&tmp.hits.size()==2;
    tmp.refine(newv,p,p+vm_page_size);return ok&&tmp.hits.size()==1&&tmp.hits[0]==moving;
 };
 bool mapped=false,copiedMapped=false;
 bool compatOK=runMode(ReadMode::Compatible,mapped),copyOK=runMode(ReadMode::Copy,copiedMapped);
 vm_deallocate(mach_task_self(),p,vm_page_size);
 return [NSString stringWithFormat:@"自检100→125：兼容%@（%@），复制%@",compatOK?@"通过":@"失败",mapped?@"映射成功":@"使用回退",copyOK?@"通过":@"失败"];
}
@end

@interface H5LCWindow : UIWindow
@property(nonatomic,weak) UIView *panel;
@property(nonatomic,weak) UIView *bubble;
@end
@implementation H5LCWindow
-(UIView*)hitTest:(CGPoint)p withEvent:(UIEvent*)e {
 if(self.rootViewController.presentedViewController)return [super hitTest:p withEvent:e];
 for(UIView *v in @[self.panel?:[UIView new],self.bubble?:[UIView new]]) {
   if(v.superview && !v.hidden){UIView *hit=[v hitTest:[self convertPoint:p toView:v] withEvent:e];if(hit)return hit;}
 }return nil;
}
@end
@interface H5LCRoot : UIViewController
@end
@implementation H5LCRoot
-(UIInterfaceOrientationMask)supportedInterfaceOrientations{return UIInterfaceOrientationMaskAll;}
@end
@interface H5LC : NSObject <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,strong) H5LCWindow *win;
@property(nonatomic,weak) UIWindow *game;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIButton *bubble;
@property(nonatomic,strong) UITextField *value;
@property(nonatomic,strong) UITextField *start;
@property(nonatomic,strong) UITextField *end;
@property(nonatomic,strong) UIButton *type;
@property(nonatomic,strong) UIButton *modeButton;
@property(nonatomic,strong) UIButton *regionsButton;
@property(nonatomic) BOOL compatible;
@property(nonatomic) BOOL allReadable;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) NSArray *rows;
@property(nonatomic,strong) H5LCModel *model;
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,strong) NSMutableArray<UIButton*> *actions;
@property(nonatomic,copy) NSString *selectedAddress;
@property(nonatomic) Kind chosen;
@property(nonatomic) BOOL busy;
@property(nonatomic) BOOL open;
@end
@implementation H5LC
-(UIButton*)button:(NSString*)t action:(SEL)a {
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:t forState:UIControlStateNormal];
 b.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];b.titleLabel.adjustsFontSizeToFitWidth=YES;b.titleLabel.minimumScaleFactor=.6;
 b.backgroundColor=[UIColor colorWithWhite:.19 alpha:1];[b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];b.layer.cornerRadius=7;
 [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];return b;
}
-(UITextField*)field:(NSString*)text placeholder:(NSString*)placeholder{
 UITextField *f=[UITextField new];f.backgroundColor=[UIColor colorWithWhite:.13 alpha:1];f.textColor=UIColor.whiteColor;f.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];f.borderStyle=UITextBorderStyleRoundedRect;f.text=text;f.placeholder=placeholder;f.clearButtonMode=UITextFieldViewModeWhileEditing;f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;return f;
}
-(void)install{
 self.model=[H5LCModel new];self.compatible=YES;self.allReadable=NO;self.rows=@[];self.chosen=Kind::I32;self.queue=dispatch_queue_create("h5lc.scanner",DISPATCH_QUEUE_SERIAL);
 NSTimer *timer=[NSTimer timerWithTimeInterval:3 target:self selector:@selector(tick:) userInfo:nil repeats:YES];[NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foreground:) name:UIApplicationDidBecomeActiveNotification object:nil];
 [self tick:nil];
}
-(void)foreground:(NSNotification*)n {[self tick:nil];}
-(UIWindow*)findGame{
 UIWindow *best=nil;CGFloat maxArea=0;
 for(UIScene *s in UIApplication.sharedApplication.connectedScenes){
   if(![s isKindOfClass:UIWindowScene.class]||s.activationState!=UISceneActivationStateForegroundActive)continue;
   for(UIWindow *w in ((UIWindowScene*)s).windows){
      if(w==self.win||w.hidden||w.alpha<.01||[NSStringFromClass(w.class) containsString:@"Keyboard"]||[NSStringFromClass(w.class) containsString:@"TextEffects"])continue;
      if(w.isKeyWindow&&w.windowLevel<UIWindowLevelAlert)return w;CGFloat area=w.bounds.size.width*w.bounds.size.height;if(area>maxArea){maxArea=area;best=w;}
   }
 }
 if(!best){UIWindow *w=UIApplication.sharedApplication.keyWindow;if(w!=self.win)best=w;}
 return best;
}
-(void)tick:(NSTimer*)timer{
 if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 UIWindow *g=self.game; if(!g||g.hidden||!self.open)g=[self findGame];if(!g)return;
 if(!self.win || self.win.windowScene!=g.windowScene){[self.win setHidden:YES];self.game=g;[self setup:g];}
 self.game=g;
 CGRect bounds=g.windowScene?g.windowScene.coordinateSpace.bounds:g.bounds;
 if(!CGRectEqualToRect(self.win.frame,bounds)){self.win.frame=bounds;[self layout];}
 CGFloat top=UIWindowLevelAlert;
 for(UIWindow *w in g.windowScene.windows)if(w!=self.win&&!w.hidden&&isfinite(w.windowLevel))top=MAX(top,w.windowLevel);
 if(self.win.windowLevel<=top)self.win.windowLevel=top+1;
 self.win.hidden=NO;
}
-(void)setup:(UIWindow*)g{
 self.open=NO;self.win=g.windowScene?[[H5LCWindow alloc]initWithWindowScene:g.windowScene]:[[H5LCWindow alloc]initWithFrame:g.bounds];
 H5LCRoot *root=[H5LCRoot new];root.view.backgroundColor=UIColor.clearColor;self.win.rootViewController=root;self.win.backgroundColor=UIColor.clearColor;self.win.opaque=NO;
 self.bubble=[self button:@"H5" action:@selector(toggle)];self.bubble.backgroundColor=[UIColor colorWithRed:.10 green:.38 blue:.26 alpha:.93];[root.view addSubview:self.bubble];self.win.bubble=self.bubble;
 self.panel=[UIView new];self.panel.backgroundColor=[UIColor colorWithRed:.06 green:.10 blue:.14 alpha:.97];self.panel.layer.cornerRadius=12;self.panel.clipsToBounds=YES;self.panel.hidden=YES;[root.view addSubview:self.panel];self.win.panel=self.panel;
 UILabel *title=[UILabel new];title.text=@"H5GG · LC 0.3";title.textColor=UIColor.whiteColor;title.font=[UIFont boldSystemFontOfSize:15];title.tag=91;[self.panel addSubview:title];
 UIButton *close=[self button:@"关闭" action:@selector(toggle)];close.tag=92;[self.panel addSubview:close];
 self.modeButton=[self button:self.compatible?@"兼容读":@"复制读" action:@selector(changeReadMode)];[self.panel addSubview:self.modeButton];
 self.regionsButton=[self button:self.allReadable?@"可读区":@"可写区" action:@selector(changeRegions)];[self.panel addSubview:self.regionsButton];
 self.value=[self field:@"" placeholder:@"数值"];self.start=[self field:@"0x0" placeholder:@"起始"];self.end=[self field:@"0x800000000000" placeholder:@"结束"];
 [self.panel addSubview:self.value];[self.panel addSubview:self.start];[self.panel addSubview:self.end];
 self.type=[self button:@"I32" action:@selector(changeType)];[self.panel addSubview:self.type];
 self.actions=[NSMutableArray new];
 NSArray *titles=@[@"新搜",@"筛选",@"刷新",@"清除",@"改选中",@"全改",@"自检",@"脚本"];
 NSArray *selectors=@[@"fresh",@"refine",@"refresh",@"clear",@"edit",@"editAll",@"selfTest",@"script"];
 for(NSUInteger i=0;i<titles.count;i++){UIButton *b=[self button:titles[i] action:NSSelectorFromString(selectors[i])];[self.actions addObject:b];[self.panel addSubview:b];}
 self.status=[UILabel new];self.status.textColor=[UIColor colorWithWhite:.86 alpha:1];self.status.font=[UIFont systemFontOfSize:10];self.status.numberOfLines=0;[self.panel addSubview:self.status];self.status.text=@"新搜：重新扫描映射区；筛选：仅旧地址。";
 self.table=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStylePlain];self.table.dataSource=self;self.table.delegate=self;self.table.backgroundColor=[UIColor colorWithWhite:.08 alpha:1];self.table.rowHeight=36;self.table.separatorColor=[UIColor colorWithWhite:.19 alpha:1];[self.panel addSubview:self.table];
 [self layout];self.win.hidden=NO;
}
-(void)layout{
 CGRect r=self.win.bounds;CGFloat w=MIN(540,r.size.width-16),h=MIN(470,r.size.height-16);
 self.bubble.frame=CGRectMake(12,MAX(10,self.win.safeAreaInsets.top+8),44,40);
 self.panel.frame=CGRectMake((r.size.width-w)/2,(r.size.height-h)/2,w,h);
 [self.panel viewWithTag:91].frame=CGRectMake(10,4,MAX(70,w-200),27);[self.panel viewWithTag:92].frame=CGRectMake(w-56,4,48,27);
 self.modeButton.frame=CGRectMake(w-122,4,62,27);self.regionsButton.frame=CGRectMake(w-188,4,62,27);
 self.value.frame=CGRectMake(8,35,w*.62-10,30);self.type.frame=CGRectMake(w*.62,35,w*.38-8,30);
 self.start.frame=CGRectMake(8,69,(w-20)/2,28);self.end.frame=CGRectMake(w/2+2,69,(w-20)/2,28);
 CGFloat bw=(w-24)/4;
 for(NSUInteger i=0;i<self.actions.count;i++)self.actions[i].frame=CGRectMake(8+(i%4)*(bw+3),101+(i/4)*30,bw,27);
 self.status.frame=CGRectMake(8,163,w-16,93);self.table.frame=CGRectMake(8,259,w-16,MAX(0,h-267));
}
-(void)toggle{
 if(self.open){[self.panel endEditing:YES];self.panel.hidden=YES;self.bubble.hidden=NO;self.open=NO;[self.game makeKeyWindow];}
 else {self.open=YES;self.panel.hidden=NO;self.bubble.hidden=YES;[self.win makeKeyWindow];[self layout];[self refresh];}
}
-(void)changeReadMode {
 if(self.busy)return;self.compatible=!self.compatible;[self.modeButton setTitle:self.compatible?@"兼容读":@"复制读" forState:UIControlStateNormal];
 BOOL compatible=self.compatible;[self run:^(H5LCModel*m){m->mem.mode=compatible?ReadMode::Compatible:ReadMode::Copy;m.message=compatible?@"兼容读：映射优先，失败回退；请新搜":@"复制读：直接回读内存；请新搜";}];
}
-(void)changeRegions {
 if(self.busy)return;self.allReadable=!self.allReadable;[self.regionsButton setTitle:self.allReadable?@"可读区":@"可写区" forState:UIControlStateNormal];
 BOOL all=self.allReadable;[self run:^(H5LCModel*m){m->mem.includeReadOnly=all;[m clearResults];m.message=all?@"含只读非执行区，仅可写区能修改；请新搜":@"仅可写非执行区域；请新搜";}];
}
-(void)changeType {if(self.busy)return;self.chosen=Kind((int(self.chosen)+1)%10);[self.type setTitle:S(names[int(self.chosen)]) forState:UIControlStateNormal];}
-(void)run:(void(^)(H5LCModel*))op {
 if(self.busy)return;self.busy=YES;[self.panel endEditing:YES];self.status.text=@"正在处理，请稍候…";for(UIButton *b in self.actions)b.enabled=NO;
 H5LCModel *m=self.model;
 dispatch_async(self.queue,^{@autoreleasepool{
   @try{op(m);} @catch(NSException *e){m.message=e.reason?:@"操作失败";}
   NSArray *rows=[m getResults:200 skip:0];NSString *status=[m getDiagnostics];
   dispatch_async(dispatch_get_main_queue(),^{self.busy=NO;self.rows=rows;self.selectedAddress=nil;self.status.text=status;[self.table reloadData];for(UIButton *b in self.actions)b.enabled=YES;});
 }});
}
-(void)fresh{NSString *v=self.value.text,*t=S(names[int(self.chosen)]),*a=self.start.text,*b=self.end.text;[self run:^(H5LCModel*m){[m searchFresh:v type:t from:a to:b];}];}
-(void)refine{NSString *v=self.value.text,*t=S(names[int(self.chosen)]),*a=self.start.text,*b=self.end.text;[self run:^(H5LCModel*m){if(!m->mem.scanned){m.message=@"请先新搜";return;}[m run:v type:t from:a to:b fresh:NO];}];}
-(void)refresh{[self run:^(H5LCModel*m){m.message=@"已刷新列表；全部候选地址保持不变";}];}
-(void)clear{[self run:^(H5LCModel*m){[m clearResults];}];}
-(void)edit{if(!self.selectedAddress){self.status.text=@"请先选中一条结果，再输入新数值";return;}NSString *a=self.selectedAddress,*v=self.value.text,*t=S(names[int(self.chosen)]);[self run:^(H5LCModel*m){[m setValue:a value:v type:t];}];}
-(void)editAll{
 NSString *v=self.value.text,*t=S(names[int(self.chosen)]);
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"批量修改" message:@"仅用于本地单机数据。最多512条，错误地址可能造成游戏崩溃。" preferredStyle:UIAlertControllerStyleAlert];
 [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 [alert addAction:[UIAlertAction actionWithTitle:@"确认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){[self run:^(H5LCModel*m){[m editAll:v type:t];}];}]];
 [self.win.rootViewController presentViewController:alert animated:YES completion:nil];
}
-(void)selfTest{[self run:^(H5LCModel*m){m.message=[m selfTest];}];}
-(void)script{
 NSString *script=UIPasteboard.generalPasteboard.string;if(!script.length||script.length>256*1024){self.status.text=@"请先复制不超过256KB的本地JS脚本";return;}
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"运行剪贴板 JS？" message:@"仅支持本地可信脚本及核心 h5gg 调用；不支持网页UI和跨进程。" preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 [a addAction:[UIAlertAction actionWithTitle:@"运行" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act){[self run:^(H5LCModel*m){
    JSContext *ctx=[JSContext new];ctx[@"h5gg"]=m;__block NSString *err=nil;ctx.exceptionHandler=^(JSContext*c,JSValue*e){err=[e toString];};[ctx evaluateScript:script];m.message=err?:@"本地 JS 执行完成";
 }];}]];
 [self.win.rootViewController presentViewController:a animated:YES completion:nil];
}
-(NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)section{return self.rows.count;}
-(UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)i{
 UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"row"];if(!c)c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
 NSDictionary *r=self.rows[i.row];c.backgroundColor=[UIColor colorWithWhite:.10 alpha:1];c.textLabel.textColor=UIColor.whiteColor;c.detailTextLabel.textColor=[UIColor lightGrayColor];
 c.textLabel.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];c.detailTextLabel.font=[UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
 c.textLabel.text=[r[@"valid"] boolValue]?r[@"value"]:@"地址已失效 / 不可读";c.detailTextLabel.text=[NSString stringWithFormat:@"%@  %@%@",r[@"address"],r[@"type"],[r[@"readonly"] boolValue]?@" 只读":@""];return c;
}
-(void)tableView:(UITableView*)t didSelectRowAtIndexPath:(NSIndexPath*)i{
 NSDictionary*r=self.rows[i.row];if(![r[@"valid"] boolValue]){self.status.text=@"该地址已失效，请重新全搜";return;}
 self.selectedAddress=r[@"address"];self.chosen=kind(C(r[@"type"]));[self.type setTitle:r[@"type"] forState:UIControlStateNormal];self.value.text=r[@"value"];self.status.text=[NSString stringWithFormat:@"已选 %@%@",self.selectedAddress,[r[@"readonly"] boolValue]?@"（只读，不允许修改）":@"，输入新数值后点「改选中」"];
}
@end
__attribute__((constructor)) static void entry(void){dispatch_async(dispatch_get_main_queue(),^{static H5LC *lc=nil;if(!lc){lc=[H5LC new];[lc install];}});}
