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
    return [NSString stringWithFormat:@"%@: original JJMemoryEngine; fresh 100=%@; refresh 125=%@; refine 125=%@; write/readback=%@; range-start=%@; guard page",
            initial&&refresh&&refine&&write&&rangeStart?@"PASS":@"FAIL",
            initial?@"OK":@"FAIL",refresh?@"OK":@"FAIL",refine?@"OK":@"FAIL",write?@"OK":@"FAIL",rangeStart?@"OK":@"FAIL"];
}
