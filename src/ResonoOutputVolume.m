#import "ResonoOutputVolume.h"
#import "A2DPSource.h"
#import "AvrcpController.h"
#import "Route.h"
#import <AudioToolbox/AudioHardwareService.h>
#include <math.h>

static BOOL ReadVolume(AudioObjectID device, Float32 *level, BOOL *muted) {
    AudioObjectPropertyAddress prop = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                      kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};
    UInt32 size = sizeof(*level);
    if (!device || AudioObjectGetPropertyData(device, &prop, 0, NULL, &size, level) != noErr) return NO;
    prop.mSelector = kAudioDevicePropertyMute;
    UInt32 mute = 0;
    size = sizeof(mute);
    *muted = AudioObjectGetPropertyData(device, &prop, 0, NULL, &size, &mute) == noErr && mute;
    return YES;
}

@implementation ResonoOutputVolume {
    __weak A2DPSource *_source;
    AudioObjectID _output;
    double _amplifier;         // Last confirmed hardware position.
    double _amplifierCeiling;  // A missing reply may leave the amplifier above that position.
    BOOL _canWrite, _receivesAbsoluteVolume, _awaiting;
    NSUInteger _requestID;
    double _desired, _preferredLevel;
    BOOL _restoreOnReport;
    double _lastSystemLevel, _beforeMute;
    BOOL _systemMuted;
    AudioObjectID _savedOutput;
    Float32 _savedLevel;
    BOOL _savedMuted;
}
- (instancetype)initWithSource:(A2DPSource *)source {
    return [self initWithSource:source preferredLevel:nil];
}
- (instancetype)initWithSource:(A2DPSource *)source preferredLevel:(NSNumber *)preferredLevel {
    if ((self = [super init])) {
        _source = source;
        _amplifier = _amplifierCeiling = 1;
        _level = _desired = source.playbackGain;
        _preferredLevel = NAN;
        if ([preferredLevel isKindOfClass:NSNumber.class]) {
            double target = preferredLevel.doubleValue;
            if (isfinite(target) && target >= 0 && target <= 1) {
                // Assume a full-strength headset before the first packet. Its amp can reset
                // independently of the Mac, including after charging in the case.
                _preferredLevel = _desired = target;
                _restoreOnReport = YES;
                [self applySoftwareLevel];
            }
        }
    }
    return self;
}
- (void)applySoftwareLevel {
    double gain = _amplifierCeiling > 0 ? fmin(1, _desired / _amplifierCeiling) : (_desired > 0 ? 1 : 0);
    _source.playbackGain = gain;
    // When a write is unconfirmed, this is an upper estimate until the next hardware report.
    _level = _amplifierCeiling * gain;
}
- (void)receivedRemoteVolume:(int)volume {
    if (volume < 0 || volume > 127) {
        _canWrite = _receivesAbsoluteVolume = NO;
        _restoreOnReport = isfinite(_preferredLevel);
        if (_preferredLevel == 0) _source.playbackGain = 0;
        if (_awaiting) {
            _requestID++;
            _awaiting = NO;
            [self applySoftwareLevel];
        }
        return;
    }
    _canWrite = _receivesAbsoluteVolume = YES;
    _amplifier = volume / 127.0;
    if (_awaiting) {
        _amplifierCeiling = fmax(_amplifierCeiling, _amplifier);
        [self limitPendingGain];
    } else {
        _amplifierCeiling = _amplifier;
        if (_restoreOnReport) {
            // Calibrate the stored user target against the actual amp using PCM only.
            // When the amp is muted, keep the startup ceiling until we know its audible level.
            _desired = _preferredLevel;
            if (_amplifier == 0) {
                _source.playbackGain = _desired;
                _level = 0;
            } else {
                _restoreOnReport = NO;
                [self applySoftwareLevel];
            }
        } else _level = _desired = _amplifier * _source.playbackGain;
    }
}
- (BOOL)handleRemoteVolumeButton:(uint8_t)operation {
    if (operation != AvrcpOperationVolumeUp && operation != AvrcpOperationVolumeDown) return NO;
    // Headsets with absolute volume report their amplifier position independently.
    // Keep using those reports even if the last write to the amplifier was rejected.
    if (!_receivesAbsoluteVolume) {
        double step = operation == AvrcpOperationVolumeUp ? 1.0 / 16 : -1.0 / 16;
        [self setPanelLevel:self.level + step];
    }
    return YES;
}
- (void)limitPendingGain {
    if (_desired == 0) _source.playbackGain = 0;
    else if (_amplifierCeiling > 0 && _source.playbackGain * _amplifierCeiling > _desired)
        _source.playbackGain = _desired / _amplifierCeiling;
}
- (void)applyRequestedLevel {
    if (!_canWrite) { [self applySoftwareLevel]; return; }
    _level = _desired;
    if (_awaiting) {
        [self limitPendingGain];
        return;
    }
    double requested = _desired;
    int command = (int)lround(requested * 127);
    double previousCeiling = _amplifierCeiling;
    // A headset can round an upward command to an unknown hardware step. Until its
    // reply arrives, unity is the only reliable upper bound on its new position.
    if (command / 127.0 > _amplifier) _amplifierCeiling = 1;
    [self limitPendingGain];
    NSUInteger requestID = ++_requestID;
    _awaiting = YES;
    __weak ResonoOutputVolume *weakSelf = self;
    BOOL sent = [_source setRemoteVolume:command completion:^(int confirmed) {
        ResonoOutputVolume *volume = weakSelf;
        if (!volume || volume->_requestID != requestID) return;
        volume->_awaiting = NO;
        if (confirmed < 0 || confirmed > 127) {
            volume->_canWrite = NO;
            [volume applySoftwareLevel];
        } else {
            volume->_amplifier = volume->_amplifierCeiling = confirmed / 127.0;
            if (volume->_desired != requested) { [volume applyRequestedLevel]; return; }
            // Allow one AVRCP step for rounding. If the amplifier reports a larger
            // overshoot or a nonzero mute floor, attenuate PCM to the requested level.
            double amplifier = volume->_amplifier;
            BOOL overshoot = amplifier - requested > 1.0 / 127 + 1e-12;
            double gain = amplifier > 0 && (requested == 0 || overshoot) ? requested / amplifier : 1;
            volume->_source.playbackGain = gain;
            volume->_level = amplifier * gain;
        }
    }];
    if (!sent) {
        _amplifierCeiling = previousCeiling;
        _awaiting = _canWrite = NO;
        [self applySoftwareLevel];
    }
}
- (void)setPanelLevel:(double)level {
    if (!isfinite(level)) return;
    _desired = fmin(1, fmax(0, level));
    BOOL changed = _preferredLevel != _desired;
    _preferredLevel = _desired;
    if (_canWrite) _restoreOnReport = NO;
    if (changed && _userLevelChanged) _userLevelChanged(_preferredLevel);
    [self applyRequestedLevel];
}
- (void)observeOutput:(AudioObjectID)device level:(double)level muted:(BOOL)muted {
    if (_output == device) {
        if (muted && !_systemMuted) {
            _beforeMute = self.level;
            [self setPanelLevel:0];
        } else if (!muted && _systemMuted) {
            if (self.level == 0) [self setPanelLevel:_beforeMute];
        } else if (!muted && fabs(level - _lastSystemLevel) > 0.003) {
            [self setPanelLevel:self.level + level - _lastSystemLevel];
        }
    } else _beforeMute = 0;
    _output = device;
    _lastSystemLevel = level;
    _systemMuted = muted;
}
- (void)poll {
    AudioObjectID device = DefaultOutput();
    Float32 level = 0;
    BOOL muted = NO;
    // Ignore the Bluetooth device itself. Its own AVRCP changes can update Core Audio.
    if (OutputTransport(device) != kAudioDeviceTransportTypeBuiltIn || !ReadVolume(device, &level, &muted)) {
        _output = 0;
        return;
    }
    if (!_savedOutput) {
        _savedOutput = device;
        _savedLevel = level;
        _savedMuted = muted;
    }
    [self observeOutput:device level:level muted:muted];
}
- (void)restoreSystemOutput {
    AudioObjectID device = _savedOutput;
    _savedOutput = kAudioObjectUnknown;
    Float32 level = 0;
    BOOL muted = NO;
    if (!device || OutputTransport(device) != kAudioDeviceTransportTypeBuiltIn || !ReadVolume(device, &level, &muted)) return;
    AudioObjectPropertyAddress prop = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                      kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};
    if (fabsf(level - _savedLevel) > 0.003f)
        AudioObjectSetPropertyData(device, &prop, 0, NULL, sizeof(_savedLevel), &_savedLevel);
    if (muted != _savedMuted) {
        UInt32 mute = _savedMuted;
        prop.mSelector = kAudioDevicePropertyMute;
        AudioObjectSetPropertyData(device, &prop, 0, NULL, sizeof(mute), &mute);
    }
}
@end
