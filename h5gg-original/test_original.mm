#import <Foundation/Foundation.h>
#include "MemScan.h"
#ifdef H5GG_LC_DIAGNOSTICS
#include "LCFreeze.h"
#endif
#include "LCSelfTest.h"
int main() {
    @autoreleasepool {
        NSString* report=LCOriginalSelfTest();
        puts(report.UTF8String);
        return [report hasPrefix:@"PASS"]?0:1;
    }
}
