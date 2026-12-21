"""Retain explicit locks across a normal LiveContainer background/foreground cycle."""
from pathlib import Path
import sys
root=Path(sys.argv[1])
def replace(file, a, b):
    p=root/file
    s=p.read_text()
    assert s.count(a)==1,(file,a,s.count(a))
    p.write_text(s.replace(a,b,1))
replace("version.h","H5GG_VERSION 8.4","H5GG_VERSION 8.5")
p=root/"h5gg.h"
s=p.read_text().replace("[H5GG-LC 8.4]","[H5GG-LC 8.5]")
p.write_text(s)
replace("h5gg.h",'''        timer=LCCreateFreezeTimer(&LCSharedLocks());
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification* n){LCSharedLocks().clear("background");}];''','''        timer=LCCreateFreezeTimer(&LCSharedLocks());''')
replace("h5gg.h",'''static void LCStartLockTimer() {''','''// Install on the main thread before the first WebView lock request. Do not
// clear the in-process list on a temporary interruption or background switch.
static void LCInstallLockLifecycle() {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSNotificationCenter* center=NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification* n){LCSharedLocks().pause();}];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification* n){LCSharedLocks().pause();}];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification* n){LCSharedLocks().resume();}];
        if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) LCSharedLocks().pause();
    });
}
static void LCStartLockTimer() {''')
replace("Tweak.mm","    h5gg = [[h5ggEngine alloc] init];","    LCInstallLockLifecycle();\n    h5gg = [[h5ggEngine alloc] init];")
replace("h5gg.h",'@"active":@(d.active),','@"active":@(d.active),@"paused":@(d.paused),')
for name, old, new, suffix in (
    ("Index.html", '"background":"后台自动解除"', '"background_paused":"后台暂停，回到游戏自动恢复"', ' (已暂停)'),
    ("Index-en.html", '"background":"cleared in background"', '"background_paused":"paused in background; resumes in game"', ' (paused)'),
):
    replace(name,old,new)
    replace(name,'+d.dropped)\n        .toggle(d.active>0', '+d.dropped+(d.paused?"'+suffix+'":""))\n        .toggle(d.active>0')
print("PASS: lock lifecycle retains explicit holds, pauses writes and validates on foreground; version 8.5")
