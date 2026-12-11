#import "ResonoNativeVolume.h"
#import "Route.h"
#import <AudioToolbox/AudioHardwareService.h>
#include <math.h>
#include <stddef.h>

typedef struct {
    AudioObjectPropertyAddress address;
    Float32 level;
} ChannelVolume;

typedef struct {
    ChannelVolume channels[2];
    unsigned count;
    AudioObjectPropertyAddress muteControls[2];
    unsigned muteCount;
    Float32 peak;
    BOOL muted, canMute;
} OutputLevels;

static BOOL SelectedBluetooth(AudioObjectID device) {
    if (!device || DefaultOutput() != device) return NO;
    UInt32 type = OutputTransport(device);
    return type == kAudioDeviceTransportTypeBluetooth || type == kAudioDeviceTransportTypeBluetoothLE;
}

static AudioObjectPropertyAddress OutputProperty(AudioObjectPropertySelector selector, UInt32 channel) {
    return (AudioObjectPropertyAddress){selector, kAudioDevicePropertyScopeOutput, channel};
}

static BOOL Get(AudioObjectID device, AudioObjectPropertyAddress property, void *value, UInt32 expected) {
    UInt32 bytes = expected;
    return AudioObjectGetPropertyData(device, &property, 0, NULL, &bytes, value) == noErr && bytes == expected;
}

static BOOL Writable(AudioObjectID device, AudioObjectPropertyAddress property) {
    Boolean writable = false;
    return AudioObjectIsPropertySettable(device, &property, &writable) == noErr && writable;
}

static BOOL ReadChannel(AudioObjectID device, AudioObjectPropertyAddress address, ChannelVolume *channel) {
    Float32 level;
    if (!Writable(device, address) || !Get(device, address, &level, sizeof(level)) ||
        !isfinite(level) || level < 0 || level > 1) return NO;
    *channel = (ChannelVolume){address, level};
    return YES;
}

static unsigned OutputChannels(AudioObjectID device, UInt32 channels[2]) {
    AudioObjectPropertyAddress preferred = OutputProperty(kAudioDevicePropertyPreferredChannelsForStereo, 0);
    if (Get(device, preferred, channels, 2 * sizeof(*channels)) && channels[0] && channels[1])
        return channels[0] == channels[1] ? 1 : 2;
    // A mono device may omit the preferred stereo pair. Inspect its actual output
    // streams before attempting channel controls, including devices with split buffers.
    AudioObjectPropertyAddress streams = OutputProperty(kAudioDevicePropertyStreamConfiguration, 0);
    UInt32 bytes = 0;
    if (AudioObjectGetPropertyDataSize(device, &streams, 0, NULL, &bytes) != noErr ||
        bytes < offsetof(AudioBufferList, mBuffers) || bytes > offsetof(AudioBufferList, mBuffers) + 2 * sizeof(AudioBuffer)) return 0;
    NSMutableData *storage = [NSMutableData dataWithLength:bytes];
    AudioBufferList *list = storage.mutableBytes;
    if (!Get(device, streams, list, bytes) || list->mNumberBuffers > (bytes - offsetof(AudioBufferList, mBuffers)) / sizeof(AudioBuffer)) return 0;
    unsigned count = 0;
    for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
        UInt32 n = list->mBuffers[i].mNumberChannels;
        if (n > 2 - count) return 0;
        count += n;
    }
    channels[0] = 1;
    channels[1] = 2;
    return count;
}

