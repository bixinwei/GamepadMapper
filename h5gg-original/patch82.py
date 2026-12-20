from pathlib import Path
import sys
root=Path(sys.argv[1])
def rep(s,a,b):
    assert a in s,a
    return s.replace(a,b,1)
p=root/'version.h';p.write_text(rep(p.read_text(),'H5GG_VERSION 8.1','H5GG_VERSION 8.2'))
p=root/'h5gg.h';s=p.read_text()
a=s.index('        timer=dispatch_source_create(')
b=s.index('    });',a)
s=s[:a]+'''        timer=LCCreateFreezeTimer(&LCSharedLocks());
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification* n){LCSharedLocks().clear("background");}];
'''+s[b:]
s=rep(s,'-(int)getLockedCount;','-(int)getLockedCount;\n-(NSDictionary*)getLockDiagnostics;')
s=rep(s,'-(int)getLockedCount { return (int)LCSharedLocks().count(); }','''-(int)getLockedCount { return (int)LCSharedLocks().count(); }
-(NSDictionary*)getLockDiagnostics {
    auto d=LCSharedLocks().diagnostics();
    return @{@"active":@(d.active),@"ticks":@(d.ticks),@"overwrites":@(d.overwrites),
        @"restores":@(d.restores),@"mismatches":@(d.mismatches),@"dropped":@(d.dropped),
        @"readErrors":@(d.readErrors),@"writeErrors":@(d.writeErrors),@"reason":[NSString stringWithUTF8String:d.reason]};
}''')
s=rep(s,'UInt8 valuebuf[8]={0};\n        BOOL readOK=self.engine->JJReadMemory(valuebuf, (UInt64)address, jjtype);','''alignas(8) UInt8 valuebuf[8]={0},lockedbuf[8]={0},desired[8]={0};
        int lockedType=0;
        BOOL locked=LCSharedLocks().readActive((UInt64)address,lockedType,lockedbuf,desired);
        BOOL readOK;
        if(locked && lockedType==jjtype) {memcpy(valuebuf,lockedbuf,JJ_Search_Type_Len[jjtype]);readOK=YES;}
        else readOK=self.engine->JJReadMemory(valuebuf,(UInt64)address,jjtype);
        NSString* lockType=locked?[self jjtype2ggtype:lockedType]:@"";''')
s=rep(s,'@"type" : ggtype,','''@"type" : ggtype,
            @"lockType":lockType,
            @"lockLive":locked?[self formartValue:lockedbuf byType:lockType]:@"",
            @"lockTarget":locked?[self formartValue:desired byType:lockType]:@"",''')
s=rep(s,'UInt8 valuebuf[8];\n    if(!self.engine->JJReadMemory(valuebuf, addr, jjtype))','''alignas(8) UInt8 valuebuf[8]={0},actual[8]={0};
    int lockedType=0;
    if(LCSharedLocks().readActive(addr,lockedType,actual) && lockedType==jjtype)
        return [self formartValue:actual byType:type];
    if(!self.engine->JJReadMemory(valuebuf, addr, jjtype))''')
s=s.replace('[H5GG-LC 8.1]','[H5GG-LC 8.2]')
p.write_text(s)
for name,en in [('Index.html',False),('Index-en.html',True)]:
    p=root/name;s=p.read_text()
    old='''        if(results[i].type=='F32' || results[i].type=='F64')
            results[i].value = '('+results[i].value+')';
        var locked=typeof h5gg.isLocked==="function" && h5gg.isLocked(results[i].address);
        var row = '<tr address="'+results[i].address+'" datatype="'+results[i].type+'" datavalue="'+results[i].value+'"><td>'+(from+i+1)+'. '+results[i].address+(locked?' 🔒':'')+'<br/><font>'+results[i].value+'</font></td></tr>';'''
    target='Target: ' if en else '目标: '
    new='''        var r=results[i], locked=!!r.lockType;
        // Show only the native actual read-back, never substitute the desired value.
        var type=locked?r.lockType:r.type, value=locked?r.lockLive:r.value;
        var show=(type==='F32'||type==='F64')?'('+value+')':value;
        var mismatch=locked && String(r.lockLive)!==String(r.lockTarget);
        var detail=mismatch?' <small style="color:#bb4500">('''+target+''' '+r.lockTarget+')</small>':'';
        var row = '<tr address="'+r.address+'" datatype="'+type+'" datavalue="'+value+'"><td>'+(from+i+1)+'. '+r.address+(locked?' 🔒':'')+'<br/><font>'+show+'</font>'+detail+'</td></tr>';'''
    s=rep(s,old,new)
    a=s.index('function refreshLockCount()')
    b=s.index('function unlockAllValues()',a)
    labels=('Locked: ',' Restored: ',' Drops: ','Ticks: ','Overwrites: ','Restored: ','Immediate overwrite: ','Dropped: ','Read errors: ','Write errors: ','Status: ') if en else ('锁定:',' 恢复:',' 失效:','检查次数: ','发现覆盖: ','成功恢复: ','写后立即覆盖: ','自动失效: ','读取失败: ','写入失败: ','状态: ')
    reasons='''{"none":"normal","mapping_changed":"mapping changed or unwritable","overwritten_immediately":"game immediately overwrote value","read_failed":"read failed","write_failed":"write failed","background":"cleared in background","manual":"unlocked","invalid_address":"invalid address","limit":"16-lock limit","overlap":"overlapping lock"}''' if en else '''{"none":"正常","mapping_changed":"内存映射变化或不可写","overwritten_immediately":"游戏立即覆盖","read_failed":"读取失败","write_failed":"写入失败","background":"后台自动解除","manual":"已解除","invalid_address":"无效地址","limit":"已达16项上限","overlap":"地址重叠"}'''
    unlock='Unlock all' if en else '解锁全部'
    s=s[:a]+f'''function refreshLockCount() {{
    if(typeof h5gg==="undefined" || typeof h5gg.getLockDiagnostics!=="function") return;
    var d=h5gg.getLockDiagnostics();
    $("#unlock_all").text("{unlock} ("+d.active+")").toggle(d.active>0);
    $("#lock_status").text("{labels[0]}"+d.active+"{labels[1]}"+d.restores+"{labels[2]}"+d.dropped)
        .toggle(d.active>0 || d.dropped>0 || d.mismatches>0 || d.reason!=="none");
}}
function showLockDiagnostics() {{
    if(typeof h5gg.getLockDiagnostics!=="function") return;
    var d=h5gg.getLockDiagnostics(),reason={reasons};
    alert("{labels[3]}"+d.ticks+"\\n{labels[4]}"+d.overwrites+"\\n{labels[5]}"+d.restores+
        "\\n{labels[6]}"+d.mismatches+"\\n{labels[7]}"+d.dropped+
        "\\n{labels[8]}"+d.readErrors+"\\n{labels[9]}"+d.writeErrors+"\\n{labels[10]}"+(reason[d.reason]||d.reason));
}}
'''+s[b:]
    s=rep(s,'   refreshLockCount();\n   $("table#resultList tr").remove();','   $("table#resultList tr").remove();')
    s=rep(s,'    loadResults(0, currentCount);','    loadResults(0, currentCount);\n    refreshLockCount();')
    x=s.index('<button id="unlock_all"')
    x=s.index('</button>',x)+len('</button>')
    s=s[:x]+f'\n<p id="lock_status" style="display:none;color:#265b9c;font-size:11px;margin:2px 0;cursor:pointer" onclick="showLockDiagnostics()"></p>'+s[x:]
    p.write_text(s)
