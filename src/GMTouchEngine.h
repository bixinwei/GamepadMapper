#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface GMTouchEngine : NSObject
@property(nonatomic, readonly) NSUInteger activeCount;
@property(nonatomic, readonly) NSUInteger sentFrames;
@property(nonatomic, readonly, nullable) NSString *failure;
// All points are in the target UIWindow's coordinate system, all calls on main thread.
- (BOOL)begin:(NSString *)key at:(CGPoint)p inWindow:(UIWindow *)window;
- (void)move:(NSString *)key at:(CGPoint)p;
// force emits a moved event even at an unchanged location; never invents movement.
- (BOOL)move:(NSString *)key at:(CGPoint)p force:(BOOL)force;
- (void)end:(NSString *)key;
- (void)end:(NSString *)key at:(CGPoint)point;
- (BOOL)has:(NSString *)key;
// Cancel stale contacts if a game has removed/replaced their target view.
- (NSUInteger)retireStaleInWindow:(UIWindow *)window;
- (BOOL)flush;
- (void)cancelAll;
- (void)resetFailure;
@end
NS_ASSUME_NONNULL_END
