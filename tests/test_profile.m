#import <Foundation/Foundation.h>
#import "../src/GMProfile.h"
#include <assert.h>
#include <stdio.h>
#include <math.h>
static BOOL sameJSON(id a,id b) {
    if([a isKindOfClass:NSNumber.class]&&[b isKindOfClass:NSNumber.class]) return fabs([a doubleValue]-[b doubleValue])<1e-12;
    if([a isKindOfClass:NSDictionary.class]&&[b isKindOfClass:NSDictionary.class]) {
        if([a count]!=[b count]) return NO;
        for(id key in a) if(!sameJSON(a[key],b[key])) { NSLog(@"roundtrip mismatch %@: %@ vs %@",key,a[key],b[key]); return NO; }
        return YES;
    }
    return [a isEqual:b];
}
int main(void) {
    @autoreleasepool {
        NSDictionary *legacy=@{@"enabled":@YES,@"deadzone":@.18,@"sensitivity":@1.3,@"radius":@.13,
            @"outer":@.91,@"smoothing":@14,@"cameraRange":@.3,@"fireKey":@"RT",@"recoilOn":@YES,@"recoilStrength":@.25,
            @"bindings":@{@"LS":@{@"x":@.22,@"y":@.72,@"on":@YES},@"RS":@{@"x":@.78,@"y":@.42,@"on":@YES},
                @"A2":@{@"x":@.84,@"y":@.72,@"mode":@"hold",@"on":@YES},
                @"X8":@{@"x":@.37,@"y":@.52,@"mode":@"fast",@"on":@YES},@"bad":@{@"x":@.2}}};
        NSMutableDictionary *p=GMParseProfile(legacy);
        assert([p[@"enabled"] boolValue]&&[p[@"bindings"][@"LS"][@"on"] boolValue]);
        assert([p[@"rightRadius"] isEqual:@.13]&&[p[@"rightSensitivity"] isEqual:@1.3]);
        assert([p[@"rightOuter"] isEqual:@.91]&&[p[@"rightSmoothing"] isEqual:@14]);
        assert([p[@"cameraRange"] isEqual:@.3]&&!GMDefaults()[@"cameraRange"]);
        assert([p[@"bindings"][@"A2"][@"mode"] isEqual:@"hold"]&&[p[@"bindings"][@"X8"][@"mode"] isEqual:@"fast"]);
        assert(!p[@"bindings"][@"bad"]&&!p[@"recoilOn"]&&!p[@"fireKey"]&&!p[@"recoilStrength"]);
        assert([p[@"leftWarm"] boolValue]&&![p[@"rightLong"] boolValue]);
        assert(!GMParseProfile(@{@"rightPaced":@YES,@"rightLong":@YES})[@"rightPaced"]);
        p[@"rightInvertY"]=@YES;p[@"rightOuter"]=@.88;
        p[@"leftCenterX"]=@.07;p[@"calibrationDevice"]=@"Xbox";p[@"leftMin"]=@.12;
        NSData *json=[NSJSONSerialization dataWithJSONObject:p options:0 error:nil];
        NSDictionary *round=GMParseProfile([NSJSONSerialization JSONObjectWithData:json options:0 error:nil]);
        assert(sameJSON(round,p));
        NSDictionary *bad=GMParseProfile(@{@"rightRadius":@99,@"leftCenterX":@-99,@"rightSmoothing":@-99,
            @"rightLong":@"yes",@"calibrationDevice":@42,@"bindings":@{@"A2":@[],@"A9":@{@"on":@YES},@"LS":@{@"x":@100,@"y":@-100,@"mode":@"fast"}}});
        assert([bad[@"rightRadius"] doubleValue]==.25&&[bad[@"leftCenterX"] doubleValue]==-.25);
        assert(![bad[@"rightLong"] boolValue]&&[bad[@"calibrationDevice"] isEqual:@""]);
        assert(!bad[@"bindings"][@"A2"]&&!bad[@"bindings"][@"A9"]);
        assert([bad[@"bindings"][@"LS"][@"mode"] isEqual:@"hold"]);
        assert([bad[@"bindings"][@"LS"][@"x"] doubleValue]==.98&&[bad[@"bindings"][@"LS"][@"y"] doubleValue]==.02);
        puts("PASS: 1.0 profile migration, recoil removal, ABXY multi-point and long/fast press preservation, 1.1 JSON roundtrip, malicious/invalid imported fields clamped");
    }
}
