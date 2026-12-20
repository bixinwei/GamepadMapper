#include "../src/ScanCore.hpp"
#include <cassert>
#include <iostream>
#include <vector>
using namespace lcscan;
int main(){
 Value v; assert(parse("123",Kind::I32,v));int32_t x=123;assert(matches(&x,v));x=124;assert(!matches(&x,v));
 assert(!parse("999",Kind::U8,v));assert(!parse("-1",Kind::U32,v));assert(!parse("abc",Kind::I32,v));
 assert(parse("1.25",Kind::F32,v));float f=1.251f;assert(!matches(&f,v));assert(matches(&f,v,.002));
 assert(contains(0x100,0x200,0x1fc,4));assert(!contains(0x100,0x200,0x1fc,8));assert(!contains(0x100,0x200,0x200,1));
 assert(aligned(0x101,4)==0x104);assert(aligned(0x104,4)==0x104);
 assert(parse("9223372036854775807",Kind::I64,v));assert(format(v.data,Kind::I64)=="9223372036854775807");
 // A moved value must disappear from refinement but appear in a fresh scan.
 int32_t before[]={17,42,17}, after[]={17,99,42};assert(parse("42",Kind::I32,v));assert(matches(&before[1],v));
 assert(!matches(&after[1],v));assert(matches(&after[2],v));
 // Integer search at non-aligned offsets and across scan chunk boundaries.
 auto scan=[&](const std::vector<uint8_t>& bytes,const Value& query,size_t chunk){
   std::vector<uint64_t> addresses;size_t p=0, width=size(query.type);
   while(p+width<=bytes.size()){
      size_t n=std::min(chunk,bytes.size()-p);
      assert(scanChunk(bytes.data()+p,n,p,query,0,[&](uint64_t a){addresses.push_back(a);return true;}));
      size_t next=nextChunk(p,n,query.type);assert(next>p);p=next;
   }return addresses;
 };
 std::vector<uint8_t> bytes(90,0);
 Value oldValue,newValue;assert(parse("100",Kind::I32,oldValue));assert(parse("125",Kind::I32,newValue));
 for(size_t offset:{size_t(3),size_t(11),size_t(26),size_t(80)})std::memcpy(bytes.data()+offset,oldValue.data,4);
 auto candidates=scan(bytes,oldValue,13);
 assert((candidates==std::vector<uint64_t>{3,11,26,80}));
 // Refresh must not discard any addresses, even if displayed values have changed.
 std::memcpy(bytes.data()+26,newValue.data,4);
 auto displayed=get<int32_t>(bytes.data()+26);assert(displayed==125 && candidates.size()==4);
 refineAddresses(candidates,newValue,0,bytes.size(),0,[&](uint64_t a,void*b,size_t n){std::memcpy(b,bytes.data()+a,n);return true;});
 assert((candidates==std::vector<uint64_t>{26}));
 // A candidate beyond the old 100k cap must still be found and retained.
 std::vector<uint8_t> many((100005)*8,0);
 for(size_t off=1;off<many.size()-4;off+=8)std::memcpy(many.data()+off,oldValue.data,4);
 candidates=scan(many,oldValue,65536);assert(candidates.size()==100005);
 const auto last=candidates.back();std::memcpy(many.data()+last,newValue.data,4);
 refineAddresses(candidates,newValue,0,many.size(),0,[&](uint64_t a,void*b,size_t n){std::memcpy(b,many.data()+a,n);return true;});
 assert(candidates.size()==1&&candidates[0]==last);
 // Compare byte-wise search to exhaustive matching for each integer width.
 for(Kind k:{Kind::I8,Kind::U8,Kind::I16,Kind::U16,Kind::I32,Kind::U32,Kind::I64,Kind::U64}){
     assert(parse("100",k,v));std::vector<uint8_t> test(511,0);
     for(size_t off=5;off+size(k)<=test.size();off+=23)std::memcpy(test.data()+off,v.data,size(k));
     auto actual=scan(test,v,17);std::vector<uint64_t> reference;
     for(size_t off=0;off+size(k)<=test.size();off++)if(matches(test.data()+off,v))reference.push_back(off);
     assert(actual==reference);
 }
 // Zero-value matches may overlap; never drop them at chunk boundaries.
 assert(parse("0",Kind::I32,v));std::vector<uint8_t> zeros(31,0);assert(scan(zeros,v,9).size()==28);
 // A failed candidate read must not produce a fake matching zero.
 std::vector<uint64_t> missing{0,4};
 refineAddresses(missing,v,0,8,0,[&](uint64_t a,void*b,size_t n){ if(a==4)return false;std::memset(b,0,n);return true;});
 assert((missing==std::vector<uint64_t>{0}));
 // Existing float alignment and exact behavior remain unchanged.
 assert(parse("1.25",Kind::F32,v));std::vector<uint8_t> floats(32,0);std::memcpy(floats.data()+8,v.data,4);
 candidates=scan(floats,v,12);assert((candidates==std::vector<uint64_t>{8}));
 // Verify real backend selection logic with independent test doubles.
 ReadCounters counters;int mapCalls=0,copyCalls=0;
 auto mapOK=[&]{mapCalls++;return true;};auto mapFail=[&]{mapCalls++;return false;};
 auto copyOK=[&]{copyCalls++;return true;};auto copyFail=[&]{copyCalls++;return false;};
 assert(readWithFallback(ReadMode::Compatible,false,counters,mapOK,copyFail));
 assert(mapCalls==1&&copyCalls==0&&counters.mapped==1);
 assert(readWithFallback(ReadMode::Compatible,false,counters,mapFail,copyOK));
 assert(mapCalls==2&&copyCalls==1&&counters.mapFailed==1&&counters.copied==1);
 assert(!readWithFallback(ReadMode::Compatible,false,counters,mapFail,copyFail));
 assert(counters.mapFailed==2&&counters.copyFailed==1);
 assert(readWithFallback(ReadMode::Copy,false,counters,mapFail,copyOK));
 assert(mapCalls==3&&counters.copied==2);
 assert(readWithFallback(ReadMode::Compatible,true,counters,mapFail,copyOK));
 assert(mapCalls==3&&counters.nanoCopied==1&&counters.copied==3);
 std::cout<<"PASS: 100->refresh->125 exact integer refinement; 100k+ candidates; unaligned/chunk-boundary integer matches; all integer widths; read failures and existing floats; compatibility remap/copy fallback and NANO path\n";
}
