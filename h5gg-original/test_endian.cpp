#include "LCEndian.h"
#include <cassert>
#include <cstdio>
#include <limits>
template<class T> void check(T x,T y) {
    T bounds[]={x,x};
    unsigned char data[sizeof(T)*3]{};
    // Native decoy, followed by actual guest bytes and a different BE value.
    memcpy(data,&x,sizeof(T));memcpy(data+sizeof(T),&x,sizeof(T));LCReverseBytes(data+sizeof(T),sizeof(T));
    memcpy(data+2*sizeof(T),&y,sizeof(T));LCReverseBytes(data+2*sizeof(T),sizeof(T));
    assert(LCDecodeBE<T>(data+sizeof(T))==x);
    assert(LCDecodeBE<T>(data+2*sizeof(T))==y);
    assert(LCScanBE<T>(data,sizeof(data),(unsigned char*)bounds)==data+sizeof(T));
    assert(!LCScanBE<T>(data,sizeof(T)-1,(unsigned char*)bounds));
    bounds[0]=y;bounds[1]=y;
    assert(LCScanBE<T>(data,sizeof(data),(unsigned char*)bounds)==data+2*sizeof(T));
}
int main(){
    check<int16_t>(-325,208);check<uint16_t>(513,1423);
    check<int32_t>(100,-91234);check<uint32_t>(0xFF107F20u,701u);
    check<int64_t>(-123456789001LL,912345678912LL);check<uint64_t>(0xF012345678901234ULL,0x192837465ULL);
    check<float>(100.125f,90.25f);check<double>(100.1234,0.625);
    const unsigned char exact[]={0x00,0x00,0x00,0x64,0x42,0xc8,0,0};
    assert(LCDecodeBE<int32_t>(exact)==100);
    assert(LCDecodeBE<float>(exact+4)==100.0f);
    float bounds[]={100.01f,100.01f};
    assert(!LCScanBE<float>(exact+4,4,(unsigned char*)bounds));
    assert(LCScanBE<float>(exact+4,4,(unsigned char*)bounds,0.02f)==exact+4);
    puts("PASS: BE I/U16, I/U32, I/U64, F32/F64; native decoys, range/tolerance and short buffer");
}
