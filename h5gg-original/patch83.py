from pathlib import Path
import sys
root=Path(sys.argv[1])
def rep(s,a,b):
    assert a in s,a
    return s.replace(a,b,1)
p=root/'version.h';p.write_text(rep(p.read_text(),'H5GG_VERSION 8.2','H5GG_VERSION 8.3'))
p=root/'h5gg.h';s=p.read_text()
s=rep(s,'#include "LCFreeze.h"','#include "LCFreeze.h"\n#include "LCSavedItems.h"')
s=rep(s,'-(NSDictionary*)getLockDiagnostics;','''-(NSDictionary*)getLockDiagnostics;
JSExportAs(trackLearn, -(NSString*)trackLearn:(NSString*)address param2:(NSString*)value param3:(NSString*)type param4:(NSString*)name);
-(NSArray*)trackList;
JSExportAs(trackVerify, -(NSString*)trackVerify:(NSString*)ident withValue:(NSString*)value);
JSExportAs(trackEdit, -(NSString*)trackEdit:(NSString*)ident withValue:(NSString*)value);
JSExportAs(trackCommand, -(NSString*)trackCommand:(NSString*)ident action:(NSString*)action);''')
a=s.index('-(int)editAll:(NSString*)value param3:(NSString*)type\n{')
s=s[:a]+'''-(NSString*)trackLearn:(NSString*)address param2:(NSString*)value param3:(NSString*)type param4:(NSString*)name {
    if(self.targetport!=mach_task_self() || !value.length)return @"invalid";
    uint64_t addr=LCLockAddress(address);alignas(8) uint8_t bytes[8]={0};
    int t=[self parseValue:bytes from:value byType:type];
    if(!addr || !LCValidType(t))return @"invalid";
    // Explicit choice to track supersedes the old temporary raw-address lock.
    LCSharedLocks().remove(addr);
    return [LCSharedTracker() learn:addr type:t target:[NSData dataWithBytes:bytes length:JJ_Search_Type_Len[t]]
                display:[self formartValue:bytes byType:type] name:name];
}
-(NSArray*)trackList {return [LCSharedTracker() snapshot];}
-(NSString*)trackVerify:(NSString*)ident withValue:(NSString*)value {
    if(!value.length)return @"invalid";
    int type=[LCSharedTracker() typeOf:ident];if(!LCValidType(type))return @"invalid";
    alignas(8) uint8_t bytes[8]={0};
    if([self parseValue:bytes from:value byType:[self jjtype2ggtype:type]]!=type)return @"invalid";
    return [LCSharedTracker() verify:ident observed:[NSData dataWithBytes:bytes length:JJ_Search_Type_Len[type]]];
}
-(NSString*)trackEdit:(NSString*)ident withValue:(NSString*)value {
    if(!value.length)return @"invalid";
    int type=[LCSharedTracker() typeOf:ident];if(!LCValidType(type))return @"invalid";
    NSString* ggtype=[self jjtype2ggtype:type];alignas(8) uint8_t bytes[8]={0};
    if([self parseValue:bytes from:value byType:ggtype]!=type)return @"invalid";
    return [LCSharedTracker() edit:ident target:[NSData dataWithBytes:bytes length:JJ_Search_Type_Len[type]] display:[self formartValue:bytes byType:ggtype]];
}
-(NSString*)trackCommand:(NSString*)ident action:(NSString*)action {return [LCSharedTracker() command:ident action:action];}

'''+s[a:]
s=s.replace('[H5GG-LC 8.2]','[H5GG-LC 8.3]')
p.write_text(s)
p=root/'Tweak.mm';s=p.read_text()
s=rep(s,'void initload()\n{','''void initload()
{
    // Start verified saved items even before the user opens the H5GG menu.
    if(!g_standalone_runmode) (void)LCSharedTracker();''')
