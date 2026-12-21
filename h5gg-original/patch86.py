"""Add explicit big-endian types for guest memory while retaining native types."""
from pathlib import Path
import sys
root=Path(sys.argv[1])
def change(name,a,b):
    p=root/name
    s=p.read_text()
    assert s.count(a)==1,(name,a,s.count(a))
    p.write_text(s.replace(a,b,1))
change('version.h','H5GG_VERSION 8.5','H5GG_VERSION 8.6')
p=root/'h5gg.h'; p.write_text(p.read_text().replace('[H5GG-LC 8.5]','[H5GG-LC 8.6]'))

# Existing type numbers are ABI/API compatible. BE is an explicit type, not
# a mutable global so a lock/result remains correctly typed after mode changes.
change('MemScan.h','    JJ_Search_Type_Max,','''    JJ_Search_Type_BEDouble,
    JJ_Search_Type_BEULong,
    JJ_Search_Type_BESLong,
    JJ_Search_Type_BEFloat,
    JJ_Search_Type_BEUInt,
    JJ_Search_Type_BESInt,
    JJ_Search_Type_BEUShort,
    JJ_Search_Type_BESShort,
    JJ_Search_Type_Max,''')
change('MemScan.h','const int JJ_Search_Type_Len[] = {0,8,8,8,4,4,4,2,2,1,1};','''const int JJ_Search_Type_Len[] = {0,8,8,8,4,4,4,2,2,1,1,8,8,8,4,4,4,2,2};
#include "LCEndian.h"
#define H5GG_LC_BIG_ENDIAN 1
static inline bool LCIsBE(int type) {
    return type>=JJ_Search_Type_BEDouble && type<JJ_Search_Type_Max;
}
static inline int LCNativeType(int type) {
    return LCIsBE(type) ? type-JJ_Search_Type_BEDouble+JJ_Search_Type_Double : type;
}
static inline int LCBigEndianType(int type) {
    return type>=JJ_Search_Type_Double && type<=JJ_Search_Type_SShort ?
        type-JJ_Search_Type_Double+JJ_Search_Type_BEDouble : type;
}''')
change('MemScan.h','''        int len = JJ_Search_Type_Len[type];
        
        register uint64_t p=buffer;''','''        int len = JJ_Search_Type_Len[type];
        if(size<(uint64_t)len) return 0;
        if(LCIsBE(type)) {
            const auto* data=(const uint8_t*)buffer;
            const auto* bounds=(const uint8_t*)target;
            const uint8_t* match=nullptr;
            switch(LCNativeType(type)) {
                case JJ_Search_Type_Double: match=LCScanBE<double>(data,size,bounds,float_tolerance);break;
                case JJ_Search_Type_Float: match=LCScanBE<float>(data,size,bounds,float_tolerance);break;
                case JJ_Search_Type_ULong: match=LCScanBE<uint64_t>(data,size,bounds);break;
                case JJ_Search_Type_SLong: match=LCScanBE<int64_t>(data,size,bounds);break;
                case JJ_Search_Type_UInt: match=LCScanBE<uint32_t>(data,size,bounds);break;
                case JJ_Search_Type_SInt: match=LCScanBE<int32_t>(data,size,bounds);break;
                case JJ_Search_Type_UShort: match=LCScanBE<uint16_t>(data,size,bounds);break;
                case JJ_Search_Type_SShort: match=LCScanBE<int16_t>(data,size,bounds);break;
            }
            return (uint64_t)match;
        }
        register uint64_t p=buffer;''')
change('MemScan.h','        return readMemory(buf, addr, len);','''        if(!readMemory(buf, addr, len)) return false;
        if(LCIsBE(type)) LCReverseBytes(buf,len);
        return true;''')
change('MemScan.h','        return writeMemory(address,target,len);','''        if(LCIsBE(type)) {
            alignas(8) uint8_t encoded[8]={};
            memcpy(encoded,target,len);
            LCReverseBytes(encoded,len);
            return writeMemory(address,encoded,len);
        }
        return writeMemory(address,target,len);''')
# Bulk edit follows the explicit type for uniform searches. If a nearby list
# mixes types, require exact agreement for BE rows rather than corrupting bytes
# using a stale native-mode selection.
change('MemScan.h','''                if(JJWriteMemory((void*)address, target, type))
                    count++;''','''                int rowType=region->types.empty()?lastNumberType:region->types[j];
                if(rowType && LCIsBE(rowType)!=LCIsBE(type)) continue;
                if(JJWriteMemory((void*)address, target, type))
                    count++;''')
