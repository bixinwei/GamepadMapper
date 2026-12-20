#pragma once
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <vector>
#include <string>
#include <set>
#include <map>
#include <algorithm>
#include <chrono>
#include <limits>
#include <cstring>

// Bounded same-task pointer discovery. Persist module UUID + relative offset,
// never raw process addresses as reusable write targets.
struct LCSpan { uint64_t lo,hi; };
struct LCModuleSpan { std::string uuid,name; uint64_t base,lo,hi; };
struct LCChain { std::string uuid,name; uint64_t root; std::vector<uint64_t> offsets; };
struct LCScanResult {
    std::vector<LCChain> chains;
    uint64_t scanned=0;
    unsigned depth=0;
    bool limited=false;
};
static constexpr uint64_t LCMaxOffset=0x2000;
static constexpr size_t LCMaxChains=96;
static constexpr unsigned LCMaxDepth=4;
static bool LCRead(uint64_t addr,void* dst,size_t n) {
    if(!addr || !n || addr>UINT64_MAX-n) return false;
    vm_size_t actual=0;
    return vm_read_overwrite(mach_task_self(),(vm_address_t)addr,(vm_size_t)n,(vm_address_t)dst,&actual)==KERN_SUCCESS && actual==n;
}
static bool LCWritable(uint64_t addr,size_t n) {
    if(!addr || !n || addr>UINT64_MAX-n) return false;
    mach_vm_address_t base=addr;mach_vm_size_t size=0;
    mach_port_t obj=MACH_PORT_NULL;vm_region_basic_info_data_64_t info={0};
    mach_msg_type_number_t count=VM_REGION_BASIC_INFO_COUNT_64;
    kern_return_t r=mach_vm_region(mach_task_self(),&base,&size,VM_REGION_BASIC_INFO_64,(vm_region_info_t)&info,&count,&obj);
    if(obj!=MACH_PORT_NULL) mach_port_deallocate(mach_task_self(),obj);
    return r==KERN_SUCCESS && addr>=base && addr-base<size && n<=size-(addr-base) &&
        (info.protection&(VM_PROT_READ|VM_PROT_WRITE))==(VM_PROT_READ|VM_PROT_WRITE) && !(info.protection&VM_PROT_EXECUTE);
}
static uint64_t LCPointerValue(uint64_t raw) {
    // Normal arm64 pointers and the top-byte-ignore form. Do not guess PAC bits.
    uint64_t p=raw&UINT64_C(0x00ffffffffffffff);
    return p>=vm_page_size && p<UINT64_C(0x800000000000)?p:0;
}
static std::string LCHexUUID(const uint8_t* bytes) {
    static const char* hex="0123456789abcdef";std::string out;
    for(int i=0;i<16;i++){out+=hex[bytes[i]>>4];out+=hex[bytes[i]&15];}return out;
}
static bool LCEligibleImage(const std::string& name) {
    if(name.empty() || name.find("/System/")!=std::string::npos || name.find("/usr/lib/")!=std::string::npos ||
       name.find("/usr/bin/")!=std::string::npos || name.find("/Library/Apple/")!=std::string::npos) return false;
    auto slash=name.find_last_of('/');std::string leaf=name.substr(slash==std::string::npos?0:slash+1);
    if(leaf.find("H5GG")!=std::string::npos || leaf.find("GamepadMapper")!=std::string::npos ||
       leaf.find("LiveContainer")!=std::string::npos || leaf.find("TweakLoader")!=std::string::npos) return false;
    return name.find(".app/")!=std::string::npos || name.find("/Containers/")!=std::string::npos ||
           name.find("/Application/")!=std::string::npos;
}
static std::vector<LCModuleSpan> LCModules() {
    std::vector<LCModuleSpan> result;
    const uint32_t n=std::min<uint32_t>(_dyld_image_count(),4096);
    for(uint32_t i=0;i<n;i++) {
        const char* path=_dyld_get_image_name(i);
        if(!path || !LCEligibleImage(path)) continue;
        const mach_header* h=_dyld_get_image_header(i);
        mach_header_64 hdr={};
        if(!h || !LCRead((uint64_t)h,&hdr,sizeof(hdr)) || hdr.magic!=MH_MAGIC_64)continue;
        if(hdr.sizeofcmds>4*1024*1024 || hdr.ncmds>8192 || !hdr.sizeofcmds)continue;
        uint64_t base=(uint64_t)h;
        intptr_t slide=_dyld_get_image_vmaddr_slide(i);
        std::string uuid;std::vector<LCSpan> segs;
        std::vector<uint8_t> commands(hdr.sizeofcmds);
        if(!LCRead(base+sizeof(hdr),commands.data(),commands.size()))continue;
        const uint8_t* ptr=commands.data();size_t remaining=commands.size();
        for(uint32_t j=0;j<hdr.ncmds;j++) {
            if(remaining<sizeof(load_command)) break;
            const load_command* lc=(const load_command*)ptr;
            if(lc->cmdsize<sizeof(load_command)||lc->cmdsize>remaining)break;
            if(lc->cmd==LC_UUID && lc->cmdsize>=sizeof(uuid_command)) uuid=LCHexUUID(((const uuid_command*)lc)->uuid);
            if(lc->cmd==LC_SEGMENT_64 && lc->cmdsize>=sizeof(segment_command_64)) {
                const auto* seg=(const segment_command_64*)lc;
                if((seg->initprot&(VM_PROT_READ|VM_PROT_WRITE))==(VM_PROT_READ|VM_PROT_WRITE) &&
                   !(seg->initprot&VM_PROT_EXECUTE) && seg->vmsize>0) {
                    uint64_t lo=seg->vmaddr+(uint64_t)slide;
                    if(lo>=base && seg->vmsize<=UINT64_MAX-lo) segs.push_back({lo,lo+seg->vmsize});
                }
            }
            ptr+=lc->cmdsize;remaining-=lc->cmdsize;
        }
        if(uuid.size()!=32)continue;
        std::string name(path);name=name.substr(name.find_last_of('/')+1);
        for(auto s:segs) result.push_back({uuid,name,base,s.lo,s.hi});
    }
    return result;
}
static const LCModuleSpan* LCModuleFor(const std::vector<LCModuleSpan>& modules,uint64_t addr,size_t n=8) {
    for(const auto& m:modules) if(addr>=m.lo && addr<m.hi && n<=m.hi-addr && addr>=m.base)return &m;
    return nullptr;
}
static uint64_t LCResolve(const LCChain& chain,const std::vector<LCModuleSpan>& modules,size_t width) {
    if(chain.uuid.size()!=32 || chain.offsets.size()>LCMaxDepth || width==0 || width>8)return 0;
    uint64_t addr=0;
    for(const auto& m:modules) if(m.uuid==chain.uuid && chain.root<=UINT64_MAX-m.base) {
        uint64_t p=m.base+chain.root;
        size_t n=chain.offsets.empty()?width:8;
        if(p>=m.lo && p<m.hi && n<=m.hi-p) {
            // A UUID loaded twice at different addresses is ambiguous.
            if(addr && addr!=p)return 0;
            addr=p;
        }
    }
    if(!addr)return 0;
    std::set<uint64_t> visited;
    for(uint64_t off:chain.offsets) {
        if(off>LCMaxOffset || !visited.insert(addr).second)return 0;
        uint64_t raw=0;if(!LCRead(addr,&raw,8))return 0;
        uint64_t p=LCPointerValue(raw);if(!p || p>UINT64_MAX-off)return 0;
        addr=p+off;
    }
    return LCWritable(addr,width)?addr:0;
}
static std::vector<LCSpan> LCWritableSpans() {
    std::vector<LCSpan> spans;
    vm_address_t addr=0;
    natural_t depth=0;
    for(unsigned i=0;i<12000 && addr<UINT64_C(0x800000000000);i++) {
        vm_size_t size=0;vm_region_submap_info_data_64_t info={0};
        mach_msg_type_number_t count=VM_REGION_SUBMAP_INFO_COUNT_64;
        if(vm_region_recurse_64(mach_task_self(),&addr,&size,&depth,(vm_region_info_t)&info,&count)!=KERN_SUCCESS || !size)break;
        if(info.is_submap){++depth;continue;}
        if((info.protection&(VM_PROT_READ|VM_PROT_WRITE))==(VM_PROT_READ|VM_PROT_WRITE) &&
           !(info.protection&VM_PROT_EXECUTE) && size<=UINT64_MAX-addr) {
            // Stack pointers are not stable module roots. Exclude stack/guard tags.
            if(info.user_tag!=30 && info.user_tag!=31)spans.push_back({(uint64_t)addr,(uint64_t)addr+size});
        }
        if(size>UINT64_MAX-addr)break;
        addr+=size;
    }
    return spans;
}
struct LCNode { uint64_t slot,score;std::vector<uint64_t> offsets,visited; };
// Testable with only scratch VM spans, used unchanged for actual discovery.
static LCScanResult LCFindChains(uint64_t target,size_t width,const std::vector<LCModuleSpan>& modules,
                                const std::vector<LCSpan>& spans,uint64_t maxPerPass=256ULL*1024*1024,
                                unsigned depthLimit=LCMaxDepth) {
    LCScanResult out;
    if(!LCWritable(target,width) || modules.empty())return out;
    if(const auto* m=LCModuleFor(modules,target,width)) {
        out.chains.push_back({m->uuid,m->name,target-m->base,{}});
        return out;
    }
    std::vector<LCSpan> scan;
    // Check durable roots first on each pass, then heap regions nearest the
    // selected data. Bound total VM reading and the candidate fanout.
    for(const auto& m:modules)scan.push_back({m.lo,m.hi});
    auto ordered=spans;
    auto dist=[&](LCSpan s){return target<s.lo?s.lo-target:(target>=s.hi?target-s.hi:0);};
    std::stable_sort(ordered.begin(),ordered.end(),[&](LCSpan a,LCSpan b){return dist(a)<dist(b);});
    scan.insert(scan.end(),ordered.begin(),ordered.end());
    std::vector<uint64_t> buffer(32768);
    std::vector<LCNode> frontier{{target,0,{}, {target}}};
    std::set<std::string> keys;
    auto deadline=std::chrono::steady_clock::now()+std::chrono::seconds(15);
    for(unsigned depth=1;depth<=std::min(depthLimit,LCMaxDepth) && !frontier.empty();depth++) {
        out.depth=depth;uint64_t pass=0;
        std::sort(frontier.begin(),frontier.end(),[](const LCNode&a,const LCNode&b){return a.slot<b.slot;});
        std::multimap<uint64_t,LCNode> best;
        std::set<uint64_t> keptSlots;
        for(const auto& span:scan) {
            if(span.hi<=span.lo || span.lo>UINT64_MAX-7)continue;
            uint64_t lo=(span.lo+7)&~UINT64_C(7),hi=span.hi&~UINT64_C(7);
            for(uint64_t pos=lo;pos<hi;) {
                if(pass>=maxPerPass || std::chrono::steady_clock::now()>=deadline) {out.limited=true;break;}
                size_t bytes=(size_t)std::min<uint64_t>(std::min<uint64_t>(hi-pos,buffer.size()*8),maxPerPass-pass);
                bytes&=~size_t(7);if(!bytes)break;
                pass+=bytes;out.scanned+=bytes;
                if(LCRead(pos,buffer.data(),bytes)) {
                    for(size_t k=0;k<bytes/8;k++) {
                        uint64_t p=LCPointerValue(buffer[k]); if(!p)continue;
                        uint64_t slot=pos+k*8, upper=p+LCMaxOffset;
                        auto it=std::lower_bound(frontier.begin(),frontier.end(),p,[](const LCNode& n,uint64_t a){return n.slot<a;});
                        unsigned matches=0;
                        for(;it!=frontier.end() && it->slot<=upper && matches<4;it++,matches++) {
                            if(std::find(it->visited.begin(),it->visited.end(),slot)!=it->visited.end())continue;
                            uint64_t off=it->slot-p;
                            LCNode n{slot,it->score+off,it->offsets,it->visited};
                            n.offsets.insert(n.offsets.begin(),off);n.visited.push_back(slot);
                            if(const auto* m=LCModuleFor(modules,slot)) {
                                LCChain c{m->uuid,m->name,slot-m->base,n.offsets};
                                std::string key=c.uuid+":"+std::to_string(c.root);
                                for(auto x:c.offsets)key+=":"+std::to_string(x);
                                if(out.chains.size()<LCMaxChains && keys.insert(key).second &&
                                   LCResolve(c,modules,width)==target)out.chains.push_back(c);
                            } else if(depth<depthLimit && !keptSlots.count(slot)) {
                                if(best.size()>=768 && n.score>=best.rbegin()->first)continue;
                                if(best.size()>=768){auto last=std::prev(best.end());keptSlots.erase(last->second.slot);best.erase(last);}
                                keptSlots.insert(slot);best.emplace(n.score,std::move(n));
                            }
                        }
                    }
                }
                pos+=bytes;
            }
            if(out.chains.size()>=LCMaxChains || pass>=maxPerPass || std::chrono::steady_clock::now()>=deadline)break;
        }
        if(out.chains.size()>=LCMaxChains || std::chrono::steady_clock::now()>=deadline)break;
        frontier.clear();for(auto& entry:best)frontier.push_back(std::move(entry.second));
    }
    std::stable_sort(out.chains.begin(),out.chains.end(),[](const LCChain&a,const LCChain&b){
        if(a.offsets.size()!=b.offsets.size())return a.offsets.size()<b.offsets.size();
        uint64_t sa=0,sb=0;for(auto x:a.offsets)sa+=x;for(auto x:b.offsets)sb+=x;return sa<sb;
    });
    return out;
}

