#include "../src/ScanCore.hpp"
#include <cassert>
#include <iostream>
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
 std::cout<<"PASS: type parsing, float tolerance, range clipping, stale/moved result check\n";
}
