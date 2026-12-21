#pragma once
// Exercise the actual upstream JJMemoryEngine (no simulated reader).
static NSString* LCOriginalSelfTest() {
    vm_address_t base=0;const vm_size_t pg=vm_page_size, total=pg*3;
    if(vm_allocate(mach_task_self(),&base,total,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS)return @"FAIL: test memory allocation";
    struct TestPageGuard {vm_address_t p;vm_size_t n;~TestPageGuard(){vm_deallocate(mach_task_self(),p,n);}} guard{base,total};
    int32_t *a=(int32_t*)(base+16),*b=(int32_t*)(base+2*pg+16),*c=(int32_t*)(base+32);
    *a=100;*b=100;*c=100;
    // Two accessible regions separated by a no-access guard page.
    if(vm_protect(mach_task_self(),base+pg,pg,FALSE,VM_PROT_NONE)!=KERN_SUCCESS)return @"FAIL: guard page";
    JJMemoryEngine engine(mach_task_self());
    int32_t target[2]={100,100}; AddrRange range={base,base+total};
    engine.JJScanMemory(range,target,JJ_Search_Type_SInt);
    auto hits=engine.getResults(16);bool initial=hits.size()==3&&std::find(hits.begin(),hits.end(),(void*)a)!=hits.end()&&std::find(hits.begin(),hits.end(),(void*)b)!=hits.end()&&std::find(hits.begin(),hits.end(),(void*)c)!=hits.end();
    *b=125;
    int32_t live=0;bool refresh=engine.JJReadMemory(&live,(uint64_t)b,JJ_Search_Type_SInt)&&live==125&&engine.getResultsCount()==3;
    target[0]=target[1]=125;engine.JJScanMemory(range,target,JJ_Search_Type_SInt);
    hits=engine.getResults(16);bool refine=hits.size()==1&&hits[0]==(void*)b;
    int32_t result=130;bool write=engine.JJWriteMemory(b,&result,JJ_Search_Type_SInt)&&*b==130;
    // Reproduce a confirmed original engine bug: an earlier match below the
    // requested minimum used to break the scan of the rest of that region.
    *a=100;*b=100;*c=100;
    JJMemoryEngine bounded(mach_task_self());
    target[0]=target[1]=100;
    bounded.JJScanMemory(AddrRange{base+24,base+total},target,JJ_Search_Type_SInt);
    auto bh=bounded.getResults(16);
    bool rangeStart=bh.size()==2&&std::find(bh.begin(),bh.end(),(void*)b)!=bh.end()&&std::find(bh.begin(),bh.end(),(void*)c)!=bh.end();
#ifdef H5GG_LC_DIAGNOSTICS
    // Real address relocation: old address remains readable but the new value
    // exists at a different address. Refinement must not invent a new candidate.
    *a=100;*b=0;*c=0;
    JJMemoryEngine moved(mach_task_self());
    target[0]=target[1]=100;moved.JJScanMemory(range,target,JJ_Search_Type_SInt);
    *a=0;*b=125;target[0]=target[1]=125;moved.JJScanMemory(range,target,JJ_Search_Type_SInt);
    auto md=moved.GetLCDiagnostics();
    JJMemoryEngine fresh(mach_task_self());fresh.JJScanMemory(range,target,JJ_Search_Type_SInt);
    auto fh=fresh.getResults(16);
    bool relocation=moved.getResultsCount()==0&&md.before==1&&md.readable==1&&md.unreadable==0&&md.matched==0&&fh.size()==1&&fh[0]==(void*)b;
    // Distinguish invalid addresses from valid addresses that no longer match.
    *a=100;*b=100;*c=0;
    JJMemoryEngine invalid(mach_task_self());
    target[0]=target[1]=100;invalid.JJScanMemory(range,target,JJ_Search_Type_SInt);
    *b=125;
    bool guarded=vm_protect(mach_task_self(),base,pg,FALSE,VM_PROT_NONE)==KERN_SUCCESS;
    target[0]=target[1]=125;invalid.JJScanMemory(range,target,JJ_Search_Type_SInt);
    auto id=invalid.GetLCDiagnostics();
    bool restored=vm_protect(mach_task_self(),base,pg,FALSE,VM_PROT_READ|VM_PROT_WRITE)==KERN_SUCCESS;
    bool inaccessible=guarded&&restored&&id.before==2&&id.readable==1&&id.unreadable==1&&id.matched==1;
    if(!restored)return @"FAIL: cannot restore test page";
    // When the address range changes, removed groups must disappear both from
    // the result count and from the result list.
    *a=100;*b=100;*c=0;
    JJMemoryEngine clipped(mach_task_self());
    target[0]=target[1]=100;clipped.JJScanMemory(range,target,JJ_Search_Type_SInt);
    clipped.JJScanMemory(AddrRange{base+2*pg,base+total},target,JJ_Search_Type_SInt);
    auto cd=clipped.GetLCDiagnostics();auto ch=clipped.getResults(16);
    bool outside=cd.before==2&&cd.outside==1&&cd.readable==1&&cd.matched==1&&ch.size()==1&&ch[0]==(void*)b;
    if(!(relocation&&inaccessible&&outside))return [NSString stringWithFormat:@"FAIL: diagnostics; relocation=%@; unreadable=%@; excluded=%@",relocation?@"OK":@"FAIL",inaccessible?@"OK":@"FAIL",outside?@"OK":@"FAIL"];
    NSLog(@"PASS: diagnostics actual mapped-memory relocation, unreadable old page and out-of-range candidate removal");
    LCValueLocks locks;
    int32_t desired=999; *a=100;*b=200;
    bool set=locks.set((uint64_t)a,JJ_Search_Type_SInt,&desired) && *a==999 && locks.count()==1;
    *a=125;locks.tick();
    bool repeat=*a==999 && *b==200;
    bool unlock=locks.remove((uint64_t)a);*a=130;locks.tick();unlock=unlock && *a==130 && locks.count()==0;
    bool setAgain=locks.set((uint64_t)a,JJ_Search_Type_SInt,&desired);
    bool readOnly=vm_protect(mach_task_self(),base,pg,FALSE,VM_PROT_READ)==KERN_SUCCESS;
    locks.tick(); bool dropped=locks.count()==0;
    bool writable=vm_protect(mach_task_self(),base,pg,FALSE,VM_PROT_READ|VM_PROT_WRITE)==KERN_SUCCESS;
    if(!(set&&repeat&&unlock&&setAgain&&readOnly&&dropped&&writable)) return @"FAIL: per-address lock";
    NSLog(@"PASS: explicit per-address lock restores overwritten value, leaves other address unchanged, stops on unlock and drops read-only page");

#ifdef H5GG_LC_BIG_ENDIAN
    // Run on the actual iPhone as well, independent of the Mac shared-file test.
    const uint8_t guest100[4]={0,0,0,100},guest99[4]={0,0,0,99},guest999[4]={0,0,3,231};
    *a=100;*b=0;*c=0;memcpy(b,guest100,4);
    JJMemoryEngine guest(mach_task_self());
    target[0]=target[1]=100;guest.JJScanMemory(range,target,JJ_Search_Type_BESInt);
    auto g=guest.getResults(16);
    bool be=g.size()==1 && g[0]==(void*)b && guest.JJReadMemory(&live,(uint64_t)b,JJ_Search_Type_BESInt) && live==100;
    memcpy(b,guest99,4);target[0]=target[1]=99;guest.JJScanMemory(range,target,JJ_Search_Type_BESInt);
    g=guest.getResults(16);
    be=be && g.size()==1 && g[0]==(void*)b && guest.JJReadMemory(&live,(uint64_t)b,JJ_Search_Type_BESInt) && live==99;
    be=be && guest.JJWriteMemory(b,&desired,JJ_Search_Type_BESInt) && memcmp(b,guest999,4)==0 &&
        locks.set((uint64_t)b,JJ_Search_Type_BESInt,&desired);
    memcpy(b,guest99,4);locks.tick();
    be=be && memcmp(b,guest999,4)==0 && locks.remove((uint64_t)b) && *a==100;
    if(!be) return @"FAIL: BE guest-memory search/refine/read/write/lock";
    NSLog(@"PASS: BE guest-memory search/refine/read/write/lock on actual process pages");
#endif

#endif
    return [NSString stringWithFormat:@"%@: original JJMemoryEngine; fresh 100=%@; refresh 125=%@; refine 125=%@; write/readback=%@; range-start=%@; guard page%s",
            initial&&refresh&&refine&&write&&rangeStart?@"PASS":@"FAIL",
            initial?@"OK":@"FAIL",refresh?@"OK":@"FAIL",refine?@"OK":@"FAIL",write?@"OK":@"FAIL",rangeStart?@"OK":@"FAIL",
#ifdef H5GG_LC_BIG_ENDIAN
            "; BE guest memory PASS"
#else
            ""
#endif
            ];
}
