#pragma once
#include "ScanCore.hpp"
#include <vector>
#include <algorithm>
#include <mach/mach.h>
#include <sys/types.h>
#include <pthread.h>
namespace lcscan {

struct Region {uint64_t lo,hi;};
struct Stats {
 uint64_t regions=0,scannedRegions=0,plannedBytes=0,bytes=0,freshBytes=0,unreadable=0,freshUnreadable=0,oldCount=0,checked=0,verified=0,failed=0;
 bool limited=false, enumerationIncomplete=false;
};
class Memory {
public:
 // All candidates in a search have one numeric type. Store just 8-byte addresses.
 std::vector<uint64_t> hits;
 Kind resultType=Kind::Invalid;
 Stats stats;
 double tolerance=0;
 bool scanned=false;
 // Independent of bytes scanned; up to 32 MiB of compact candidates.
 static constexpr size_t maxHits=4*1024*1024;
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
 static std::vector<Region> regions(uint64_t start,uint64_t end,bool &incomplete) {
   std::vector<Region> out;natural_t depth=0; vm_address_t pos=(vm_address_t)start;
   uint64_t stackTop=(uint64_t)pthread_get_stackaddr_np(pthread_self()), stackSize=pthread_get_stacksize_np(pthread_self());
   uint64_t stackBottom=stackTop-stackSize;
   unsigned steps=0;
   for(;pos<end && steps<1000000;steps++){
       uint64_t requested=pos;
       vm_address_t addr=pos;vm_size_t n=0;vm_region_submap_info_data_64_t inf{};mach_msg_type_number_t count=VM_REGION_SUBMAP_INFO_COUNT_64;
       kern_return_t kr=vm_region_recurse_64(mach_task_self(),&addr,&n,&depth,(vm_region_info_t)&inf,&count);
       if(kr==KERN_INVALID_ADDRESS || addr>=end)break;
       if(kr!=KERN_SUCCESS||!n){incomplete=true;break;}
       if(inf.is_submap){pos=std::max<uint64_t>(addr,requested);depth++;if(depth>32){incomplete=true;break;}continue;}
       if(n>UINT64_MAX-addr){incomplete=true;break;}uint64_t next=addr+n;
       if(next<=pos){incomplete=true;break;}pos=(vm_address_t)next;
       if((inf.protection&(VM_PROT_READ|VM_PROT_WRITE))!=(VM_PROT_READ|VM_PROT_WRITE)||(inf.protection&VM_PROT_EXECUTE))continue;
       // Only exclude the scanner's own stack, not game/main-thread stacks.
       if(addr<stackTop && next>stackBottom)continue;
       auto lo=std::max<uint64_t>(addr,std::max(start,requested)),hi=std::min<uint64_t>(next,end);
       if(lo<hi){if(!out.empty()&&out.back().hi==lo)out.back().hi=hi;else out.push_back({lo,hi});}
   }
   if(steps>=1000000)incomplete=true;
   return out;
 }
 void clear(){std::vector<uint64_t>().swap(hits);stats={};scanned=false;resultType=Kind::Invalid;}
 void fresh(const Value& value,uint64_t start,uint64_t end){
   clear();scanned=true;resultType=value.type;size_t len=size(value.type);if(!len||start>=end)return;
   auto ranges=regions(start,end,stats.enumerationIncomplete);stats.regions=ranges.size();
   for(auto r:ranges)stats.plannedBytes+=r.hi-r.lo;
   // Fixed-size scratch, no arbitrary total-byte cutoff.
   constexpr size_t chunk=256*1024;
   vm_address_t scratch=0;
   if(vm_allocate(mach_task_self(),&scratch,chunk,VM_FLAGS_ANYWHERE)!=KERN_SUCCESS){stats.limited=true;return;}
   struct Scratch {vm_address_t address;size_t length;~Scratch(){vm_deallocate(mach_task_self(),address,length);}} guard{scratch,chunk};
   auto *buf=(uint8_t*)scratch;
   const bool integer=integerKind(value.type);
   for(auto r:ranges){
      stats.scannedRegions++;
      for(uint64_t p=integer?r.lo:aligned(r.lo,len);contains(r.lo,r.hi,p,len);){
        size_t n=(size_t)std::min<uint64_t>(chunk,r.hi-p);
        if(!integer)n-=n%len;
        if(!read(p,buf,n)){
           // Retry one page fragment, including candidates straddling adjacent pages.
           size_t page=vm_page_size; n=(size_t)std::min<uint64_t>(r.hi-p,page-(p%page));
           if(!integer)n-=n%len;
           if(n<len)n=len;
           if(!read(p,buf,n)){
              stats.unreadable++;stats.freshUnreadable++;
              uint64_t next=p+(page-(p%page));
              p=integer?next:aligned(next,len);continue;
           }
        }
        uint64_t next=nextChunk(p,n,value.type);
        if(next<=p)break;
        stats.bytes+=next-p;
        // Count the tail bytes when the read reached the end of a region.
        if(p+n==r.hi && next<r.hi)stats.bytes+=r.hi-next;
        stats.freshBytes=stats.bytes;
        if(!scanChunk(buf,n,p,value,tolerance,[&](uint64_t addr){
            if(hits.size()>=maxHits)return false;
            hits.push_back(addr);return true;
        })){stats.limited=true;break;}
        p=next;
      }
      if(stats.limited)break;
   }
 }
 void refine(const Value& value,uint64_t start,uint64_t end){
   if(!scanned||value.type!=resultType)return;
   const auto prior=stats;
   stats={};stats.limited=prior.limited;stats.enumerationIncomplete=prior.enumerationIncomplete;
   stats.regions=prior.regions;stats.scannedRegions=prior.scannedRegions;stats.plannedBytes=prior.plannedBytes;
   stats.freshBytes=prior.freshBytes;stats.freshUnreadable=prior.freshUnreadable;stats.oldCount=hits.size();
   // Re-read all candidates; group nearby addresses by page to avoid millions
   // of system calls in dense results. A failed page read retries exact addresses.
   uint8_t pageBuf[16384];uint64_t cached=0;bool cacheValid=false;
   const size_t page=vm_page_size;
   refineAddresses(hits,value,start,end,tolerance,[&](uint64_t address,void *b,size_t n){
       bool ok=false;
       uint64_t base=address-address%page;
       if(page<=sizeof(pageBuf)&&address-base+n<=page){
           if(!cacheValid||cached!=base){cached=base;cacheValid=read(base,pageBuf,page);}
           if(cacheValid){std::memcpy(b,pageBuf+(address-base),n);ok=true;}
       }
       if(!ok)ok=read(address,b,n);
       if(ok){stats.checked++;stats.bytes+=n;}else stats.unreadable++;
       return ok;
   });
   scanned=true;
 }
};
}
