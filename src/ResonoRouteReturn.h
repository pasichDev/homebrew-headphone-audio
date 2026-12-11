#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, ResonoReturnOutcome) {
    ResonoReturnPending,   // Still handing the routes back, or nothing to return.
    ResonoReturnRestored,  // The routes are back, or the user picked another output.
    ResonoReturnTimedOut   // macOS did not take the routes back in time.
};

// The default routes a session borrowed from the headset, and their way back to it.
@interface ResonoRouteReturn : NSObject
// The headset whose routes are being handed back, nil when there is nothing to return.
@property (nonatomic, readonly, nullable) NSString *returnUID;
// The user selected another output during the session or the return.
@property (nonatomic) BOOL routeChanged;
// Default-device selectors mapped to the UID each of them pointed to before the session.
- (void)beginSessionWithRoutes:(NSDictionary<NSNumber *, NSString *> *)routes;
// The headset's device disappears from macOS when the session takes it, and macOS picks the next
// device. A change made while macOS still publishes the headset is the user's own choice.
- (void)noteFallbackForHeadset:(nullable NSString *)uid;
- (BOOL)isFallbackOutput:(nullable NSString *)uid;
- (void)beginReturnTo:(nullable NSString *)uid;
- (ResonoReturnOutcome)poll;
@end
NS_ASSUME_NONNULL_END
