#import <Foundation/Foundation.h>
#include "MemScan.h"
#ifdef H5GG_LC_DIAGNOSTICS
#include "LCFreeze.h"
#include <unistd.h>
#endif
#include "LCSelfTest.h"
#ifdef H5GG_LC_DIAGNOSTICS
static bool LCAsyncFreezeSelfTest() {
    vm_address_t page=0;
    if(vm_allocate(mach_task_self(),&page,vm_page_size,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS) return false;
    uint64_t addr=page+64;
    JJMemoryEngine writer(mach_task_self());
    LCValueLocks locks;
    int32_t wanted=999,actual=0;
    bool ok=locks.set(addr,JJ_Search_Type_SInt,&wanted);
    dispatch_source_t timer=LCCreateFreezeTimer(&locks);
    if(!timer) {vm_deallocate(mach_task_self(),page,vm_page_size);return false;}
    dispatch_semaphore_t canceled=dispatch_semaphore_create(0);
    dispatch_source_set_cancel_handler(timer,^{dispatch_semaphore_signal(canceled);});
    // Exercise the exact production GCD source, not the former manual tick only.
    for(int i=0;i<8 && ok;i++) {
        int32_t overwritten=125+i;
        ok=writer.JJWriteMemory((void*)addr,&overwritten,JJ_Search_Type_SInt);
        bool repaired=false;
        for(int wait=0;wait<100 && ok;wait++) {
            usleep(2000);
            if(writer.JJReadMemory(&actual,addr,JJ_Search_Type_SInt) && actual==wanted) {repaired=true;break;}
        }
        ok=ok && repaired;
    }
    // A refresh between two timer ticks must return the real re-read bytes, with
    // the target reported separately. The diagnostic counts must be observable.
    int32_t changed=333;
    ok=ok && writer.JJWriteMemory((void*)addr,&changed,JJ_Search_Type_SInt);
    int type=0,desired=0;
    ok=ok && locks.readActive(addr,type,&actual,&desired) && type==JJ_Search_Type_SInt && actual==wanted && desired==wanted;
    auto stats=locks.diagnostics();
    ok=ok && stats.active==1 && stats.ticks>0 && stats.restores>=8 && stats.overwrites>=8;
    ok=ok && locks.remove(addr) && writer.JJWriteMemory((void*)addr,&changed,JJ_Search_Type_SInt);
    usleep(24000);
    ok=ok && writer.JJReadMemory(&actual,addr,JJ_Search_Type_SInt) && actual==changed;
    dispatch_source_cancel(timer);
    dispatch_semaphore_wait(canceled,DISPATCH_TIME_FOREVER);
    vm_deallocate(mach_task_self(),page,vm_page_size);
    if(ok) NSLog(@"PASS: asynchronous lock timer repairs repeated game-style writes, real refresh readback, diagnostic counters and unlock; ticks=%llu restores=%llu",(unsigned long long)stats.ticks,(unsigned long long)stats.restores);
    return ok;
}
static bool LCBackgroundFreezeSelfTest() {
    vm_address_t page=0;
    if(vm_allocate(mach_task_self(),&page,2*vm_page_size,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS) return false;
    uint64_t addr=page+64, other=page+vm_page_size+64;
    JJMemoryEngine writer(mach_task_self());
    LCValueLocks locks;
    int32_t wanted=999, changed=125, actual=0, desired=0;
    int type=0;
    bool ok=locks.set(addr,JJ_Search_Type_SInt,&wanted) && locks.set(other,JJ_Search_Type_SInt,&wanted);
    dispatch_source_t timer=LCCreateFreezeTimer(&locks);
    if(!timer) {vm_deallocate(mach_task_self(),page,2*vm_page_size);return false;}
    dispatch_semaphore_t canceled=dispatch_semaphore_create(0);
    dispatch_source_set_cancel_handler(timer,^{dispatch_semaphore_signal(canceled);});
    locks.pause();
    locks.pause(); // willResignActive and didEnterBackground may both arrive
    auto prior=locks.diagnostics();
    ok=ok && prior.paused && prior.active==2 && locks.contains(addr);
    ok=ok && writer.JJWriteMemory((void*)addr,&changed,JJ_Search_Type_SInt);
    // While paused, even refresh and new lock requests must not write.
    ok=ok && !locks.set(addr,JJ_Search_Type_SInt,&wanted);
    ok=ok && locks.readActive(addr,type,&actual,&desired) && actual==changed && desired==wanted && type==JJ_Search_Type_SInt;
    usleep(50000);
    auto frozen=locks.diagnostics();
    ok=ok && writer.JJReadMemory(&actual,addr,JJ_Search_Type_SInt) && actual==changed && frozen.active==2 && frozen.ticks==prior.ticks;
    // Simulate another backing region becoming unwritable while backgrounded.
    kern_return_t protection=vm_protect(mach_task_self(),page+vm_page_size,vm_page_size,FALSE,VM_PROT_READ);
    ok=ok && protection==KERN_SUCCESS && locks.contains(other);
    locks.resume();
    auto resumed=locks.diagnostics();
    ok=ok && !resumed.paused && resumed.active==1 && resumed.dropped==1 && locks.contains(addr) && !locks.contains(other);
    ok=ok && writer.JJReadMemory(&actual,addr,JJ_Search_Type_SInt) && actual==wanted;
    // Manual unlock while suspended must not be reversed on foreground.
    locks.pause();
    ok=ok && locks.remove(addr) && writer.JJWriteMemory((void*)addr,&changed,JJ_Search_Type_SInt);
    locks.resume();
    usleep(24000);
    ok=ok && locks.count()==0 && writer.JJReadMemory(&actual,addr,JJ_Search_Type_SInt) && actual==changed;
    dispatch_source_cancel(timer);
    dispatch_semaphore_wait(canceled,DISPATCH_TIME_FOREVER);
    vm_deallocate(mach_task_self(),page,2*vm_page_size);
    if(ok) NSLog(@"PASS: background lock lifecycle preserves selection, stops timer and refresh writes while paused, resumes valid locks, drops invalid mappings, respects manual unlock");
    return ok;
}

#ifdef H5GG_LC_BIG_ENDIAN
static bool LCBigEndianMappedSelfTest() {
    // Simulate guest RAM backed by a shared file mapping with a second host alias.
    // Neither alias has execute permission. A native-endian decoy must be ignored.
    char name[]="/tmp/h5gg-guest-XXXXXX";
    int fd=mkstemp(name);
    if(fd<0) return false;
    unlink(name);
    const size_t size=vm_page_size;
    if(ftruncate(fd,size)!=0){close(fd);return false;}
    uint8_t* ram=(uint8_t*)mmap(nullptr,size,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    uint8_t* alias=(uint8_t*)mmap(nullptr,size,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    close(fd);
    if(ram==MAP_FAILED || alias==MAP_FAILED) {
        if(ram!=MAP_FAILED) munmap(ram,size);
        if(alias!=MAP_FAILED) munmap(alias,size);
        return false;
    }
    uint64_t addr=(uint64_t)(ram+64);
    const uint8_t original[4]={0,0,0,100},changed[4]={0,0,0,99},restored[4]={0,0,3,231};
    memcpy(ram+64,original,4);
    int32_t nativeDecoy=100;memcpy(ram+128,&nativeDecoy,4);
    const uint8_t floatBE[4]={0x42,0xc8,0,0};memcpy(ram+256,floatBE,4);
    JJMemoryEngine e(mach_task_self());
    AddrRange range={(uint64_t)ram,(uint64_t)ram+size};
    int32_t search[2]={100,100};
    e.JJScanMemory(range,search,JJ_Search_Type_BESInt);
    auto found=e.getResults(10);
    bool ok=found.size()==1 && found[0]==(void*)addr;
    int32_t read=0;
    ok=ok && e.JJReadMemory(&read,addr,JJ_Search_Type_BESInt) && read==100;
    // Guest updates through the alias: same result address must decode as 99.
    memcpy(alias+64,changed,4);search[0]=search[1]=99;
    e.JJScanMemory(range,search,JJ_Search_Type_BESInt);
    found=e.getResults(10);
    ok=ok && found.size()==1 && found[0]==(void*)addr &&
        e.JJReadMemory(&read,addr,JJ_Search_Type_BESInt) && read==99;
    int32_t wanted=999;
    ok=ok && e.JJWriteAll(&wanted,JJ_Search_Type_BESInt)==1 &&
        memcmp(alias+64,restored,4)==0 &&
        e.JJReadMemory(&read,addr,JJ_Search_Type_BESInt) && read==wanted;
    LCValueLocks locks;
    ok=ok && locks.set(addr,JJ_Search_Type_BESInt,&wanted);
    memcpy(alias+64,changed,4);
    int type=0,desired=0;
    ok=ok && locks.readActive(addr,type,&read,&desired) &&
        read==wanted && desired==wanted && type==JJ_Search_Type_BESInt &&
        memcmp(alias+64,restored,4)==0;
    locks.remove(addr);
    JJMemoryEngine fe(mach_task_self());
    float f[2]={100.0f,100.0f},actual=0;
    fe.JJScanMemory(range,f,JJ_Search_Type_BEFloat);
    auto floats=fe.getResults(10);
    ok=ok && floats.size()==1 && floats[0]==ram+256 &&
        fe.JJReadMemory(&actual,(uint64_t)(ram+256),JJ_Search_Type_BEFloat) && actual==100.0f;
    float next=25.5f;
    const uint8_t newFloat[4]={0x41,0xcc,0,0};
    ok=ok && fe.JJWriteMemory(ram+256,&next,JJ_Search_Type_BEFloat) &&
        memcmp(alias+256,newFloat,4)==0;
    JJMemoryEngine le(mach_task_self());
    search[0]=search[1]=100;
    le.JJScanMemory(range,search,JJ_Search_Type_SInt);
    auto natives=le.getResults(10);
    ok=ok && natives.size()==1 && natives[0]==ram+128;
    munmap(alias,size);munmap(ram,size);
    if(ok) NSLog(@"PASS: shared mapped guest RAM BE search, native decoy rejection, alias update, refine, typed refresh, bulk write, lock and float round trip");
    return ok;
}
#endif
#endif
int main() {
    @autoreleasepool {
        NSString* report=LCOriginalSelfTest();
        puts(report.UTF8String);
        if(![report hasPrefix:@"PASS"])return 1;
#ifdef H5GG_LC_DIAGNOSTICS
        if(!LCAsyncFreezeSelfTest()){puts("FAIL: asynchronous lock timer");return 2;}
        if(!LCBackgroundFreezeSelfTest()){puts("FAIL: background lock lifecycle");return 3;}
#ifdef H5GG_LC_BIG_ENDIAN
    if(!LCBigEndianMappedSelfTest()){puts("FAIL: BE mapped memory");return 4;}
#endif
#endif
        return 0;
    }
}
