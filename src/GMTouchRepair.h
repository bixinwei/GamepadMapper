#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
// App-process-only touch accessors. Set nil to bypass all corrections.
// Shared H5GG marker and legacy-class fallback; only the game input surface is repaired.
BOOL GMShouldRepairTouchViews(UIWindow * _Nullable selected, UIWindow * _Nullable touchWindow,
                              UIView * _Nullable source, UIView * _Nullable destination);
BOOL GMSetTouchRepairWindow(UIWindow * _Nullable window);
NS_ASSUME_NONNULL_END