struct LCConsensus {uint64_t address=0;size_t agreeing=0;bool conflict=false;};
static LCConsensus LCResolveConsensus(const std::vector<LCChain>& chains,const std::vector<LCModuleSpan>& mods,size_t width) {
    LCConsensus x;
    for(const auto& c:chains) {
        uint64_t a=LCResolve(c,mods,width);if(!a)continue;
        if(x.address && x.address!=a){x.conflict=true;break;}
        x.address=a;++x.agreeing;
    }
    if(x.conflict || !x.address || x.agreeing<std::min<size_t>(2,chains.size()))x.address=0;
    return x;
}
struct LCVerification {uint64_t address=0;std::vector<LCChain> chains;const char* status="no_match";};
static LCVerification LCVerifyChains(const std::vector<LCChain>& chains,const std::vector<LCModuleSpan>& mods,
                                     uint64_t first,const void* observed,size_t width) {
    LCVerification result;
    if(!width || width>8 || !observed)return result;
    std::map<uint64_t,std::vector<LCChain>> matches;
    bool sameAddress=false;
    for(const auto& c:chains) {
        uint64_t a=LCResolve(c,mods,width);if(!a)continue;
        alignas(8) uint8_t actual[8]={0};
        if(!LCRead(a,actual,width) || memcmp(actual,observed,width)!=0)continue;
        if(a==first){sameAddress=true;continue;}
        matches[a].push_back(c);
    }
    if(matches.empty()){result.status=sameAddress?"same_address":"no_match";return result;}
    if(matches.size()!=1 || sameAddress){result.status="ambiguous";return result;}
    result.address=matches.begin()->first;result.chains=std::move(matches.begin()->second);result.status="ok";
    return result;
}
