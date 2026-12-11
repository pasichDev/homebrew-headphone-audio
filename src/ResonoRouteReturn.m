#import "ResonoRouteReturn.h"
#import "Route.h"

@implementation ResonoRouteReturn {
    NSDictionary<NSNumber *, NSString *> *_savedRoutes;
    NSMutableDictionary<NSNumber *, NSString *> *_fallbackRoutes;
    NSDate *_restoreDeadline;
}
- (void)beginSessionWithRoutes:(NSDictionary<NSNumber *, NSString *> *)routes {
    _savedRoutes = [routes copy];
    _fallbackRoutes = [NSMutableDictionary dictionary];
    _routeChanged = NO;
}
- (void)noteFallbackForHeadset:(NSString *)headset {
    for (NSNumber *selector in _savedRoutes) {
        if (_fallbackRoutes[selector] || DevicePresent(_savedRoutes[selector])) continue;
        NSString *uid = OutputUID(DefaultDevice(selector.unsignedIntValue));
        if (uid && !SameHeadsetUID(headset, uid)) _fallbackRoutes[selector] = uid;
    }
}
- (BOOL)isFallbackOutput:(NSString *)uid {
    NSString *fallback = _fallbackRoutes[@(kAudioHardwarePropertyDefaultOutputDevice)];
    return uid && fallback && [fallback isEqual:uid];
}
- (void)beginReturnTo:(NSString *)uid {
    _returnUID = [uid copy];
    _restoreDeadline = [NSDate dateWithTimeIntervalSinceNow:6];
}
- (ResonoReturnOutcome)poll {
    if (!_returnUID) return ResonoReturnPending;
    AudioObjectID output = DefaultOutput();
    NSString *selectedUID = OutputUID(output);
    UInt32 transport = OutputTransport(output);
    if (selectedUID && transport && transport != kAudioDeviceTransportTypeBuiltIn &&
        !SameHeadsetUID(_returnUID, selectedUID) && ![self isFallbackOutput:selectedUID]) _routeChanged = YES;
    BOOL restored = YES;
    if (!_routeChanged) {
        for (NSNumber *selector in _savedRoutes) {
            if (!RestoreRoute(selector.unsignedIntValue, _savedRoutes[selector], _fallbackRoutes[selector])) restored = NO;
        }
    }
    if (!restored && _restoreDeadline.timeIntervalSinceNow > 0) return ResonoReturnPending;
    _returnUID = nil;
    return restored ? ResonoReturnRestored : ResonoReturnTimedOut;
}
@end
