#import <Foundation/Foundation.h>
extern const NSUInteger GMMaxFacePoints;
NSArray<NSString *> *GMKeys(void);
NSArray<NSString *> *GMFaceKeys(void);
NSString *GMOwnerForMarker(NSString *key);
BOOL GMStickKey(NSString *key);
NSString *GMDefaultMode(NSString *key);
NSMutableDictionary *GMDefaults(void);
NSMutableDictionary *GMParseProfile(id raw);
