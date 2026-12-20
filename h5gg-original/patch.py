from pathlib import Path
import sys
root=Path(sys.argv[1])
def replace(p, old, new, expected=1):
    s=p.read_text()
    if s.count(old)!=expected: raise RuntimeError(f"{p.name}: expected one match, got {s.count(old)}: {old[:80]!r}")
    p.write_text(s.replace(old,new,1))
p=root/'MemScan.h'
# Keep the original scanner, data types, range comparisons, nearby search,
# result storage, and original Objective-C/JS interfaces.
replace(p,'#include <ext/hash_map>','#include <map>\n#include <algorithm>\n#include <cstdint>')
replace(p,'for(int s=0; s<size; s+=PAGE_SIZE)','for(size_t s=0; s<size; s+=PAGE_SIZE)')
replace(p,'''        size_t size=*psize;
        for(size_t s=0; s<size; s+=PAGE_SIZE)''','''        *remapped=false;
        size_t size=*psize;
        for(size_t s=0; s<size; s+=PAGE_SIZE)''')
replace(p,'''                mach_port_t object_name;
                mach_vm_size_t region_size=size;''','''                mach_port_t object_name=MACH_PORT_NULL;
                mach_vm_size_t region_size=size;''')
replace(p,'                if(kr==KERN_SUCCESS && info.user_tag==VM_MEMORY_MALLOC_NANO) {','''                if(object_name!=MACH_PORT_NULL) mach_port_deallocate(mach_task_self(),object_name);
                if(kr==KERN_SUCCESS && info.user_tag==VM_MEMORY_MALLOC_NANO) {''')

replace(p,'if(vm_read_overwrite(this->task, (vm_address_t)(base+s), sizeof(a), (vm_address_t)&a, (vm_size_t*)&a)!=KERN_SUCCESS)','vm_size_t got=0;\n            if(vm_read_overwrite(this->task, (vm_address_t)(base+s), sizeof(a), (vm_address_t)&a, &got)!=KERN_SUCCESS || got!=sizeof(a))')
# When an alias cannot be made, use the same-process copy path. Do not drop
# a whole mapped interval simply because one mapping operation failed.
replace(p,'''                if(kr==KERN_NO_SPACE)
                    throw bad_alloc();''','''                buffer=0;
                vm_address_t copyBuffer=0;
                if(vm_allocate(mach_task_self(), &copyBuffer, size, VM_FLAGS_ANYWHERE)==KERN_SUCCESS) {
                    vm_size_t got=0;
                    if(vm_read_overwrite(this->task, (vm_address_t)base, size, copyBuffer, &got)==KERN_SUCCESS && got==size) {
                        buffer=copyBuffer; *remapped=true;
                    } else vm_deallocate(mach_task_self(), copyBuffer, size);
                }''')
replace(p,'void ScanRegion(AddrRange range, uint64_t base, uint64_t size, void* target, int type)','uint64_t ScanRegion(AddrRange range, uint64_t base, uint64_t size, void* target, int type)')
replace(p,'''                if((base+slide)<range.start || (base+slide)>=range.end) break;''','''                if((base+slide)>=range.end) break;
                if((base+slide)<range.start) {
                    pcurdata=pfound+len;
                    left_size=(uint64_t)buffer+size-pcurdata;
                    continue;
                }''')
replace(p,'''        unloadRegion(buffer, size, remapped);
    }
    
    
    void FirstScan''','''        unloadRegion(buffer, size, remapped);
        return buffer ? size : 0;
    }
    
    
    void FirstScan''')
replace(p,'size_t stack_end = stack_addr + stack_size;','size_t stack_end = stack_addr;\n        stack_addr -= stack_size;')
replace(p,'''            if(info.is_submap) {
                region_size=0;''','''            if(!region_size || region_base>=range.end) break;
            if(info.is_submap) {
                region_size=0;''')
replace(p,'''                if((stack_addr>=region_base && stack_addr<region_end)
                   || (stack_end>region_base && stack_addr<=region_end)) {''','''                if(stack_addr<region_end && stack_end>region_base) {''')
replace(p,'''            if(!(info.protection & VM_PROT_WRITE)) {''','''            if(!(info.protection & VM_PROT_WRITE) || !(info.protection & VM_PROT_READ) || (info.protection & VM_PROT_EXECUTE)) {''')
replace(p,'''            ScanRegion(range, region.first, region.second, target, type);''','''            // Snapshot ranges were enumerated before allocating scan buffers.
            // Limit temporary mappings; keep original ScanData and original addresses.
            const uint64_t page=vm_page_size;
            const uint64_t chunk=16ULL*1024*1024;
            const uint64_t end=region.first+region.second;
            uint64_t cursor=region.first;
            if(range.start>cursor) cursor=std::max(cursor,range.start-(range.start%page));
            while(cursor<end && cursor<range.end) {
                uint64_t request=std::min(chunk,end-cursor);
                uint64_t covered=ScanRegion(range,cursor,request,target,type);
                if(!covered && request>page)
                    covered=ScanRegion(range,cursor,std::min(page,end-cursor),target,type);
                if(!covered) covered=std::min(page,end-cursor);
                cursor+=covered;
            }''')
