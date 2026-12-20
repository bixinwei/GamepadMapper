from pathlib import Path
import sys
root=Path(sys.argv[1])
def rep(s,old,new,n=1):
    assert s.count(old)>=n,old
    return s.replace(old,new,n)
p=root/'version.h'; p.write_text(rep(p.read_text(),'H5GG_VERSION 8.0','H5GG_VERSION 8.1'))
p=root/'Tweak.mm';s=p.read_text()
s=rep(s,'UIWindow* floatWindow=NULL;','__weak UIWindow* floatWindow=nil; // Existing game window, not a new window.')
a=s.index('void showFloatWindowContinue(bool show)')
b=s.index('void initFloatButton(void (^callback)(void))',a)
s=s[:a]+'''// Attach the menu to the existing game window. Never replace its root
// controller, change its size, orientation, visibility or key-window status.
static BOOL LCIsGameWindow(UIWindow* w) {
    if(!w || w.hidden || w.alpha<0.01 || !w.rootViewController ||
       CGRectIsEmpty(w.bounds) || w.windowLevel>UIWindowLevelNormal) return NO;
    NSString* name=NSStringFromClass(w.class);
    return ![name containsString:@"TextEffects"] && ![name containsString:@"Keyboard"] &&
           ![name containsString:@"FloatWindow"];
}
static UIWindow* LCGameHost() {
    UIApplication* app=UIApplication.sharedApplication;
    UIWindow* best=nil; CGFloat bestArea=0;
    for(UIScene* scene in app.connectedScenes) {
        if(![scene isKindOfClass:UIWindowScene.class] ||
           (scene.activationState!=UISceneActivationStateForegroundActive &&
            scene.activationState!=UISceneActivationStateForegroundInactive)) continue;
        for(UIWindow* w in ((UIWindowScene*)scene).windows) {
            if(!LCIsGameWindow(w)) continue;
            if(w.isKeyWindow) return w;
            CGFloat area=w.bounds.size.width*w.bounds.size.height;
            if(area>bestArea) {best=w;bestArea=area;}
        }
    }
    if(LCIsGameWindow(app.keyWindow)) return app.keyWindow;
    if(LCIsGameWindow(floatWindow)) return floatWindow;
    return best;
}
static CGSize LCOverlaySize=CGSizeZero;
static NSTimer* LCHostTimer=nil;
static void LCRefreshHost() {
    UIWindow* host=LCGameHost();
    if(!host) return;
    BOOL moved=floatWindow!=host;
    floatWindow=host;
    if(floatH5 && floatH5.superview!=host) {[host addSubview:floatH5];moved=YES;}
    if(floatBtn && floatBtn.superview!=host) {[host addSubview:floatBtn];moved=YES;}
    if(floatH5 && (moved || !CGSizeEqualToSize(LCOverlaySize,host.bounds.size)))
        onScreenLayoutChange(host.bounds.size);
    LCOverlaySize=host.bounds.size;
    if(moved) {
        if(floatH5 && !floatH5.hidden) [host bringSubviewToFront:floatH5];
        if(floatBtn) [host bringSubviewToFront:floatBtn];
    }
}
void showFloatWindowContinue(bool show) {
    UIWindow* host=LCGameHost();
    if(!host) return;
    floatWindow=host;
    if(show && !floatH5) {
        floatH5=initFloatMenu(host);
        floatH5.hidden=YES;
        [host addSubview:floatH5];
    }
    if(floatH5) {
        if(!show) [floatH5 endEditing:YES];
        floatH5.hidden=!show;
    }
    LCRefreshHost();
    if(show && floatH5) [host bringSubviewToFront:floatH5];
    if(floatBtn) [host bringSubviewToFront:floatBtn];
}
void showFloatWindow(bool show) {
    // The built-in HTML and jQuery are embedded, so opening them needs no network check.
    showFloatWindowContinue(show);
}

'''+s[b:]
s=rep(s,'UIWindow *window = [UIApplication sharedApplication].keyWindow;','UIWindow *window = LCGameHost();')
s=rep(s,'[window addSubview:floatBtn];','''floatBtn.keepWindow=YES;
    [window addSubview:floatBtn];
    LCRefreshHost();
    if(!LCHostTimer) {
        LCHostTimer=[NSTimer timerWithTimeInterval:0.75 repeats:YES block:^(NSTimer* t){LCRefreshHost();}];
        [[NSRunLoop mainRunLoop] addTimer:LCHostTimer forMode:NSRunLoopCommonModes];
    }''')