static BOOL ReadMute(AudioObjectID device, OutputLevels *levels) {
    AudioObjectPropertyAddress mute = OutputProperty(kAudioDevicePropertyMute, 0);
    if (AudioObjectHasProperty(device, &mute)) {
        UInt32 muted;
        if (!Get(device, mute, &muted, sizeof(muted))) return NO;
        levels->muteControls[levels->muteCount++] = mute;
        levels->muted = muted != 0;
        levels->canMute = Writable(device, mute);
        return !levels->muted || levels->canMute;
    }
    UInt32 channels[2];
    unsigned channelCount = OutputChannels(device, channels);
    unsigned mutedCount = 0;
    BOOL writable = YES;
    for (unsigned i = 0; i < channelCount; i++) {
        mute = OutputProperty(kAudioDevicePropertyMute, channels[i]);
        if (!AudioObjectHasProperty(device, &mute)) continue;
        UInt32 muted;
        if (!Get(device, mute, &muted, sizeof(muted))) return NO;
        levels->muteControls[levels->muteCount++] = mute;
        if (muted) mutedCount++;
        if (!Writable(device, mute)) writable = NO;
    }
    // A single slider cannot represent independently muted ears. Leave that mix alone.
    if (mutedCount && mutedCount != channelCount) return NO;
    levels->muted = mutedCount > 0;
    levels->canMute = channelCount && levels->muteCount == channelCount && writable;
    return !levels->muted || levels->canMute;
}

static BOOL ReadLevels(AudioObjectID device, OutputLevels *levels) {
    if (!SelectedBluetooth(device) || !ReadMute(device, levels)) return NO;
    if (ReadChannel(device, OutputProperty(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, 0), &levels->channels[0]) ||
        ReadChannel(device, OutputProperty(kAudioDevicePropertyVolumeScalar, 0), &levels->channels[0])) {
        levels->count = 1;
    } else {
        UInt32 channels[2];
        levels->count = OutputChannels(device, channels);
        if (!levels->count) return NO;
        for (unsigned i = 0; i < levels->count; i++) {
            if (!ReadChannel(device, OutputProperty(kAudioDevicePropertyVolumeScalar, channels[i]), &levels->channels[i])) return NO;
        }
    }
    for (unsigned i = 0; i < levels->count; i++) levels->peak = fmaxf(levels->peak, levels->channels[i].level);
    return SelectedBluetooth(device);
}

BOOL ResonoReadNativeVolume(AudioObjectID device, double *level) {
    OutputLevels levels = {0};
    if (!level || !ReadLevels(device, &levels)) return NO;
    *level = levels.muted ? 0 : levels.peak;
    return YES;
}

static BOOL Set(AudioObjectID device, AudioObjectPropertyAddress property, const void *value, UInt32 bytes) {
    return SelectedBluetooth(device) && AudioObjectSetPropertyData(device, &property, 0, NULL, bytes, value) == noErr;
}

static BOOL SetMute(AudioObjectID device, const OutputLevels *levels, UInt32 mute) {
    for (unsigned i = 0; i < levels->muteCount; i++) {
        if (Set(device, levels->muteControls[i], &mute, sizeof(mute))) continue;
        UInt32 original = levels->muted;
        for (unsigned previous = 0; previous < i; previous++)
            Set(device, levels->muteControls[previous], &original, sizeof(original));
        return NO;
    }
    return YES;
}

BOOL ResonoSetNativeVolume(AudioObjectID device, double level) {
    OutputLevels levels = {0};
    if (!isfinite(level) || !ReadLevels(device, &levels)) return NO;
    Float32 target = (Float32)fmin(1, fmax(0, level));
    if (target == 0 && levels.canMute) {
        return levels.muted || SetMute(device, &levels, 1);
    }
    // Install the requested level before unmuting. Scale the pair together to
    // preserve its balance. If a later write fails, undo earlier writes while the
    // same device is still selected.
    BOOL changed[2] = {NO, NO};
    BOOL success = YES;
    for (unsigned i = 0; i < levels.count; i++) {
        ChannelVolume channel = levels.channels[i];
        Float32 value = levels.peak > 0 ? target * (channel.level / levels.peak) : target;
        if (value == channel.level) continue;
        success = Set(device, channel.address, &value, sizeof(value));
        if (!success) break;
        changed[i] = YES;
    }
    if (!success) {
        for (unsigned i = 0; i < levels.count; i++) {
            ChannelVolume channel = levels.channels[i];
            if (changed[i]) Set(device, channel.address, &channel.level, sizeof(channel.level));
        }
        return NO;
    }
    return !levels.muted || SetMute(device, &levels, 0);
}