# Preserve original aligned ScanData on the first pass. On refinement, never
# accidentally inspect beyond a truncated mapping; retry only the known address.
replace(p,'''            if(buffer) for(int j=0; j<region->slides.size(); j++)
            {
                UInt64 address = (UInt64)region->region_base + (UInt64)region->slides[j];
                void* pvalue = (void*)((UInt64)buffer + (UInt64)region->slides[j]);''','''            for(int j=0; j<region->slides.size(); j++)
            {
                UInt64 address = (UInt64)region->region_base + (UInt64)region->slides[j];
                uint8_t fallback[8]={0};
                bool inMap=buffer && region->slides[j]<=mapsize && (uint64_t)len<=mapsize-region->slides[j];
                void* pvalue=inMap?(void*)((UInt64)buffer+(UInt64)region->slides[j]):(void*)fallback;
                if(!inMap && !readMemory(fallback,address,len)) continue;''')
replace(p,'''            } else {
                NSLog(@"read mem failed! [%d] %p %x", i, region->region_base, region->region_size);
            }
            
            //BUG=一定要在delete old region之前, 不然这里size不可预料了
            unloadRegion(buffer, mapsize, remapped);
            
            delete this->result->regions[i];''','''            }
            
            // Unload before deleting the old region.
            unloadRegion(buffer, mapsize, remapped);
            
            delete this->result->regions[i];''',expected=2)
# Nearby remains original, but bound its reads to the mapping that really succeeded.
replace(p,'''                if(range_end > region->region_size) range_end=region->region_size;''','''                if(range_end > (long)mapsize) range_end=(long)mapsize;
                if(range_start>=range_end) continue;''')
# Restrict writes to ordinary writable, non-executable memory; same process only.
s=p.read_text();a=s.index('    bool JJWriteMemory(');b=s.index('\n    int JJWriteAll',a)
s=s[:a]+'''    bool JJWriteMemory(void* address,void* target,int type) {
        if(task!=mach_task_self() || type<=0 || type>=JJ_Search_Type_Max) return false;
        int len=JJ_Search_Type_Len[type];
        mach_vm_address_t base=(mach_vm_address_t)address;
        mach_vm_size_t n=0;mach_port_t object=MACH_PORT_NULL;
        vm_region_basic_info_data_64_t info={0};mach_msg_type_number_t count=VM_REGION_BASIC_INFO_COUNT_64;
        kern_return_t kr=mach_vm_region(task,&base,&n,VM_REGION_BASIC_INFO_64,(vm_region_info_t)&info,&count,&object);
        if(object!=MACH_PORT_NULL) mach_port_deallocate(mach_task_self(),object);
        uint64_t addr=(uint64_t)address;
        if(kr!=KERN_SUCCESS || addr<base || addr-base>=n || (uint64_t)len>n-(addr-base)
           || !(info.protection&VM_PROT_WRITE) || !(info.protection&VM_PROT_READ) || (info.protection&VM_PROT_EXECUTE)) return false;
        return writeMemory(address,target,len);
    }
''' +s[b:]
s=s.replace('if(writeMemory((void*)address, target, len))','if(JJWriteMemory((void*)address, target, type))')
# Nonzero, bounded original-region sizes; preserve nearby/search type behavior.
p.write_text(s)
# Keep original HTML structure/controls/script, changing only default search upper bound.
for fn in ('Index.html','Index-en.html'):
    replace(root/fn,'value="0x200000000"','value="0x800000000000"')
p=root/'h5gg.h'
replace(p,'#include "version"','#include "version.h"\n#include "LCSelfTest.h"')
replace(p,'-(BOOL)require:(double)minver;','-(BOOL)require:(double)minver;\n-(NSString*)selfTest;')
replace(p,'        self.engine = new JJMemoryEngine(self.targetport);','''        self.engine = new JJMemoryEngine(self.targetport);
        static dispatch_once_t selfTestOnce;
        dispatch_once(&selfTestOnce, ^{
            NSString* report=LCOriginalSelfTest();
            NSLog(@"[H5GG-LC] %@",report);
            NSString* path=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/H5GG-SelfTest.txt"];
            [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        });''')
