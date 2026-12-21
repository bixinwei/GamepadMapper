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
#endif
int main() {
    @autoreleasepool {
        NSString* report=LCOriginalSelfTest();
        puts(report.UTF8String);
        if(![report hasPrefix:@"PASS"])return 1;
#ifdef H5GG_LC_DIAGNOSTICS
        if(!LCAsyncFreezeSelfTest()){puts("FAIL: asynchronous lock timer");return 2;}
#endif
        return 0;
    }
}