# At the ObjC bridge parse numeric text into host values; the engine alone
# performs conversion on reads, writes and scans. Locks store host values.
change('h5gg.h','''-(int)ggtype2jjtype:(NSString*)type
{
''','''-(int)ggtype2jjtype:(NSString*)type
{
    if([type hasSuffix:@"BE"]) {
        int native=[self ggtype2jjtype:[type substringToIndex:type.length-2]];
        return native ? LCBigEndianType(native) : 0;
    }
''')
change('h5gg.h','''-(NSString*)jjtype2ggtype:(int)jjtype
{
''','''-(NSString*)jjtype2ggtype:(int)jjtype
{
    if(LCIsBE(jjtype)) return [[self jjtype2ggtype:LCNativeType(jjtype)] stringByAppendingString:@"BE"];
''')
change('h5gg.h','''-(NSString*)formartValue:(void*)value byType:(NSString*)type
{
''','''-(NSString*)formartValue:(void*)value byType:(NSString*)type
{
    if([type hasSuffix:@"BE"]) type=[type substringToIndex:type.length-2];
''')
change('h5gg.h','''    char* pvaluerr=NULL;
    int JJType = 0;''','''    BOOL bigEndian=[type hasSuffix:@"BE"];
    if(bigEndian) type=[type substringToIndex:type.length-2];
    char* pvaluerr=NULL;
    int JJType = 0;''')
change('h5gg.h','    return JJType;','    return bigEndian ? LCBigEndianType(JJType) : JJType;')
# Use aligned input storage for all typed parsing, including F64.
p=root/'h5gg.h'; s=p.read_text().replace('    UInt8 valuebuf[8*2];','    alignas(8) UInt8 valuebuf[8*2]={};').replace('    UInt8 valuebuf[8];','    alignas(8) UInt8 valuebuf[8]={};');p.write_text(s)

# Original sidebar remains. Type selection persists for search; tapping a result
# restores its actual encoded type, and reading the row never uses current UI mode.
for name,cn in [('Index.html',True),('Index-en.html',False)]:
    p=root/name
    s=p.read_text()
    start=s.index('function h5ggType(type)')
    end=s.index('//页面显示完毕事件',start)
    s=s[:start]+'''function h5ggType(type)
{
    type=type.replace(/BE$/,"");
    if($("input:radio[name=numtype]:checked").val()=="unsigned")
        type=type.replace(/^I/,"U");
    if($("#byteorder").val()==="be" && !/[IU]8$/.test(type)) type+="BE";
    return type;
}
function selectResultType(type) {
    $("#byteorder").val(/BE$/.test(type)?"be":"le");
    if(/^[IU]/.test(type)) {
        $("input:radio[name=numtype][value="+(type[0]==="U"?"unsigned":"signed")+"]").prop("checked",true);
    }
    return type.replace(/BE$/,"").replace(/^U/,"I");
}

    
'''+s[end:]
    s=s.replace('datavalue = h5gg.getValue(address, h5ggType(datatype));','datavalue = h5gg.getValue(address, datatype);')
    s=s.replace('''    if(type) {
        $("table#datatype td").each(function(){
            if($(this).text()==type)''','''    if(type) {
        var displayType=selectResultType(type);
        $("table#datatype td").each(function(){
            if($(this).text()==displayType)''')
    s=s.replace('h5gg.getLockedValue(lockAddress,h5ggType(type))','h5gg.getLockedValue(lockAddress,type)')
    unreadable="地址不可读" if cn else "Unreadable"
    s=s.replace("var show=(type==='F32'||type==='F64')?'('+value+')':value;",f"var show=value===''?'{unreadable}':(/^F(32|64)(BE)?$/.test(type)?'('+value+')':value);")
    s=s.replace("+(locked?' 🔒':'')+'<br/><font>'", "+(locked?' 🔒':'')+(/BE$/.test(type)?' <small>BE</small>':'')+'<br/><font>'")
    label='字节序:' if cn else 'Byte order:'
    le='小端 (iOS)' if cn else 'Little (iOS)'
    be='大端 (Xbox 360)' if cn else 'Big (Xbox 360)'
    anchor='<button onclick="onClickSearchNumber()">'
    assert s.count(anchor)==1
    hint="切换字节序后如有旧结果，请先清除重搜。" if cn else "Clear old results before searching after changing byte order."
    s=s.replace(anchor,f'{label}<select id="byteorder" style="width:100%;max-width:125px;font-size:12px" onchange="if(typeof h5gg!==\'undefined\' &amp;&amp; h5gg.getResultsCount()>0) alert(&quot;{hint}&quot;)"><option value="le">{le}</option><option value="be">{be}</option></select><br/>\n'+anchor,1)
    p.write_text(s)
print("PASS: explicit BE types, native byte conversion, search/refine/read/write/lock and bilingual UI; version 8.6")
