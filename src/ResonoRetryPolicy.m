#import "ResonoRetryPolicy.h"
#import "Route.h"

@implementation ResonoRetryPolicy {
    NSString *_retryUID;
    NSDate *_retryAfter;
    NSUInteger _retryCount;
    NSTimeInterval _stableSince;
}
- (BOOL)waiting { return _retryAfter != nil; }
- (void)reset {
    _retryAfter = nil;
    _retryUID = nil;
    _retryCount = 0;
}
- (void)scheduleAfterLossOf:(NSString *)uid {
    if (!SameHeadsetUID(uid, _retryUID)) [self reset];
    if (_retryCount >= 3) return;
    _retryUID = uid;
    _retryAfter = [NSDate dateWithTimeIntervalSinceNow:2u << _retryCount];
    _retryCount++;
}
- (void)selectedOutput:(NSString *)uid {
    if (_retryUID && !SameHeadsetUID(_retryUID, uid)) [self reset];
}
- (BOOL)waitingFor:(NSString *)uid {
    return _retryAfter && SameHeadsetUID(_retryUID, uid);
}
- (BOOL)takeDueRetry {
    if (!_retryAfter || _retryAfter.timeIntervalSinceNow > 0) return NO;
    _retryAfter = nil;
    return YES;
}
- (void)sessionStarted { _stableSince = 0; }
- (void)linkStreaming:(BOOL)streaming at:(NSTimeInterval)uptime {
    if (!streaming) _stableSince = 0;
    else if (!_stableSince && _retryCount) _stableSince = uptime;
}
- (void)pollAt:(NSTimeInterval)uptime {
    if (!_stableSince || uptime - _stableSince < 20) return;
    [self reset];
    _stableSince = 0;
}
@end
