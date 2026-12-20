#import <Foundation/Foundation.h>
#include "MemScan.h"
#include "LCSelfTest.h"
int main() {
    @autoreleasepool {
        NSString* report=LCOriginalSelfTest();
        puts(report.UTF8String);
        return [report hasPrefix:@"PASS"]?0:1;
    }
}
