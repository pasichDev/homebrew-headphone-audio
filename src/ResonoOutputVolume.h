#import <Foundation/Foundation.h>
@class A2DPSource;

// While a process tap owns playback the system volume keys act on the fallback output.
@interface ResonoOutputVolume : NSObject
- (instancetype)initWithSource:(A2DPSource *)source;
- (void)receivedRemoteVolume:(int)volume;
- (void)poll;
@end