replace(p,'-(BOOL)require:(double)minver {','-(NSString*)selfTest {return LCOriginalSelfTest();}\n\n-(BOOL)require:(double)minver {')
s=p.read_text();a=s.index('-(BOOL)setTargetProc:(pid_t)pid {');b=s.index('\n-(void)setFloatTolerance:',a);s=s[:a]+'''-(BOOL)setTargetProc:(pid_t)pid {
    // LiveContainer guests are inspected from their own current process only.
    return pid==getpid() && self.targetport==mach_task_self();
}
''' +s[b:]
s=s.replace('self.engine->JJReadMemory(valuebuf, (UInt64)address, jjtype);','BOOL readOK=self.engine->JJReadMemory(valuebuf, (UInt64)address, jjtype);')
s=s.replace('@"value": [self formartValue:valuebuf byType:ggtype],','@"value": readOK?[self formartValue:valuebuf byType:ggtype]:@"",')
p.write_text(s)
# Force the original injected-app mode (LiveContainer, no external process mode).
p=root/'Tweak.mm'
s=p.read_text();a=s.index('static void __attribute__((constructor)) _init_()');s=s[:a]+'''static void __attribute__((constructor)) _init_() {
    @autoreleasepool {
        NSString* app_path=NSBundle.mainBundle.bundlePath;
        if(![app_path hasSuffix:@".app"]) return;
        g_dylib_runmode=true;
        g_commonapp_runmode=true;
        g_standalone_runmode=false;
        g_systemapp_runmode=false;
        pthread_t thread;
        if(pthread_create(&thread,nullptr,thread_running,nullptr)==0) pthread_detach(thread);
    }
}
'''
# External cross-process global view entry is not used for LiveContainer.
a=s.index('void SetGlobalView(char* dylib, UInt64 GVDataOffset)');b=s.index('\nFloatMenu* initFloatMenu',a)
s=s[:a]+'''void SetGlobalView(char* dylib, UInt64 GVDataOffset) {
    // No external process or SpringBoard targeting in the LiveContainer build.
}
''' +s[b:]
p.write_text(s)

# v8.0: keep the working scan strategy, add counters and fix stale out-of-range
# candidate groups during a refinement if the caller changes the address range.
p=root/'MemScan.h'
replace(p,'class JJMemoryEngine\n{','''#define H5GG_LC_DIAGNOSTICS 1
struct LCSearchDiagnostics {
    const char* mode="none";
    uint64_t before=0,readable=0,unreadable=0,outside=0,matched=0;
    uint64_t scannedBytes=0,skippedBytes=0;
};
class JJMemoryEngine
{
    LCSearchDiagnostics lcDiagnostics;''')
replace(p,'''                if(!covered) covered=std::min(page,end-cursor);
                cursor+=covered;''','''                bool didRead=covered!=0;
                if(!covered) covered=std::min(page,end-cursor);
                uint64_t lo=std::max(cursor,range.start),hi=std::min(cursor+covered,range.end);
                if(hi>lo) {
                    if(didRead) lcDiagnostics.scannedBytes+=hi-lo;
                    else lcDiagnostics.skippedBytes+=hi-lo;
                }
                cursor+=covered;''')
replace(p,'''            if((region->region_base+region->region_size)<range.start || region->region_base>range.end)
                continue;''','''            if((region->region_base+region->region_size)<=range.start || region->region_base>=range.end) {
                lcDiagnostics.outside+=region->slides.size();
                delete region;
                this->result->regions[i]=NULL;
                continue;
            }''')
replace(p,'''                uint8_t fallback[8]={0};
                bool inMap''','''                if(address<range.start || address>=range.end){lcDiagnostics.outside++;continue;}
                alignas(8) uint8_t fallback[8]={0};
                bool inMap''')
replace(p,'''                if(!inMap && !readMemory(fallback,address,len)) continue;''','''                if(!inMap && !readMemory(fallback,address,len)){lcDiagnostics.unreadable++;continue;}
                lcDiagnostics.readable++;''')
replace(p,'''    void JJScanMemory(AddrRange range, void* target, int type)
    {
        if(type<=0 || type>=JJ_Search_Type_Max) return;
        
        this->lastNumberType = type;''','''    const LCSearchDiagnostics& GetLCDiagnostics() const {return lcDiagnostics;}
    void JJScanMemory(AddrRange range, void* target, int type)
    {
        if(type<=0 || type>=JJ_Search_Type_Max) return;
        lcDiagnostics=LCSearchDiagnostics{};
        lcDiagnostics.mode=this->firstScanDone?"refine":"fresh";
        lcDiagnostics.before=this->result->count;
        this->lastNumberType = type;''')
replace(p,'''            this->firstScanDone = true;
        }
    }

    void JJNearBySearch''','''            this->firstScanDone = true;
        }
        lcDiagnostics.matched=this->result->count;
    }

    void JJNearBySearch''')
