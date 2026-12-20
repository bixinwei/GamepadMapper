#pragma once
#include <map>
#include <mutex>
#include <cstring>

// Explicit, temporary per-address holds. Never write executable memory,
// change protections, or target any other task.
class LCValueLocks {
    struct Stamp {
        uint64_t base, size, offset;
        vm_prot_t prot;
        bool operator==(const Stamp& o) const {
            return base==o.base && size==o.size && offset==o.offset && prot==o.prot;
        }
    };
    struct Entry { Stamp stamp; int type; alignas(8) uint8_t bytes[8]; };
    std::mutex mutex_;
    std::map<uint64_t, Entry> entries_;
    JJMemoryEngine engine_{mach_task_self()};

    static bool region(uint64_t addr, int type, Stamp& out) {
        if(!addr || type<=0 || type>=JJ_Search_Type_Max) return false;
        mach_vm_address_t base=addr; mach_vm_size_t size=0;
        mach_port_t object=MACH_PORT_NULL;
        vm_region_basic_info_data_64_t info={0};
        mach_msg_type_number_t count=VM_REGION_BASIC_INFO_COUNT_64;
        kern_return_t r=mach_vm_region(mach_task_self(),&base,&size,VM_REGION_BASIC_INFO_64,(vm_region_info_t)&info,&count,&object);
        if(object!=MACH_PORT_NULL) mach_port_deallocate(mach_task_self(),object);
        if(r!=KERN_SUCCESS || addr<base || addr-base>=size ||
           (uint64_t)JJ_Search_Type_Len[type]>size-(addr-base) ||
           (info.protection&(VM_PROT_READ|VM_PROT_WRITE))!=(VM_PROT_READ|VM_PROT_WRITE) ||
           (info.protection&VM_PROT_EXECUTE)) return false;
        out={base,size,(uint64_t)info.offset,info.protection};
        return true;
    }
public:
    bool set(uint64_t addr,int type,const void* bytes) {
        std::lock_guard<std::mutex> lock(mutex_);
        Entry e={};
        if(!region(addr,type,e.stamp)) return false;
        if(entries_.size()>=16 && !entries_.count(addr)) return false;
        uint64_t end=addr+JJ_Search_Type_Len[type];
        for(const auto& item:entries_)
            if(item.first!=addr && addr<item.first+JJ_Search_Type_Len[item.second.type] && item.first<end)
                return false;
        e.type=type;
        memcpy(e.bytes,bytes,JJ_Search_Type_Len[type]);
        if(!engine_.JJWriteMemory((void*)addr,e.bytes,type)) return false;
        entries_[addr]=e;
        return true;
    }
    void tick() {
        std::lock_guard<std::mutex> lock(mutex_);
        for(auto it=entries_.begin();it!=entries_.end();) {
            uint64_t addr=it->first;
            Entry& e=it->second;
            Stamp current={};
            alignas(8) uint8_t live[8]={};
            bool ok=region(addr,e.type,current) && current==e.stamp &&
                engine_.JJReadMemory(live,addr,e.type);
            if(ok && memcmp(live,e.bytes,JJ_Search_Type_Len[e.type])!=0)
                ok=engine_.JJWriteMemory((void*)addr,e.bytes,e.type);
            if(!ok) it=entries_.erase(it); else ++it;
        }
    }
    bool remove(uint64_t addr) { std::lock_guard<std::mutex> lock(mutex_); return entries_.erase(addr)!=0; }
    bool contains(uint64_t addr) { std::lock_guard<std::mutex> lock(mutex_); return entries_.count(addr)!=0; }
    size_t count() { std::lock_guard<std::mutex> lock(mutex_); return entries_.size(); }
    size_t clear() { std::lock_guard<std::mutex> lock(mutex_); size_t n=entries_.size();entries_.clear();return n; }
    bool get(uint64_t addr,int type,void* out) {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it=entries_.find(addr);
        if(it==entries_.end() || it->second.type!=type) return false;
        memcpy(out,it->second.bytes,JJ_Search_Type_Len[type]);
        return true;
    }
};
