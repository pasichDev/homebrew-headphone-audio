#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Up to three reconnect attempts after a lost link, at 2, 4 and 8 seconds.
@interface ResonoRetryPolicy : NSObject
// An attempt is scheduled.
@property (nonatomic, readonly) BOOL waiting;
- (void)reset;
- (void)scheduleAfterLossOf:(nullable NSString *)uid;
// Drops attempts that were meant for another pair.
- (void)selectedOutput:(nullable NSString *)uid;
- (BOOL)waitingFor:(nullable NSString *)uid;
// YES once, when the scheduled time has come.
- (BOOL)takeDueRetry;
- (void)sessionStarted;
- (void)linkStreaming:(BOOL)streaming at:(NSTimeInterval)uptime;
// Twenty seconds of steady streaming clear the attempt count.
- (void)pollAt:(NSTimeInterval)uptime;
@end
NS_ASSUME_NONNULL_END