replace(p,'''    void JJNearBySearch(size_t range, void *target, int type)
    {
        if(type<=0 || type>=JJ_Search_Type_Max) return;''','''    void JJNearBySearch(size_t range, void *target, int type)
    {
        if(type<=0 || type>=JJ_Search_Type_Max) return;
        lcDiagnostics=LCSearchDiagnostics{};
        lcDiagnostics.mode="nearby";''')

p=root/'h5gg.h'
replace(p,'-(NSString*)selfTest;','-(NSString*)selfTest;\n-(NSDictionary*)getSearchDiagnostics;')
replace(p,'-(NSString*)selfTest {return LCOriginalSelfTest();}','''-(NSString*)selfTest {return LCOriginalSelfTest();}
-(NSDictionary*)getSearchDiagnostics {
    const auto& d=self.engine->GetLCDiagnostics();
    return @{@"mode":[NSString stringWithUTF8String:d.mode],@"before":@(d.before),
        @"readable":@(d.readable),@"unreadable":@(d.unreadable),@"outside":@(d.outside),
        @"matched":@(d.matched),@"scannedBytes":@(d.scannedBytes),@"skippedBytes":@(d.skippedBytes)};
}''')
replace(p,'''    self.firstSearchDone = TRUE;
    self.lastSearchType = type;''','''    self.firstSearchDone = TRUE;
    self.lastSearchType = type;
    NSDictionary* diagnostics=[self getSearchDiagnostics];
    NSLog(@"[H5GG-LC 8.0] search diagnostics: %@",diagnostics);
    NSString* path=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/H5GG-SearchDiagnostics.txt"];
    [[diagnostics description] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];''')

# Keep original popup layout. Text input plus inputmode preserves the keyboard
# hint without the original type=number -> type=text reset of the caret.
for fn in ('Index.html','Index-en.html'):
    p=root/fn
    replace(p,'''    $("#datavalue").focus(function(){
        var input = $(this);
        input.attr("type","number");
        setTimeout(function(){
            input.attr("type","text");
        }, 500);
    });''','''    $("#datavalue").focus(function(){
        moveValueCaretToEnd(this);
    });''')
    replace(p,'//弹出搜索或修改窗口\nfunction showPopView','''// Position only at the start of an edit; subsequent taps can reposition freely.
function moveValueCaretToEnd(input)
{
    if (!input) return;
    var value = input.value;
    var end = value.length;
    try { input.setSelectionRange(end, end); } catch(e) {}
    // Some iOS WebKit versions restore the caret at the end of the focus event.
    setTimeout(function(){
        if(document.activeElement===input && input.value===value &&
           input.selectionStart===0 && input.selectionEnd===0) {
            try { input.setSelectionRange(end, end); } catch(e) {}
        }
    }, 0);
}
function focusDataValueEnd()
{
    var input=document.getElementById("datavalue");
    if(!input) return;
    input.focus();
    moveValueCaretToEnd(input);
}

//弹出搜索或修改窗口
function showPopView''')
    replace(p,'''    if(value) {
        $("input#datavalue").val(value);
    }
    
    $("input#datavalue").focus();''','''    if(value !== undefined && value !== null) {
        $("input#datavalue").val(value);
    }
    
    focusDataValueEnd();''')
    replace(p,'        $("input#datavalue").focus();','        focusDataValueEnd();')
    replace(p,'<input type="text" id="datavalue"','<input type="text" inputmode="decimal" id="datavalue"')
    replace(p,'$("#version").text(h5gg_internel_version);','$("#version").text(Number(h5gg_internel_version).toFixed(1));')
    prefix='共找到"+count+"条结果' if fn=='Index.html' else 'Results Count: "+count'
    original='    $("#results_count").text("共找到"+count+"条结果");' if fn=='Index.html' else '    $("#results_count").text("Results Count: "+count);'
    msg='''"（旧址 "+d.before+"，可读 "+d.readable+"，失效 "+d.unreadable+"，范围外 "+d.outside+"）"''' if fn=='Index.html' else '''" (old "+d.before+", read "+d.readable+", failed "+d.unreadable+", outside "+d.outside+")"'''
    freshMsg='''"（有 "+Math.ceil(d.skippedBytes/1024)+" KB 内存读取失败）"''' if fn=='Index.html' else '''" ("+Math.ceil(d.skippedBytes/1024)+" KB unreadable)"'''
    replace(p,original,original+'''
    if(count===0 && typeof h5gg.getSearchDiagnostics==="function") {
        var d=h5gg.getSearchDiagnostics();
        if(d && d.mode==="refine" && d.before>0)
            $("#results_count").append(document.createTextNode('''+msg+'''));
        else if(d && d.mode==="fresh" && d.skippedBytes>0)
            $("#results_count").append(document.createTextNode('''+freshMsg+'''));
    }''')

replace(root/'version.h','#define H5GG_VERSION 7.9','#define H5GG_VERSION 8.0')
