#import "GMProfile.h"
#import "GMCore.h"

NSArray<NSString *> *GMKeys(void) {
    static NSArray *keys; static dispatch_once_t once;
    dispatch_once(&once, ^{ keys=@[@"A",@"B",@"X",@"Y",@"LB",@"RB",@"LT",@"RT",@"↑",@"↓",@"←",@"→",@"L3",@"R3",@"Menu",@"View",@"LS",@"RS"]; });
    return keys;
}
NSArray<NSString *> *GMFaceKeys(void) { static NSArray *a; static dispatch_once_t once; dispatch_once(&once, ^{ a=@[@"A",@"B",@"X",@"Y"]; }); return a; }
const NSUInteger GMMaxFacePoints=8;
NSString *GMOwnerForMarker(NSString *key) {
    if (![key isKindOfClass:NSString.class]) return nil;
    if ([GMKeys() containsObject:key]) return key;
    for (NSString *face in GMFaceKeys()) for (NSUInteger n=2;n<=GMMaxFacePoints;n++)
        if ([key isEqualToString:[NSString stringWithFormat:@"%@%lu",face,(unsigned long)n]]) return face;
    return nil;
}
BOOL GMStickKey(NSString *key) { return [key isEqualToString:@"LS"] || [key isEqualToString:@"RS"]; }
NSString *GMDefaultMode(NSString *key) { return ([key isEqualToString:@"LT"] || [key isEqualToString:@"RT"] || GMStickKey(key))?@"hold":@"tap"; }
NSMutableDictionary *GMDefaults(void) {
    NSArray *keys=GMKeys();
    double xy[][2]={{.82,.68},{.91,.79},{.71,.79},{.82,.89},{.10,.13},{.90,.13},{.11,.28},{.89,.28},{.25,.50},{.25,.74},{.15,.62},{.35,.62},{.16,.86},{.70,.60},{.5,.12},{.40,.12},{.21,.75},{.73,.45}};
    NSMutableDictionary *map=[NSMutableDictionary new];
    for (NSUInteger i=0;i<keys.count;i++) map[keys[i]]=[@{@"x":@(xy[i][0]),@"y":@(xy[i][1]),@"on":@([keys[i] isEqualToString:@"A"]),@"mode":GMDefaultMode(keys[i])} mutableCopy];
    return [@{@"bindings":map,@"enabled":@NO,@"deadzone":@.12,@"sensitivity":@1.0,@"radius":@.115,
        @"rightDeadzone":@.12,@"rightSensitivity":@1.0,@"rightRadius":@.115,
        @"leftPower":@1.0,@"rightPower":@1.6,@"rightVertical":@1.0,@"outer":@.95,@"rightOuter":@.95,
        @"smoothing":@8.0,@"rightSmoothing":@10.0,@"leftMin":@.08,@"rightMin":@0,
        @"leftWarm":@YES,@"rightWarm":@YES,@"rightLong":@NO,@"rightPaced":@NO,
        @"leftInvertX":@NO,@"leftInvertY":@NO,@"rightInvertX":@NO,@"rightInvertY":@NO,
        @"leftCenterX":@0,@"leftCenterY":@0,@"rightCenterX":@0,@"rightCenterY":@0,@"calibrationDevice":@"",
        @"swipeRight":@YES,@"touchFixSide":@"off",@"bubbleX":@.95,@"bubbleY":@.08} mutableCopy];
}
NSMutableDictionary *GMParseProfile(id raw) {
    NSMutableDictionary *p=GMDefaults(); if (![raw isKindOfClass:NSDictionary.class]) return p;
    NSDictionary *r=raw;
    for (NSString *k in @[@"enabled",@"swipeRight",@"leftWarm",@"rightWarm",@"rightLong",@"rightPaced",@"leftInvertX",@"leftInvertY",@"rightInvertX",@"rightInvertY"]) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@([r[k] boolValue]);
    if ([r[@"touchFixSide"] isKindOfClass:NSString.class] && [@[@"off",@"left",@"right",@"unknown"] containsObject:r[@"touchFixSide"]]) p[@"touchFixSide"]=r[@"touchFixSide"];
    if ([r[@"deadzone"] isKindOfClass:NSNumber.class]) p[@"deadzone"]=@(gm_clamp([r[@"deadzone"] doubleValue],.03,.5));
    if ([r[@"sensitivity"] isKindOfClass:NSNumber.class]) p[@"sensitivity"]=@(gm_clamp([r[@"sensitivity"] doubleValue],.3,2.5));
    if ([r[@"radius"] isKindOfClass:NSNumber.class]) p[@"radius"]=@(gm_clamp([r[@"radius"] doubleValue],.04,.25));
    // Preserve explicit ranges in older profiles and imported game-specific mappings.
    if ([r[@"cameraRange"] isKindOfClass:NSNumber.class]) p[@"cameraRange"]=@(gm_clamp([r[@"cameraRange"] doubleValue],.04,.90));
    // Migrate legacy shared settings without changing the user's existing sensitivities.
    p[@"rightDeadzone"]=p[@"deadzone"]; p[@"rightSensitivity"]=p[@"sensitivity"]; p[@"rightRadius"]=p[@"radius"];
    NSDictionary *ranges=@{@"rightDeadzone":@[@.03,@.5],@"rightSensitivity":@[@.3,@2.5],@"rightRadius":@[@.04,@.25],@"leftPower":@[@.5,@3],@"rightPower":@[@.5,@3],@"rightVertical":@[@.4,@2],@"outer":@[@.8,@1],@"smoothing":@[@0,@45],@"leftMin":@[@0,@.5],@"rightMin":@[@0,@.5],@"leftCenterX":@[@-.25,@.25],@"leftCenterY":@[@-.25,@.25],@"rightCenterX":@[@-.25,@.25],@"rightCenterY":@[@-.25,@.25]};
    for (NSString *k in ranges) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@(gm_clamp([r[k] doubleValue],[ranges[k][0] doubleValue],[ranges[k][1] doubleValue]));
    p[@"rightOuter"]=[r[@"rightOuter"] isKindOfClass:NSNumber.class]?@(gm_clamp([r[@"rightOuter"] doubleValue],.8,1)):p[@"outer"];
    p[@"rightSmoothing"]=[r[@"rightSmoothing"] isKindOfClass:NSNumber.class]?@(gm_clamp([r[@"rightSmoothing"] doubleValue],0,45)):p[@"smoothing"];
    if ([r[@"calibrationDevice"] isKindOfClass:NSString.class] && [r[@"calibrationDevice"] length]<=200) p[@"calibrationDevice"]=r[@"calibrationDevice"];
    for (NSString *k in @[@"bubbleX",@"bubbleY"]) if ([r[k] isKindOfClass:NSNumber.class]) p[k]=@(gm_clamp([r[k] doubleValue],0,1));
    id b=r[@"bindings"];
    if ([b isKindOfClass:NSDictionary.class]) for (id rawKey in b) {
        NSString *owner=GMOwnerForMarker(rawKey); if (!owner) continue;
        NSString *k=rawKey; id entry=b[k]; if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *dst=p[@"bindings"][k];
        if (!dst) { dst=[@{@"x":@.5,@"y":@.6,@"on":@YES,@"mode":@"tap"} mutableCopy]; p[@"bindings"][k]=dst; }
        for (NSString *axis in @[@"x",@"y"]) if ([entry[axis] isKindOfClass:NSNumber.class]) dst[axis]=@(gm_clamp([entry[axis] doubleValue],.02,.98));
        if ([entry[@"on"] isKindOfClass:NSNumber.class]) dst[@"on"]=@([entry[@"on"] boolValue]);
        if (!GMStickKey(owner) && [entry[@"mode"] isKindOfClass:NSString.class] && [@[@"tap",@"fast",@"hold"] containsObject:entry[@"mode"]]) dst[@"mode"]=entry[@"mode"];
    }
    return p;
}

