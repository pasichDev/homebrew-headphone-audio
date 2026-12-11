#import "ResonoOutputVolume.h"
#import "A2DPSource.h"
#import "Route.h"
#import <AudioToolbox/AudioHardwareService.h>
#include <math.h>

static BOOL Level(AudioObjectID device, Float32 *level) {
    AudioObjectPropertyAddress prop = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                      kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};
    UInt32 size = sizeof(*level);
    if (!device || AudioObjectGetPropertyData(device, &prop, 0, NULL, &size, level) != noErr) return NO;
    prop.mSelector = kAudioDevicePropertyMute;
    UInt32 muted = 0;
    size = sizeof(muted);
    if (AudioObjectGetPropertyData(device, &prop, 0, NULL, &size, &muted) == noErr && muted) *level = 0;
    return YES;
}

@implementation ResonoOutputVolume {
    __weak A2DPSource *_source;
    AudioObjectID _output;
    int _remote;
    Float32 _last;
}
- (instancetype)initWithSource:(A2DPSource *)source {
    if ((self = [super init])) {
        _source = source;
        _remote = -1;
    }
    return self;
}
- (void)receivedRemoteVolume:(int)volume { _remote = volume; }
- (void)poll {
    AudioObjectID device = DefaultOutput();
    Float32 level = 0;
    if (!Level(device, &level)) { _output = 0; return; }
    // A change of output during takeover is not a user volume adjustment.
    if (device == _output && _remote >= 0 && fabsf(level - _last) > 0.003f) {
        int target = (int)lroundf(fminf(1, fmaxf(0, level)) * 127);
        if ([_source setRemoteVolume:target]) _remote = target;
    }
    _output = device;
    _last = level;
}
@end