s=rep(s,'bool show = floatWindow ? floatWindow.isHidden : YES;','bool show = !floatH5 || floatH5.hidden;')
s=s.replace('win.frame.size','win.bounds.size')
# Avoid retaining an old host through the JavaScript layout callback.
s=rep(s,'onScreenLayoutChange(win.bounds.size);','onScreenLayoutChange(floatH5.window.bounds.size);')
p.write_text(s)
p=root/'h5gg.h';s=p.read_text()
s=rep(s,'#include "LCSelfTest.h"','''#include "LCFreeze.h"
#include "LCSelfTest.h"

static LCValueLocks& LCSharedLocks() { static LCValueLocks locks; return locks; }
static uint64_t LCLockAddress(NSString* address) {
    const char* str=address.UTF8String;
    if(!str || !*str || *str=='-') return 0;
    char* end=nullptr; errno=0;
    uint64_t n=strtoull(str,&end,[address hasPrefix:@"0x"]?16:10);
    return errno || end==str || *end ? 0 : n;
}
static void LCStartLockTimer() {
    static dispatch_once_t once;
    static dispatch_source_t timer;
    dispatch_once(&once,^{
        timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_queue_create("org.h5gg.local-locks",DISPATCH_QUEUE_SERIAL));
        dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),50*NSEC_PER_MSEC,10*NSEC_PER_MSEC);
        dispatch_source_set_event_handler(timer,^{LCSharedLocks().tick();});
        dispatch_resume(timer);
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification* n){LCSharedLocks().clear();}];
    });
}
''')
s=rep(s,'JSExportAs(setValue, -(BOOL)setValue:(NSString*)address param2:(NSString*)value param3:(NSString*)type);','''JSExportAs(setValue, -(BOOL)setValue:(NSString*)address param2:(NSString*)value param3:(NSString*)type);
JSExportAs(lockValue, -(BOOL)lockValue:(NSString*)address param2:(NSString*)value param3:(NSString*)type);
JSExportAs(getLockedValue, -(NSString*)getLockedValue:(NSString*)address param2:(NSString*)type);
-(BOOL)isLocked:(NSString*)address;
-(BOOL)unlockValue:(NSString*)address;
-(int)getLockedCount;
-(int)unlockAll;''')
a=s.index('-(int)editAll:(NSString*)value param3:(NSString*)type\n{')
s=s[:a]+'''-(BOOL)lockValue:(NSString*)address param2:(NSString*)value param3:(NSString*)type
{
    if(self.targetport!=mach_task_self() || !value.length) return NO;
    uint64_t addr=LCLockAddress(address);
    alignas(8) uint8_t bytes[8]={};
    int jjtype=[self parseValue:bytes from:value byType:type];
    if(!addr || !jjtype) return NO;
    LCStartLockTimer();
    return LCSharedLocks().set(addr,jjtype,bytes);
}
-(NSString*)getLockedValue:(NSString*)address param2:(NSString*)type {
    alignas(8) uint8_t bytes[8]={};
    int jjtype=[self ggtype2jjtype:type];
    if(!jjtype || !LCSharedLocks().get(LCLockAddress(address),jjtype,bytes)) return @"";
    return [self formartValue:bytes byType:type];
}
-(BOOL)isLocked:(NSString*)address { return LCSharedLocks().contains(LCLockAddress(address)); }
-(BOOL)unlockValue:(NSString*)address { return LCSharedLocks().remove(LCLockAddress(address)); }
-(int)getLockedCount { return (int)LCSharedLocks().count(); }
-(int)unlockAll { return (int)LCSharedLocks().clear(); }

'''+s[a:]
s=s.replace("[H5GG-LC 8.0]", "[H5GG-LC 8.1]")
p.write_text(s)
for name,en in [('Index.html',False),('Index-en.html',True)]:
    p=root/name;s=p.read_text()
    err='Lock failed: invalid address, overlap or 16-lock limit.' if en else '锁定失败：地址无效、地址重叠或已达16项上限。'
    title='Unlock all' if en else '解锁全部'
    label='Lock value' if en else '锁定数值'
    s=rep(s,'function showPopView(name, action, type, value)','function showPopView(name, action, type, value, lockAddress)')
    s=rep(s,'    focusDataValueEnd();\n    \n    $("#popup_search_edit")','''    var canLock=!!lockAddress && typeof h5gg!=="undefined" && typeof h5gg.lockValue==="function";
    $("#lock_value_row").toggle(canLock);
    $("#popup_search_edit").css("height",canLock?"174px":"150px");
    $("#lock_value").prop("checked",canLock && h5gg.isLocked(lockAddress));
    if(canLock && h5gg.isLocked(lockAddress)) {
        var saved=h5gg.getLockedValue(lockAddress,h5ggType(type));
        if(saved!=="") $("input#datavalue").val(saved);
    }
    focusDataValueEnd();
    
    $("#popup_search_edit")''')
    s=rep(s,'var value = $("input#datavalue").val();','var value = $("input#datavalue").val();\n        var freeze=canLock && $("#lock_value").prop("checked");')
    s=rep(s,'action(type, value);','action(type, value, freeze);')
    a=s.index('        showPopView(',s.index('var address = $(this).attr("address");'))
    b=s.index('        }, datatype, datavalue);',a)
    block=s[a:b]
    block=rep(block,'function(type, value){','function(type, value, freeze){')
    block=rep(block,'if(!h5gg.setValue(address, value, h5ggType(type))) {','''var ok;
            if(freeze && typeof h5gg.lockValue==="function") {
                ok=h5gg.lockValue(address,value,h5ggType(type));
                if(!ok) alert("'''+err+'''");
            } else {
                if(typeof h5gg.unlockValue==="function") h5gg.unlockValue(address);
                ok=h5gg.setValue(address,value,h5ggType(type));
            }
            if(!ok && !freeze) {''')
    s=s[:a]+block+s[b:].replace('}, datatype, datavalue);','}, datatype, datavalue, address);',1)
    s=rep(s,'function onClickClearResults()\n{','''function refreshLockCount() {
    if(typeof h5gg==="undefined" || typeof h5gg.getLockedCount!=="function") return;
    var n=h5gg.getLockedCount();
    $("#unlock_all").text("'''+title+''' ("+n+")").toggle(n>0);
}
function unlockAllValues() {
    if(typeof h5gg.unlockAll==="function") h5gg.unlockAll();
    onClickRefreshResults();
}
function onClickClearResults()
{''')
    s=rep(s,'function onClickRefreshResults(clean)\n{','function onClickRefreshResults(clean)\n{\n   refreshLockCount();')
    s=rep(s,'var row = \'<tr address=', '''var locked=typeof h5gg.isLocked==="function" && h5gg.isLocked(results[i].address);
        var row = '<tr address=''')
    s=rep(s,"results[i].address+'<br/>","results[i].address+(locked?' 🔒':'')+'<br/>")
    x=s.index('<button onclick="onClickRefreshResults()">')
    x=s.index('</button>',x)+len('</button>')
    s=s[:x]+f'\n<button id="unlock_all" style="display:none" onclick="unlockAllValues()">{title}</button>'+s[x:]
    x=s.index('id="datavalue"'); x=s.index('<hr/>',x)
    s=s[:x]+f'<label id="lock_value_row" style="display:none;line-height:24px"><input id="lock_value" type="checkbox" />{label}</label>\n'+s[x:]
    p.write_text(s)
