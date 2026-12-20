#import <Foundation/Foundation.h>
#include "MemScan.h"
#ifdef H5GG_LC_DIAGNOSTICS
#include "LCFreeze.h"
#include "LCPointer.h"
#include <unistd.h>
#endif
#include "LCSelfTest.h"
#ifdef H5GG_LC_DIAGNOSTICS
static bool LCPointerSelfTest() {
    vm_address_t base=0;
    const uint64_t pg=vm_page_size;
    if(vm_allocate(mach_task_self(),&base,pg*6,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS)return false;
    struct Guard {vm_address_t base;vm_size_t n;~Guard(){vm_deallocate(mach_task_self(),base,n);}} guard{base,pg*6};
    uint64_t oldRoot=base,object1=base+pg,object2=base+pg*2,object3=base+pg*3,object4=base+pg*4,newRoot=base+pg*5;
    uint64_t oldTarget=object2+48,newTarget=object4+48;
    // Two valid first-round roots, but only one follows the new round.
    *(uint64_t*)(oldRoot+16)=object1;
    *(uint64_t*)(object1+24)=object2;
    *(uint64_t*)(oldRoot+32)=oldTarget-16;
    *(int32_t*)oldTarget=999;
    std::string uuid="0123456789abcdef0123456789abcdef";
    std::vector<LCModuleSpan> modules{{uuid,"TestGuest",oldRoot,oldRoot,oldRoot+pg}};
    std::vector<LCSpan> heap{{object1,object2+pg}};
    auto discovered=LCFindChains(oldTarget,4,modules,heap,pg*5,4);
    bool two=false,direct=false;
    for(const auto& c:discovered.chains) {
        if(c.root==16 && c.offsets==std::vector<uint64_t>{24,48})two=true;
        if(c.root==32 && c.offsets==std::vector<uint64_t>{16})direct=true;
    }
    if(!two || !direct || LCResolveConsensus(discovered.chains,modules,4).address!=oldTarget)return false;
    *(uint64_t*)(oldRoot+16)=object3;*(uint64_t*)(object3+24)=object4;
    *(int32_t*)newTarget=125;
    if(LCResolveConsensus(discovered.chains,modules,4).address!=0)return false; // conflicting candidates never write
    int32_t observed=125;auto proof=LCVerifyChains(discovered.chains,modules,oldTarget,&observed,4);
    if(proof.address!=newTarget || proof.chains.empty())return false;
    // ASLR/restart analogue: same image UUID, different base, stored root offset.
    *(uint64_t*)(newRoot+16)=object3;
    modules={{uuid,"TestGuest",newRoot,newRoot,newRoot+pg}};
    uint64_t resolved=LCResolveConsensus(proof.chains,modules,4).address;
    int32_t wanted=777;JJMemoryEngine writer(mach_task_self());
    if(resolved!=newTarget || !writer.JJWriteMemory((void*)resolved,&wanted,JJ_Search_Type_SInt) || *(int32_t*)newTarget!=777 || *(int32_t*)oldTarget!=999)return false;
    modules[0].uuid="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    if(LCResolveConsensus(proof.chains,modules,4).address!=0)return false;
    NSLog(@"PASS: pointer discovery finds multi-level and decoy chains; second-round verification filters decoys, conflict fails closed, UUID-relative relocation applies only to new target");
    return true;
}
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
        if(!LCPointerSelfTest()){puts("FAIL: pointer discovery and relocation");return 3;}
#endif
        return 0;
    }
}
