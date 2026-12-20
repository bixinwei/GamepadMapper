#pragma once
// Numeric types and range-matching adapted from the MIT-licensed H5GG engine.
// Copyright (c) 2023 RootHide; see LICENSE.upstream.
#include <cstdint>
#include <cstring>
#include <cstdlib>
#include <cerrno>
#include <cmath>
#include <limits>
#include <string>
#include <cstdio>
#include <type_traits>
#include <algorithm>
#include <vector>
namespace lcscan {
enum class Kind : uint8_t { I8,U8,I16,U16,I32,U32,I64,U64,F32,F64,Invalid };
inline constexpr const char *names[]={"I8","U8","I16","U16","I32","U32","I64","U64","F32","F64"};
inline Kind kind(const std::string& s) { for(int i=0;i<10;i++) if(s==names[i]) return Kind(i); return Kind::Invalid; }
inline size_t size(Kind k) { static constexpr size_t n[]={1,1,2,2,4,4,8,8,4,8,0}; return n[int(k)]; }
struct Value { alignas(8) uint8_t data[8]{}; Kind type=Kind::Invalid; };
template<typename T> bool parseOne(const std::string& s,Value& v) {
    if(s.empty()) return false;
    char* end=nullptr; errno=0; T n{};
    if constexpr(std::is_floating_point_v<T>) {
        double x=strtod(s.c_str(),&end);
        if(!std::isfinite(x) || x>std::numeric_limits<T>::max() || x<-std::numeric_limits<T>::max()) return false;
        n=static_cast<T>(x);
    } else if constexpr(std::is_signed_v<T>) {
        long long x=strtoll(s.c_str(),&end,10);
        if(x<std::numeric_limits<T>::min() || x>std::numeric_limits<T>::max()) return false;
        n=static_cast<T>(x);
    } else {
        if(s.find('-')!=std::string::npos) return false;
        unsigned long long x=strtoull(s.c_str(),&end,10);
        if(x>std::numeric_limits<T>::max()) return false;
        n=static_cast<T>(x);
    }
    if(errno==ERANGE || end==s.c_str() || !end || *end!='\0') return false;
    std::memcpy(v.data,&n,sizeof(n)); return true;
}
inline bool parse(const std::string& s,Kind k,Value& v) {
    v=Value{}; v.type=k;
    switch(k) {
#define PARSE(K,T) case Kind::K:return parseOne<T>(s,v)
    PARSE(I8,int8_t); PARSE(U8,uint8_t); PARSE(I16,int16_t); PARSE(U16,uint16_t);
    PARSE(I32,int32_t); PARSE(U32,uint32_t); PARSE(I64,int64_t); PARSE(U64,uint64_t);
    PARSE(F32,float); PARSE(F64,double);
#undef PARSE
    default:return false;
    }
}
template<typename T> inline T get(const void* p){ T t{}; std::memcpy(&t,p,sizeof(t)); return t; }
inline bool matches(const void* b,const Value& v,double tolerance=0) {
    if(v.type==Kind::F32) { double x=get<float>(b), y=get<float>(v.data);return std::isfinite(x)&&std::fabs(x-y)<=tolerance; }
    if(v.type==Kind::F64) { double x=get<double>(b), y=get<double>(v.data);return std::isfinite(x)&&std::fabs(x-y)<=tolerance; }
    return size(v.type)!=0 && std::memcmp(b,v.data,size(v.type))==0;
}
inline std::string format(const void* b,Kind k) {
    char s[96]={0};
    switch(k) {
    case Kind::I8:std::snprintf(s,sizeof(s),"%d",int(get<int8_t>(b)));break;
    case Kind::U8:std::snprintf(s,sizeof(s),"%u",unsigned(get<uint8_t>(b)));break;
    case Kind::I16:std::snprintf(s,sizeof(s),"%d",int(get<int16_t>(b)));break;
    case Kind::U16:std::snprintf(s,sizeof(s),"%u",unsigned(get<uint16_t>(b)));break;
    case Kind::I32:std::snprintf(s,sizeof(s),"%d",get<int32_t>(b));break;
    case Kind::U32:std::snprintf(s,sizeof(s),"%u",get<uint32_t>(b));break;
    case Kind::I64:std::snprintf(s,sizeof(s),"%lld",(long long)get<int64_t>(b));break;
    case Kind::U64:std::snprintf(s,sizeof(s),"%llu",(unsigned long long)get<uint64_t>(b));break;
    case Kind::F32:std::snprintf(s,sizeof(s),"%.9g",double(get<float>(b)));break;
    case Kind::F64:std::snprintf(s,sizeof(s),"%.17g",get<double>(b));break;
    default:return "";
    }return s;
}
inline bool contains(uint64_t lo,uint64_t hi,uint64_t p,size_t n){return lo<=p && p<hi && n<=hi-p;}
inline uint64_t aligned(uint64_t n,size_t step) { if(step==0)return n; auto r=n%step; return r? n+(step-r):n; }
inline bool integerKind(Kind k){return k>=Kind::I8 && k<=Kind::U64;}
enum class ReadMode { Compatible, Copy };
struct ReadCounters {uint64_t mapped=0,copied=0,mapFailed=0,copyFailed=0,nanoCopied=0;};
// The two backends are intentionally independent. Never treat a failed read as zero.
template<class Map,class Copy> bool readWithFallback(ReadMode mode,bool nano,ReadCounters& c,Map map,Copy copy){
    if(mode==ReadMode::Compatible && !nano){
        if(map()){c.mapped++;return true;}
        c.mapFailed++;
    }
    if(copy()){c.copied++;if(mode==ReadMode::Compatible&&nano)c.nanoCopied++;return true;}
    c.copyFailed++;return false;
}

// Scan integer values at every byte offset (including packed/unaligned fields).
// Floating-point behavior remains naturally aligned. Return false if collection stops.
template<class Emit> bool scanChunk(const uint8_t* b,size_t n,uint64_t address,const Value& v,double tolerance,Emit emit) {
    const size_t len=size(v.type);if(!len||n<len)return true;
    if(integerKind(v.type)){
        const uint8_t *p=b,*last=b+n-len;
        while(p<=last){
            const auto *m=static_cast<const uint8_t*>(std::memchr(p,v.data[0],size_t(last-p)+1));
            if(!m)break;
            if(std::memcmp(m,v.data,len)==0 && !emit(address+uint64_t(m-b)))return false;
            p=m+1;
        }
    }else{
        for(size_t i=size_t(aligned(address,len)-address);i+len<=n;i+=len)
            if(matches(b+i,v,tolerance)&&!emit(address+i))return false;
    }
    return true;
}
// The next chunk overlaps by width-1 bytes for integers, so no address
// crossing a bulk-read boundary is missed or processed twice.
template<class Read> void refineAddresses(std::vector<uint64_t>& addresses,const Value& value,uint64_t start,uint64_t end,double tolerance,Read read){
    const size_t len=size(value.type);size_t kept=0;if(!len)return;
    for(uint64_t address:addresses){
        if(!contains(start,end,address,len))continue;
        uint8_t b[8]{};
        if(read(address,b,len)&&matches(b,value,tolerance))addresses[kept++]=address;
    }
    addresses.resize(kept);
}
inline uint64_t nextChunk(uint64_t p,size_t n,Kind k){
    size_t len=size(k);if(!len||n<len)return p;
    return p+(integerKind(k)?n-len+1:(n/len)*len);
}

}
