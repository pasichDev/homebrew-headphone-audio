#import <Foundation/Foundation.h>
@class A2DPSource;

// While a process tap owns playback the system volume keys act on the fallback output.
@interface ResonoOutputVolume : NSObject
- (instancetype)initWithSource:(A2DPSource *)source;
@property (nonatomic, readonly) double level;
- (void)setPanelLevel:(double)level;
// Consumes AVRCP volume presses. Other media buttons continue to the system.
- (BOOL)handleRemoteVolumeButton:(uint8_t)operation;
- (void)receivedRemoteVolume:(int)volume;
- (void)poll;
@end
