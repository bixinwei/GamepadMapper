#pragma once
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <type_traits>

// All supported iPhoneOS/macOS build targets are little endian. Byte reverse
// through memcpy so float bit patterns, signed values and unaligned reads are
// handled without aliasing or alignment undefined behavior.
static inline void LCReverseBytes(void* ptr,size_t len) {
    uint8_t* bytes=(uint8_t*)ptr;
    for(size_t i=0;i<len/2;i++) {
        uint8_t tmp=bytes[i];bytes[i]=bytes[len-1-i];bytes[len-1-i]=tmp;
    }
}
template<class T> static inline T LCDecodeBE(const void* bytes) {
    T value; memcpy(&value,bytes,sizeof(T));LCReverseBytes(&value,sizeof(T));return value;
}
template<class T> static inline const uint8_t* LCScanBE(const uint8_t* ptr,size_t size,const uint8_t* bounds,float tolerance=0.0f) {
    if(size<sizeof(T)) return nullptr;
    T lo,hi;
    memcpy(&lo,bounds,sizeof(T));memcpy(&hi,bounds+sizeof(T),sizeof(T));
    if(std::is_floating_point<T>::value) {lo-=tolerance;hi+=tolerance;}
    for(size_t off=0;off<=size-sizeof(T);off+=sizeof(T)) {
        T v=LCDecodeBE<T>(ptr+off);
        if(v>=lo && v<=hi) return ptr+off;
    }
    return nullptr;
}