p.write_text(s)
for name,en in [('Index.html',False),('Index-en.html',True)]:
    p=root/name;s=p.read_text()
    strings={
      'save':'Save item' if en else '保存修改项','name':'Name this saved item' if en else '给修改项命名（例如阳光）',
      'default':'My item' if en else '我的修改项','panel':'Saved items' if en else '自动修改',
      'instruction':'For a new level, confirm its current value once. The validated path then follows new levels automatically.' if en else '换一关后，只需确认游戏当前数值一次。验证成功后自动追踪。',
      'empty':'Choose a found address and check Save item.' if en else '点击已找到的地址，勾选「保存修改项」。',
      'confirm':'Verify' if en else '确认新关卡','observe':'Enter the actual value shown in the NEW level (not your desired value).' if en else '请输入新关卡当前实际显示的数值（不是你要修改成的数值）。',
      'edit':'Value' if en else '改数值','editPrompt':'New target value' if en else '输入新的目标数值',
      'on':'Enable' if en else '启用','off':'Pause' if en else '暂停','keep':'Maintain' if en else '持续保持','once':'Once/address' if en else '新地址一次',
      'delete':'Delete' if en else '删除','deletePrompt':'Delete this saved item?' if en else '删除此修改项？',
      'pauseAll':'Pause all' if en else '全部暂停','refresh':'Refresh' if en else '刷新','close':'Close' if en else '关闭',
      'paths':' paths' if en else '条指针链','writes':' writes' if en else '次写入',
      'target':'Target: ' if en else '目标：'
    }
    s=rep(s,'function(type, value, freeze){\n            \n            var ok;', '''function(type, value, freeze, saveItem){
            if(saveItem && typeof h5gg.trackLearn==="function") {
                var name=prompt("'''+strings['name']+'''","'''+strings['default']+'''");
                if(name===null) return;
                var code=h5gg.trackLearn(address,value,h5ggType(type),name);
                if(code!=="ok") alert(trackMessage(code));
                else setTimeout(function(){showTrackPanel(true);},30);
                onClickRefreshResults();
                return;
            }
            var ok;''')
    s=rep(s,'$("#lock_value_row").toggle(canLock);','''$("#lock_value_row").toggle(canLock);
    $("#track_save_row").toggle(canLock && typeof h5gg.trackLearn==="function");
    $("#track_save").prop("checked",false);
    // Permanent tracking is separate from the temporary raw-address lock.
    $("#track_save").unbind("change").change(function(){if(this.checked)$("#lock_value").prop("checked",false);});
    $("#lock_value").unbind("change").change(function(){if(this.checked)$("#track_save").prop("checked",false);});''')
    s=rep(s,'var freeze=canLock && $("#lock_value").prop("checked");','var freeze=canLock && $("#lock_value").prop("checked");\n        var saveItem=canLock && $("#track_save").prop("checked");')
    s=rep(s,'action(type, value, freeze);','action(type, value, freeze, saveItem);')
    # Keep the same editor dimensions; the two checkboxes occupy one line.
    x=s.index('id="lock_value_row"');x=s.index('</label>',x)+len('</label>')
    s=s[:x]+f'<label id="track_save_row" style="display:none;line-height:24px;margin-left:8px"><input id="track_save" type="checkbox" />{strings["save"]}</label>'+s[x:]
    statuses_en={"scanning":"Scanning…","learn":"Ready to verify","no_paths":"No stable path found","no_paths_limit":"Scan limit reached, no path","waiting":"Waiting for valid objects","stabilizing":"Checking stable address","applied":"Active","paused":"Paused","ambiguous":"Candidate paths disagree; no write","write_failed":"Write failed","storage":"Could not save; paused","busy":"Another scan is running","limit":"Maximum 8 saved items","invalid":"Invalid address or value","inactive":"Game not active","same_address":"No new address yet; change level or restart, then verify","no_match":"No candidate matches current value. Change the visible value and retry; if still absent, learn again.","already":"Item already verified","unverified":"Verify first","ok":"Done"}
    statuses_zh={"scanning":"正在分析指针…","learn":"等待一次新关卡确认","no_paths":"未找到稳定指针链","no_paths_limit":"扫描达到限制，未找到指针链","waiting":"等待游戏数据出现","stabilizing":"正在验证地址稳定性","applied":"自动修改已生效","paused":"已暂停","ambiguous":"多个候选不一致，已停止写入","write_failed":"写入失败","storage":"配置保存失败，已暂停","busy":"正在分析另一项，请稍候","limit":"最多保存8个修改项","invalid":"地址或数值无效","inactive":"游戏未处于前台","same_address":"尚无新地址，请换关或重启游戏后确认","no_match":"没有符合当前数值的候选。改变游戏数值后再试，如仍失败请重新学习。","already":"已确认","unverified":"请先确认","ok":"成功"}
    import json
    statuses=json.dumps(statuses_en if en else statuses_zh,ensure_ascii=False)
    funcs=f'''
var trackPoll=null;
function trackMessage(code){{var labels={statuses};return labels[code]||code;}}
function showTrackPanel(show){{
    if(!show){{$("#popup_tracks").hide();$("#maskview").hide();if(trackPoll)clearInterval(trackPoll);trackPoll=null;return;}}
    if(typeof h5gg==="undefined" || typeof h5gg.trackList!=="function")return;
    $("#maskview").show();$("#popup_tracks").show();refreshTracks();
    if(!trackPoll)trackPoll=setInterval(function(){{if($("#popup_tracks").is(":visible"))refreshTracks();}},1000);
}}
function trackAction(id,action){{
    var code=h5gg.trackCommand(id,action);
    if(code!=="ok")alert(trackMessage(code));
    refreshTracks();
}}
function trackVerifyItem(id){{
    var value=prompt("{strings['observe']}","");
    if(value===null || value==="")return;
    var code=h5gg.trackVerify(id,value);
    if(code!=="ok")alert(trackMessage(code));
    refreshTracks();
}}
function trackEditItem(id,target){{
    var v=prompt("{strings['editPrompt']}",target);
    if(v===null || v==="")return;
    var code=h5gg.trackEdit(id,v);if(code!=="ok")alert(trackMessage(code));
    refreshTracks();
}}
function refreshTracks(){{
    var list=$("#track_list").empty(),items=h5gg.trackList();
    if(!items.length){{list.text("{strings['empty']}");return;}}
    for(var i=0;i<items.length;i++)(function(item){{
       var row=$("<div>").css({{padding:"5px 0",borderBottom:"1px solid #bbb"}});
       $("<b>").text(item.name+"　{strings['target']}"+item.target).appendTo(row);
       $("<div>").css("fontSize","11px").text(trackMessage(item.status)+" · "+item.chains+"{strings['paths']} · "+item.applied+"{strings['writes']}").appendTo(row);
       if(item.address)$("<div>").css("fontSize","10px").text(item.address).appendTo(row);
       function button(label,fn){{$("<button>").text(label).click(fn).appendTo(row);}}
       if(!item.verified && item.chains>0)button("{strings['confirm']}",function(){{trackVerifyItem(item.id);}});
       if(item.verified){{button(item.enabled?"{strings['off']}":"{strings['on']}",function(){{trackAction(item.id,"toggle");}});button(item.keep?"{strings['keep']}":"{strings['once']}",function(){{trackAction(item.id,"mode");}});}}
       button("{strings['edit']}",function(){{trackEditItem(item.id,item.target);}});
       button("{strings['delete']}",function(){{if(confirm("{strings['deletePrompt']}"))trackAction(item.id,"delete");}});
       list.append(row);
    }})(items[i]);
}}
'''
    s=rep(s,'function refreshLockCount() {',funcs+'\nfunction refreshLockCount() {')
    # Place access in the existing top bar, not an oversized sidebar.
    x=s.index('<div id="closeMenu"')
    s=s[:x]+f'<button onclick="showTrackPanel(true)" style="float:right;margin-right:30px;position:absolute;right:0;top:1px;height:19px;font-size:11px">{strings["panel"]}</button>'+s[x:]
    x=s.index('<!--居中的加载脚本窗口')
    panel=f'''<div id="popup_tracks" style="display:none;position:absolute;left:-148px;top:26px;width:280px;height:250px;padding:8px;background:#FDFDFD;border:1px solid #aaa;border-radius:5px;text-align:left">
<div><b>{strings['panel']}</b><button style="float:right" onclick="showTrackPanel(false)">{strings['close']}</button></div>
<div style="font-size:11px;margin:6px 0">{strings['instruction']}</div>
<div><button onclick="trackAction('','pauseAll')">{strings['pauseAll']}</button> <button onclick="refreshTracks()">{strings['refresh']}</button></div>
<div id="track_list" class="scrollbar" style="height:168px;overflow-y:auto;margin-top:4px"></div>
</div>
'''
    s=s[:x]+panel+s[x:]
    # Explicitly stop polling when the main menu hides.
    s=s.replace('onclick="setWindowVisible(false)"','onclick="showTrackPanel(false);setWindowVisible(false)"',1)
    p.write_text(s)
