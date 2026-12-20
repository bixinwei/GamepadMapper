#pragma once
#include "LCPointer.h"
#include <dispatch/dispatch.h>
#include <atomic>

// Native persistence and worker for per-game, explicitly trained data items.
static NSString* LCString(const std::string& s){return [NSString stringWithUTF8String:s.c_str()]?:@"";}
static BOOL LCIsString(id v){return [v isKindOfClass:NSString.class];}
static BOOL LCIsNumber(id v){return [v isKindOfClass:NSNumber.class];}
static BOOL LCValidType(int t){return t>0 && t<JJ_Search_Type_Max;}
static NSString* LCAddressString(uint64_t addr){return [NSString stringWithFormat:@"0x%llX",(unsigned long long)addr];}
static NSArray* LCEncodeChains(const std::vector<LCChain>& chains) {
    NSMutableArray* array=[NSMutableArray new];
    for(const auto& c:chains) {
        NSMutableArray* offs=[NSMutableArray new];for(auto off:c.offsets)[offs addObject:@(off)];
        [array addObject:@{@"uuid":LCString(c.uuid),@"module":LCString(c.name),@"root":@(c.root),@"offsets":offs}];
    }
    return array;
}
static std::vector<LCChain> LCDecodeChains(id raw) {
    std::vector<LCChain> result;
    if(![raw isKindOfClass:NSArray.class])return result;
    for(id row in (NSArray*)raw) {
        if(result.size()>=LCMaxChains)break;
        if(![row isKindOfClass:NSDictionary.class] || !LCIsString(row[@"uuid"]) ||
           [row[@"uuid"] length]!=32 || !LCIsString(row[@"module"]) || !LCIsNumber(row[@"root"]) ||
           ![row[@"offsets"] isKindOfClass:NSArray.class] || [row[@"offsets"] count]>LCMaxDepth)continue;
        LCChain c{[row[@"uuid"] UTF8String],[row[@"module"] UTF8String],[row[@"root"] unsignedLongLongValue],{}};
        if(c.root>UINT64_C(0x800000000000))continue;
        bool valid=true;for(id off in row[@"offsets"]) {
            if(!LCIsNumber(off) || [off unsignedLongLongValue]>LCMaxOffset){valid=false;break;}
            c.offsets.push_back([off unsignedLongLongValue]);
        }
        if(valid)result.push_back(std::move(c));
    }
    return result;
}
static NSData* LCDecodeTarget(NSDictionary* row,int t) {
    if(!LCValidType(t) || !LCIsString(row[@"bytes"]))return nil;
    NSData* data=[[NSData alloc] initWithBase64EncodedString:row[@"bytes"] options:0];
    return data.length==(NSUInteger)JJ_Search_Type_Len[t]?data:nil;
}
@interface LCTracker : NSObject {
    std::vector<LCModuleSpan> _cachedModules;
    double _moduleTime;
    uint32_t _imageCount;
    JJMemoryEngine* _writer;
    std::atomic<bool> _foreground;
}
@property(nonatomic,strong) dispatch_queue_t stateQueue;
@property(nonatomic,strong) dispatch_queue_t scanQueue;
@property(nonatomic,strong) dispatch_source_t timer;
@property(nonatomic,strong) NSMutableArray<NSMutableDictionary*>* items;
@property(nonatomic,copy) NSString* path;
@property(nonatomic,copy) NSString* bundle;
@property(nonatomic) BOOL busy;
-(NSString*)learn:(uint64_t)addr type:(int)t target:(NSData*)target display:(NSString*)display name:(NSString*)name;
-(NSArray*)snapshot;
-(int)typeOf:(NSString*)ident;
-(NSString*)verify:(NSString*)ident observed:(NSData*)observed;
-(NSString*)edit:(NSString*)ident target:(NSData*)target display:(NSString*)display;
-(NSString*)command:(NSString*)ident action:(NSString*)action;
-(NSMutableDictionary*)find:(NSString*)ident;
-(BOOL)save;
-(const std::vector<LCModuleSpan>&)modules;
-(BOOL)apply:(NSMutableDictionary*)row at:(uint64_t)addr;
-(void)tick;
@end

