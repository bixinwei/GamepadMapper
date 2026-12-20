#pragma once
#include "ScanCore.hpp"
#include <vector>
#include <algorithm>
#include <mach/mach.h>
#include <sys/types.h>
#include <pthread.h>
namespace lcscan {
struct Hit {uint64_t address; Kind type;};
struct Region {uint64_t lo,hi;};
struct Stats {uint64_t regions=0,bytes=0,unreadable=0,oldCount=0,verified=0,failed=0;bool limited=false;};
class Memory {
public:
 std::vector<Hit> hits;
 Stats stats;
 double tolerance=0;
 bool scanned=false;
 static constexpr size_t maxHits=100000;
 static constexpr uint64_t maxBytes=768ULL*1024*1024;
 static bool read(uint64_t addr,void* buf,size_t len) {
   if(!addr || !len)return false;
   vm_size_t got=0;
   return vm_read_overwrite(mach_task_self(),(vm_address_t)addr,len,(vm_address_t)buf,&got)==KERN_SUCCESS && got==len;
 }
 static bool writable(uint64_t addr,size_t len) {
   vm_address_t base=(vm_address_t)addr; vm_size_t n=0; natural_t depth=0;
   for(int j=0;j<32;j++){
      vm_region_submap_info_data_64_t info{}; mach_msg_type_number_t count=VM_REGION_SUBMAP_INFO_COUNT_64;
      kern_return_t kr=vm_region_recurse_64(mach_task_self(),&base,&n,&depth,(vm_region_info_t)&info,&count);
      if(kr!=KERN_SUCCESS || !n)return false;
      if(info.is_submap){depth++;continue;}
      return contains(base,base+n,addr,len) && (info.protection&(VM_PROT_READ|VM_PROT_WRITE))==(VM_PROT_READ|VM_PROT_WRITE) && !(info.protection&VM_PROT_EXECUTE);
   }return false;
 }
 static bool write(uint64_t addr,const Value& v) {
   size_t n=size(v.type);if(!n||!writable(addr,n))return false;
   if(vm_write(mach_task_self(),(vm_address_t)addr,(vm_offset_t)v.data,(mach_msg_type_number_t)n)!=KERN_SUCCESS)return false;
   uint8_t check[8]{};return read(addr,check,n)&&!memcmp(check,v.data,n);
 }
 static std::vector<Region> regions(uint64_t start,uint64_t end) {
   std::vector<Region> out;natural_t depth=0; vm_address_t pos=(vm_address_t)start;
   uint64_t stackTop=(uint64_t)pthread_get_stackaddr_np(pthread_self()), stackSize=pthread_get_stacksize_np(pthread_self());
   uint64_t stackBottom=stackTop-stackSize;
   for(unsigned steps=0;pos<end && steps<1000000;steps++){
       vm_address_t addr=pos;vm_size_t n=0;vm_region_submap_info_data_64_t inf{};mach_msg_type_number_t count=VM_REGION_SUBMAP_INFO_COUNT_64;
       kern_return_t kr=vm_region_recurse_64(mach_task_self(),&addr,&n,&depth,(vm_region_info_t)&inf,&count);
       if(kr!=KERN_SUCCESS||!n||addr>=end)break;
       if(inf.is_submap){pos=addr;depth++;if(depth>32)break;continue;}
       if(n>UINT64_MAX-addr)break;uint64_t next=addr+n;
       if(next<=pos)break;pos=(vm_address_t)next;
       if((inf.protection&(VM_PROT_READ|VM_PROT_WRITE))!=(VM_PROT_READ|VM_PROT_WRITE)||(inf.protection&VM_PROT_EXECUTE))continue;
#ifdef VM_MEMORY_STACK
       if(inf.user_tag==VM_MEMORY_STACK)continue;
#endif
       if(addr<stackTop && next>stackBottom)continue;
       auto lo=std::max<uint64_t>(addr,start),hi=std::min<uint64_t>(next,end);if(lo<hi)out.push_back({lo,hi});
   }
   return out;
 }
 void clear(){hits.clear();stats={};scanned=false;}
 void fresh(const Value& value,uint64_t start,uint64_t end){
   clear();scanned=true;size_t len=size(value.type);if(!len||start>=end)return;
   // Snapshot mapped ranges first; allocate scratch afterward to avoid scanning scratch.
   auto ranges=regions(start,end);stats.regions=ranges.size();
   constexpr size_t chunk=256*1024;
   vm_address_t scratch=0;if(vm_allocate(mach_task_self(),&scratch,chunk,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS){stats.limited=true;return;}
   auto *buf=(uint8_t*)scratch;
   for(auto r:ranges){
      for(uint64_t p=aligned(r.lo,len);contains(r.lo,r.hi,p,len);){
        if(stats.bytes>=maxBytes||hits.size()>=maxHits){stats.limited=true;break;}
        size_t n=(size_t)std::min<uint64_t>(chunk,r.hi-p);n-=n%len;
        if(n< len)break;
        if(!read(p,buf,n)){
           // Retry individual page fragment. A hole does not invalidate later pages.
           size_t page=vm_page_size; n=(size_t)std::min<uint64_t>(r.hi-p,page-(p%page));n-=n%len;
           if(n<len){p+=len;continue;}
           if(!read(p,buf,n)){stats.unreadable++;p+=n;continue;}
        }
        stats.bytes+=n;
        for(size_t off=0;off+len<=n;off+=len){
           if(matches(buf+off,value,tolerance)){hits.push_back({p+off,value.type});if(hits.size()>=maxHits){stats.limited=true;break;}}
        }
        p+=n;
      }
      if(stats.limited)break;
   }
   vm_deallocate(mach_task_self(),scratch,chunk);
 }
 void refine(const Value& value,uint64_t start,uint64_t end){
   const bool priorLimit=stats.limited;
   stats={};stats.limited=priorLimit;stats.oldCount=hits.size();size_t n=size(value.type);std::vector<Hit> next;
   if(!n)return;
   for(auto h:hits){if(!contains(start,end,h.address,n))continue;uint8_t b[8]{};
       if(!read(h.address,b,n)){stats.unreadable++;continue;}
       stats.bytes+=n;if(matches(b,value,tolerance))next.push_back({h.address,value.type});
   }hits.swap(next);scanned=true;
 }
};
}
