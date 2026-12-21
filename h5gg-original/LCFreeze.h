#pragma once
#include <map>
#include <mutex>
#include <cstring>
#include <dispatch/dispatch.h>

// Explicit temporary holds in writable, non-executable memory of this task.
class LCValueLocks {
    struct Stamp {
        uint64_t base,size,offsetAtAddress;
        uint32_t object,tag;
        vm_prot_t prot;
        bool same(const Stamp& o) const {
            if(prot!=o.prot || tag!=o.tag || offsetAtAddress!=o.offsetAtAddress) return false;
            // A mapping can split/merge while the same backing object and address
            // remain valid. If identity is unavailable, retain conservative bounds.
            if(object && o.object) return object==o.object;
            return object==o.object && base==o.base && size==o.size;
        }
    };
    struct Entry { Stamp stamp; int type; alignas(8) uint8_t bytes[8]; };
public:
    struct Stats {
        uint64_t active=0,ticks=0,overwrites=0,restores=0,mismatches=0,dropped=0,readErrors=0,writeErrors=0;
        bool paused=false;
        const char* reason="none";
    };
private:
    std::mutex mutex_;
    std::map<uint64_t,Entry> entries_;
    JJMemoryEngine engine_{mach_task_self()};
    Stats stats_;
    bool paused_=false;
    static bool region(uint64_t addr,int type,Stamp& out) {
        if(!addr || type<=0 || type>=JJ_Search_Type_Max) return false;
        natural_t depth=0;
        for(unsigned i=0;i<32;i++) {
            vm_address_t base=(vm_address_t)addr;vm_size_t size=0;
            vm_region_submap_info_data_64_t info={0};
            mach_msg_type_number_t count=VM_REGION_SUBMAP_INFO_COUNT_64;
            kern_return_t r=vm_region_recurse_64(mach_task_self(),&base,&size,&depth,(vm_region_info_t)&info,&count);
            if(r!=KERN_SUCCESS || addr<base || addr-base>=size) return false;
            if(info.is_submap) {++depth;continue;}
            if((uint64_t)JJ_Search_Type_Len[type]>size-(addr-base) ||
               (info.protection&(VM_PROT_READ|VM_PROT_WRITE))!=(VM_PROT_READ|VM_PROT_WRITE) ||
               (info.protection&VM_PROT_EXECUTE)) return false;
            out={base,size,(uint64_t)info.offset+(addr-base),(uint32_t)info.object_id,(uint32_t)info.user_tag,info.protection};
            return true;
        }
        return false;
    }
    bool reconcile(uint64_t addr,Entry& e,void* observed=nullptr) {
        Stamp current={};
        alignas(8) uint8_t live[8]={};
        if(!region(addr,e.type,current) || !e.stamp.same(current)) {stats_.reason="mapping_changed";return false;}
        if(!engine_.JJReadMemory(live,addr,e.type)) {++stats_.readErrors;stats_.reason="read_failed";return false;}
        const size_t len=JJ_Search_Type_Len[e.type];
        if(memcmp(live,e.bytes,len)!=0) {
            ++stats_.overwrites;
            if(!engine_.JJWriteMemory((void*)addr,e.bytes,e.type)) {++stats_.writeErrors;stats_.reason="write_failed";return false;}
            // Real read-back, never assume success merely because vm_write returned success.
            if(!engine_.JJReadMemory(live,addr,e.type)) {++stats_.readErrors;stats_.reason="read_failed";return false;}
            if(memcmp(live,e.bytes,len)==0) {++stats_.restores;}
            else {++stats_.mismatches; stats_.reason="overwritten_immediately";}
        }
        if(observed) memcpy(observed,live,len);
        return true;
    }
    // Called only with mutex_ held, including foreground transition.
    void tickLocked() {
        if(paused_ || entries_.empty()) return;
        ++stats_.ticks;
        for(auto it=entries_.begin();it!=entries_.end();) {
            if(!reconcile(it->first,it->second)) {++stats_.dropped;it=entries_.erase(it);}
            else ++it;
        }
    }
public:
    void pause() {
        std::lock_guard<std::mutex> lock(mutex_);
        paused_=true;
    }
    void resume() {
        std::lock_guard<std::mutex> lock(mutex_);
        if(!paused_) return;
        paused_=false;
        // Validate the saved mapping before performing any foreground write.
        tickLocked();
    }
    bool set(uint64_t addr,int type,const void* bytes) {
        std::lock_guard<std::mutex> lock(mutex_);
        if(paused_) return false;
        if(entries_.empty()) stats_=Stats{};
        Entry e={};
        if(!region(addr,type,e.stamp)) {stats_.reason="invalid_address";return false;}
        if(entries_.size()>=16 && !entries_.count(addr)) {stats_.reason="limit";return false;}
        uint64_t end=addr+JJ_Search_Type_Len[type];
        for(const auto& item:entries_)
            if(item.first!=addr && addr<item.first+JJ_Search_Type_Len[item.second.type] && item.first<end) {
                stats_.reason="overlap";return false;
            }
        e.type=type; memcpy(e.bytes,bytes,JJ_Search_Type_Len[type]);
        if(!engine_.JJWriteMemory((void*)addr,e.bytes,type)) {++stats_.writeErrors;stats_.reason="write_failed";return false;}
        // Initial write may materialize a private page. Record the mapping AFTER
        // this write, rather than silently rejecting its legitimate transition.
        if(!region(addr,type,e.stamp)) {stats_.reason="mapping_changed";return false;}
        alignas(8) uint8_t live[8]={};
        if(!engine_.JJReadMemory(live,addr,type)) {++stats_.readErrors;stats_.reason="read_failed";return false;}
        if(memcmp(live,e.bytes,JJ_Search_Type_Len[type])!=0) {++stats_.mismatches;stats_.reason="overwritten_immediately";}
        entries_[addr]=e;
        return true;
    }
    void tick() {
        std::lock_guard<std::mutex> lock(mutex_);
        tickLocked();
    }
    // Manual refresh verifies this address immediately, then returns actual
    // read-back bytes in the locked type. A competing writer can still win.
    bool readActive(uint64_t addr,int& type,void* observed,void* desired=nullptr) {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it=entries_.find(addr);
        if(it==entries_.end()) return false;
        if(paused_) {
            // WebView callbacks can arrive while inactive. Do not restore or
            // discard the lock here; resume validates it against the live map.
            Stamp current={};
            if(!region(addr,it->second.type,current) || !it->second.stamp.same(current) ||
               !engine_.JJReadMemory(observed,addr,it->second.type)) return false;
        } else if(!reconcile(addr,it->second,observed)) {++stats_.dropped;entries_.erase(it);return false;}
        type=it->second.type;
        if(desired) memcpy(desired,it->second.bytes,JJ_Search_Type_Len[type]);
        return true;
    }
    Stats diagnostics() {std::lock_guard<std::mutex> lock(mutex_);Stats s=stats_;s.active=entries_.size();s.paused=paused_;if(paused_) s.reason="background_paused";return s;}
    bool remove(uint64_t addr) { std::lock_guard<std::mutex> lock(mutex_); return entries_.erase(addr)!=0; }
    bool contains(uint64_t addr) { std::lock_guard<std::mutex> lock(mutex_); return entries_.count(addr)!=0; }
    size_t count() { std::lock_guard<std::mutex> lock(mutex_); return entries_.size(); }
    size_t clear(const char* reason="manual") {
        std::lock_guard<std::mutex> lock(mutex_);size_t n=entries_.size();entries_.clear();
        if(n) stats_.reason=reason;
        if(strcmp(reason,"manual")==0) stats_=Stats{};
        return n;
    }
    bool get(uint64_t addr,int type,void* out) {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it=entries_.find(addr);
        if(it==entries_.end() || it->second.type!=type) return false;
        memcpy(out,it->second.bytes,JJ_Search_Type_Len[type]);
        return true;
    }
};
// Shared by production and the asynchronous native test. Keep the object alive
// until the source's cancel handler has completed; production owns it statically.
static dispatch_source_t LCCreateFreezeTimer(LCValueLocks* locks) {
    dispatch_queue_attr_t attr=dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0);
    dispatch_queue_t queue=dispatch_queue_create("org.h5gg.local-locks",attr);
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,DISPATCH_TIMER_STRICT,queue);
    if(!timer) return nil;
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_MSEC),8*NSEC_PER_MSEC,1*NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer,^{ locks->tick(); });
    dispatch_resume(timer);
    return timer;
}
