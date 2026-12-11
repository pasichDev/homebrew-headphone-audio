#import <Foundation/Foundation.h>
@class A2DPSource;

NS_ASSUME_NONNULL_BEGIN
// While a process tap owns playback the system volume keys act on the fallback output.
@interface ResonoOutputVolume : NSObject
- (instancetype)initWithSource:(A2DPSource *)source;
- (instancetype)initWithSource:(A2DPSource *)source preferredLevel:(NSNumber * _Nullable)preferredLevel;
// Called immediately for a user adjustment, before a potentially asynchronous hardware write.
@property (nonatomic, copy, nullable) void (^userLevelChanged)(double level);
@property (nonatomic, readonly) double level;
- (void)setPanelLevel:(double)level;
// Consumes AVRCP volume presses. Other media buttons continue to the system.
- (BOOL)handleRemoteVolumeButton:(uint8_t)operation;
- (void)receivedRemoteVolume:(int)volume;
- (void)poll;
// The volume keys moved the fallback output during the session. Put its level back.
- (void)restoreSystemOutput;
@end
NS_ASSUME_NONNULL_END