@implementation LCTracker
-(instancetype)init {
    if(!(self=[super init]))return nil;
    _writer=new JJMemoryEngine(mach_task_self());
    _foreground.store(UIApplication.sharedApplication.applicationState!=UIApplicationStateBackground);
    self.stateQueue=dispatch_queue_create("org.h5gg.tracker.state",DISPATCH_QUEUE_SERIAL);
    self.scanQueue=dispatch_queue_create("org.h5gg.tracker.scan",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    self.items=[NSMutableArray new];
    self.bundle=NSBundle.mainBundle.bundleIdentifier?:@"";
    if(self.bundle.length) {
        NSString* safe=[[self.bundle componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"].invertedSet] componentsJoinedByString:@"_"];
        NSString* dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        self.path=[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"H5GG-Tracked-%@.json",safe]];
        NSData* data=[NSData dataWithContentsOfFile:self.path];
        if(data.length && data.length<=512*1024) {
            id root=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if([root isKindOfClass:NSDictionary.class] && [root[@"bundle"] isEqual:self.bundle] && [root[@"items"] isKindOfClass:NSArray.class]) {
                for(id raw in root[@"items"]) {
                    if(self.items.count>=8)break;
                    if(![raw isKindOfClass:NSDictionary.class] || !LCIsString(raw[@"id"]) || !LCIsString(raw[@"name"]) ||
                       !LCIsString(raw[@"target"]) || !LCIsNumber(raw[@"type"]))continue;
                    int t=[raw[@"type"] intValue];NSData* bytes=LCDecodeTarget(raw,t);if(!bytes)continue;
                    auto chains=LCDecodeChains(raw[@"chains"]);if(chains.empty())continue;
                    BOOL verified=LCIsNumber(raw[@"verified"]) && [raw[@"verified"] boolValue];
                    BOOL enabled=verified && LCIsNumber(raw[@"enabled"]) && [raw[@"enabled"] boolValue];
                    if([self find:raw[@"id"]])continue;
                    [self.items addObject:[@{@"id":raw[@"id"],@"name":raw[@"name"],@"target":raw[@"target"],
                        @"bytes":raw[@"bytes"],@"type":@(t),@"verified":@(verified),@"enabled":@(enabled),
                        @"keep":@(!LCIsNumber(raw[@"keep"]) || [raw[@"keep"] boolValue]),
                        @"first":LCIsNumber(raw[@"first"])?raw[@"first"]:@0,@"chains":LCEncodeChains(chains),
                        @"status":enabled?@"waiting":(verified?@"paused":@"learn"),@"applied":@0} mutableCopy]];
                }
            }
        }
    }
    __weak LCTracker* weakSelf=self;
    NSNotificationCenter* nc=NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification* n){
        LCTracker* strong=weakSelf;if(!strong)return;
        strong->_foreground.store(false);
        dispatch_async(strong.stateQueue,^{for(NSMutableDictionary* row in strong.items){[row removeObjectForKey:@"stable"];[row removeObjectForKey:@"streak"];[row removeObjectForKey:@"lastApplied"];}});
    }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification* n){
        LCTracker* strong=weakSelf;if(strong)strong->_foreground.store(true);
    }];
    self.timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,self.stateQueue);
    dispatch_source_set_timer(self.timer,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),100*NSEC_PER_MSEC,10*NSEC_PER_MSEC);
    dispatch_source_set_event_handler(self.timer,^{@autoreleasepool{LCTracker* strong=weakSelf;if(strong)[strong tick];}});
    dispatch_resume(self.timer);
    return self;
}
-(NSMutableDictionary*)find:(NSString*)ident {
    for(NSMutableDictionary* row in self.items)if([row[@"id"] isEqual:ident])return row;
    return nil;
}
-(BOOL)save {
    if(!self.path.length)return NO;
    NSMutableArray* array=[NSMutableArray new];
    for(NSDictionary* row in self.items) {
        if(![row[@"chains"] count])continue;
        NSMutableDictionary* saved=[NSMutableDictionary new];
        for(NSString* key in @[@"id",@"name",@"type",@"target",@"bytes",@"chains",@"verified",@"enabled",@"keep",@"first"])
            if(row[key])saved[key]=row[key];
        [array addObject:saved];
    }
    NSData* data=[NSJSONSerialization dataWithJSONObject:@{@"bundle":self.bundle,@"items":array,@"schema":@1} options:0 error:nil];
    return data && [data writeToFile:self.path options:NSDataWritingAtomic error:nil];
}
-(const std::vector<LCModuleSpan>&)modules {
    double now=NSProcessInfo.processInfo.systemUptime;uint32_t count=_dyld_image_count();
    if(_cachedModules.empty() || count!=_imageCount || now-_moduleTime>=1.0) {
        _cachedModules=LCModules();_imageCount=count;_moduleTime=now;
    }
    return _cachedModules;
}
-(BOOL)apply:(NSMutableDictionary*)row at:(uint64_t)addr {
    int t=[row[@"type"] intValue];NSData* bytes=LCDecodeTarget(row,t);if(!bytes)return NO;
    if(!_foreground.load() || !LCWritable(addr,bytes.length))return NO;
    alignas(8) uint8_t live[8]={0},desired[8]={0};memcpy(desired,bytes.bytes,bytes.length);
    if(!LCRead(addr,live,bytes.length))return NO;
    if(memcmp(live,desired,bytes.length)==0)return YES;
    // Revalidate the current pointer chain immediately before writing. Never
    // hold an old raw address while a level replaces its object.
    if(!_foreground.load() || !_writer->JJWriteMemory((void*)addr,desired,t))return NO;
    row[@"applied"]=@([row[@"applied"] unsignedLongLongValue]+1);
    return YES;
}
-(void)tick {
    if(!_foreground.load())return;
    BOOL any=NO;for(NSDictionary* row in self.items)if([row[@"verified"] boolValue] && [row[@"enabled"] boolValue]){any=YES;break;}
    if(!any)return;
    const auto& mods=[self modules];
    for(NSMutableDictionary* row in self.items) {
        if(![row[@"verified"] boolValue] || ![row[@"enabled"] boolValue])continue;
        int t=[row[@"type"] intValue];if(!LCValidType(t))continue;
        auto chains=LCDecodeChains(row[@"chains"]);
        LCConsensus consensus=LCResolveConsensus(chains,mods,JJ_Search_Type_Len[t]);
        uint64_t unique=consensus.address;
        if(!unique) {
            row[@"status"]=consensus.conflict?@"ambiguous":@"waiting";
            [row removeObjectForKey:@"stable"];[row removeObjectForKey:@"streak"];
            // After a genuine transition, a reused address can be applied again.
            [row removeObjectForKey:@"lastApplied"];
            continue;
        }
        row[@"address"]=LCAddressString(unique);
        NSUInteger streak=[row[@"stable"] unsignedLongLongValue]==unique?[row[@"streak"] unsignedIntegerValue]+1:1;
        row[@"stable"]=@(unique);row[@"streak"]=@(std::min<NSUInteger>(streak,3));
        if(streak<3){row[@"status"]=@"stabilizing";continue;}
        if(![row[@"keep"] boolValue] && [row[@"lastApplied"] unsignedLongLongValue]==unique){row[@"status"]=@"applied";continue;}
        // Re-resolve all paths after the debounce; if the object has shifted,
        // wait for another stable observation rather than writing a stale pointer.
        if(LCResolveConsensus(chains,mods,JJ_Search_Type_Len[t]).address!=unique) {
            row[@"status"]=@"waiting";[row removeObjectForKey:@"stable"];continue;
        }
        if([self apply:row at:unique]){row[@"status"]=@"applied";row[@"lastApplied"]=@(unique);}
        else row[@"status"]=@"write_failed";
    }
}
-(NSString*)learn:(uint64_t)addr type:(int)t target:(NSData*)target display:(NSString*)display name:(NSString*)name {
    if(!self.path.length || !LCValidType(t) || target.length!=(NSUInteger)JJ_Search_Type_Len[t] || !LCWritable(addr,target.length))return @"invalid";
    __block NSString* result=@"ok";
    dispatch_sync(self.stateQueue,^{
        if(!self->_foreground.load()){result=@"inactive";return;}
        if(self.busy){result=@"busy";return;}
        if(self.items.count>=8){result=@"limit";return;}
        NSString* ident=NSUUID.UUID.UUIDString;
        NSString* title=[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if(!title.length)title=@"Saved value";
        if(title.length>48)title=[title substringToIndex:48];
        NSMutableDictionary* row=[@{@"id":ident,@"name":title,@"type":@(t),@"target":display?:@"",
            @"bytes":[target base64EncodedStringWithOptions:0],@"first":@(addr),@"verified":@NO,@"enabled":@NO,
            @"keep":@YES,@"status":@"scanning",@"chains":@[],@"applied":@0} mutableCopy];
        if(![self apply:row at:addr]){result=@"write_failed";return;}
        self.busy=YES;[self.items addObject:row];
        dispatch_async(self.scanQueue,^{
            @autoreleasepool {
                LCScanResult scan;
                try {scan=LCFindChains(addr,JJ_Search_Type_Len[t],LCModules(),LCWritableSpans());}
                catch(const std::bad_alloc&){scan.limited=true;}
                NSArray* encoded=LCEncodeChains(scan.chains);
                BOOL direct=!scan.chains.empty() && scan.chains.front().offsets.empty();
                BOOL limited=scan.limited;
                dispatch_async(self.stateQueue,^{
                    self.busy=NO;
                    NSMutableDictionary* current=[self find:ident];if(!current)return;
                    current[@"chains"]=encoded;
                    current[@"status"]=encoded.count?(direct?@"waiting":@"learn"):(limited?@"no_paths_limit":@"no_paths");
                    if(direct){current[@"verified"]=@YES;current[@"enabled"]=@YES;current[@"first"]=@0;}
                    if(encoded.count && ![self save]){current[@"enabled"]=@NO;current[@"status"]=@"storage";}
                });
            }
        });
    });
    return result;
}
-(NSArray*)snapshot {
    __block NSArray* result;
    dispatch_sync(self.stateQueue,^{
        NSMutableArray* array=[NSMutableArray new];
        for(NSDictionary* row in self.items) {
            [array addObject:@{@"id":row[@"id"],@"name":row[@"name"],@"target":row[@"target"],
                @"verified":row[@"verified"],@"enabled":row[@"enabled"],@"keep":row[@"keep"],
                @"status":row[@"status"]?:@"waiting",@"chains":@([row[@"chains"] count]),
                @"applied":row[@"applied"]?:@0,@"address":row[@"address"]?:@""}];
        }
        result=array;
    });return result;
}
-(int)typeOf:(NSString*)ident {
    __block int t=0;dispatch_sync(self.stateQueue,^{t=[[self find:ident][@"type"] intValue];});return t;
}
-(NSString*)verify:(NSString*)ident observed:(NSData*)observed {
    __block NSString* result=@"ok";
    dispatch_sync(self.stateQueue,^{
        NSMutableDictionary* row=[self find:ident];
        int t=[row[@"type"] intValue];
        if(!row || !LCValidType(t) || observed.length!=(NSUInteger)JJ_Search_Type_Len[t]){result=@"invalid";return;}
        if([row[@"verified"] boolValue]){result=@"already";return;}
        if([row[@"status"] isEqual:@"scanning"]){result=@"busy";return;}
        auto chains=LCDecodeChains(row[@"chains"]);const auto& mods=[self modules];
        auto verification=LCVerifyChains(chains,mods,[row[@"first"] unsignedLongLongValue],observed.bytes,observed.length);
        if(!verification.address){result=LCString(verification.status);return;}
        uint64_t addr=verification.address;
        row[@"chains"]=LCEncodeChains(verification.chains);
        row[@"verified"]=@YES;row[@"enabled"]=@YES;row[@"first"]=@0;
        row[@"status"]=@"stabilizing";row[@"address"]=LCAddressString(addr);
        [row removeObjectForKey:@"stable"];[row removeObjectForKey:@"lastApplied"];
        if(![self save]){row[@"enabled"]=@NO;row[@"status"]=@"storage";result=@"storage";}
    });return result;
}
-(NSString*)edit:(NSString*)ident target:(NSData*)target display:(NSString*)display {
    __block NSString* result=@"ok";
    dispatch_sync(self.stateQueue,^{
        NSMutableDictionary* row=[self find:ident];int t=[row[@"type"] intValue];
        if(!row || !LCValidType(t) || target.length!=(NSUInteger)JJ_Search_Type_Len[t]){result=@"invalid";return;}
        row[@"bytes"]=[target base64EncodedStringWithOptions:0];row[@"target"]=display?:@"";
        [row removeObjectForKey:@"lastApplied"];
        if(![self save] && [row[@"chains"] count]){row[@"enabled"]=@NO;row[@"status"]=@"storage";result=@"storage";}
    });return result;
}
-(NSString*)command:(NSString*)ident action:(NSString*)action {
    __block NSString* result=@"ok";
    dispatch_sync(self.stateQueue,^{
        NSMutableDictionary* row=[self find:ident];
        if([action isEqual:@"pauseAll"]) {
            for(NSMutableDictionary* item in self.items){item[@"enabled"]=@NO;if([item[@"verified"] boolValue])item[@"status"]=@"paused";}
        } else if(!row){result=@"invalid";return;}
        else if([action isEqual:@"delete"]){[self.items removeObject:row];}
        else if([action isEqual:@"toggle"]){
            if(![row[@"verified"] boolValue]){result=@"unverified";return;}
            BOOL enable=![row[@"enabled"] boolValue];row[@"enabled"]=@(enable);
            row[@"status"]=enable?@"waiting":@"paused";
            [row removeObjectForKey:@"stable"];[row removeObjectForKey:@"lastApplied"];
        } else if([action isEqual:@"mode"]){
            row[@"keep"]=@(![row[@"keep"] boolValue]);[row removeObjectForKey:@"lastApplied"];
        } else {result=@"invalid";return;}
        if(![self save]){for(NSMutableDictionary* item in self.items)item[@"enabled"]=@NO;result=@"storage";}
    });return result;
}
@end
static LCTracker* LCSharedTracker() {
    static LCTracker* tracker;static dispatch_once_t once;
    dispatch_once(&once,^{tracker=[LCTracker new];});return tracker;
}
