#import "Route.h"
#import <AudioToolbox/AudioHardwareService.h>
#include <assert.h>
#include <math.h>
#include <string.h>

typedef struct {
    AudioObjectPropertySelector selector;
    UInt32 element;
    double value;
    BOOL writable;
} FakeControl;

static FakeControl controls[8];
static unsigned numControls, writes, failWrite, switchAfterWrite;
static UInt32 defaultDevice, transport, preferred[2], channelsInStream;
static const AudioObjectID headphones = 42;

static void Reset(void) {
    memset(controls, 0, sizeof(controls));
    numControls = writes = failWrite = switchAfterWrite = 0;
    preferred[0] = preferred[1] = channelsInStream = 0;
    defaultDevice = headphones;
    transport = kAudioDeviceTransportTypeBluetooth;
}
static FakeControl *Add(AudioObjectPropertySelector selector, UInt32 channel, double value, BOOL writable) {
    assert(numControls < 8);
    controls[numControls] = (FakeControl){selector, channel, value, writable};
    return &controls[numControls++];
}
static FakeControl *Lookup(const AudioObjectPropertyAddress *property) {
    assert(property->mScope == kAudioDevicePropertyScopeOutput);
    for (unsigned i = 0; i < numControls; i++)
        if (controls[i].selector == property->mSelector && controls[i].element == property->mElement) return &controls[i];
    return NULL;
}
static AudioObjectID FakeDefault(void) { return defaultDevice; }
static UInt32 FakeTransport(AudioObjectID device) { return device == headphones ? transport : kAudioDeviceTransportTypeBuiltIn; }
static Boolean FakeHas(AudioObjectID device, const AudioObjectPropertyAddress *property) { return Lookup(property) != NULL; }
static OSStatus FakeWritable(AudioObjectID device, const AudioObjectPropertyAddress *property, Boolean *value) {
    FakeControl *control = Lookup(property);
    if (!control) return -1;
    *value = control->writable;
    return noErr;
}
static OSStatus FakeSize(AudioObjectID device, const AudioObjectPropertyAddress *property, UInt32 count, const void *qualifier, UInt32 *size) {
    if (property->mSelector != kAudioDevicePropertyStreamConfiguration || !channelsInStream) return -1;
    *size = sizeof(AudioBufferList);
    return noErr;
}
static OSStatus FakeGet(AudioObjectID device, const AudioObjectPropertyAddress *property, UInt32 count, const void *qualifier,
                        UInt32 *bytes, void *out) {
    assert(device == headphones);
    if (property->mSelector == kAudioDevicePropertyPreferredChannelsForStereo) {
        if (!preferred[0] || *bytes != sizeof(preferred)) return -1;
        memcpy(out, preferred, *bytes);
        return noErr;
    }
    if (property->mSelector == kAudioDevicePropertyStreamConfiguration && channelsInStream && *bytes == sizeof(AudioBufferList)) {
        AudioBufferList *list = out;
        list->mNumberBuffers = 1;
        list->mBuffers[0].mNumberChannels = channelsInStream;
        return noErr;
    }
    FakeControl *control = Lookup(property);
    if (!control || *bytes != sizeof(UInt32)) return -1;
    if (property->mSelector == kAudioDevicePropertyMute) *(UInt32 *)out = (UInt32)control->value;
    else *(Float32 *)out = (Float32)control->value;
    return noErr;
}
static OSStatus FakeSet(AudioObjectID device, const AudioObjectPropertyAddress *property, UInt32 count, const void *qualifier,
                        UInt32 bytes, const void *data) {
    assert(device == headphones && defaultDevice == headphones);
    FakeControl *control = Lookup(property);
    assert(control && control->writable && bytes == sizeof(UInt32));
    if (++writes == failWrite) return -1;
    control->value = property->mSelector == kAudioDevicePropertyMute ? *(const UInt32 *)data : *(const Float32 *)data;
    if (writes == switchAfterWrite) defaultDevice = 97;
    return noErr;
}

#define DefaultOutput FakeDefault
#define OutputTransport FakeTransport
#define AudioObjectHasProperty FakeHas
#define AudioObjectIsPropertySettable FakeWritable
#define AudioObjectGetPropertyDataSize FakeSize
#define AudioObjectGetPropertyData FakeGet
#define AudioObjectSetPropertyData FakeSet
#import "../src/ResonoNativeVolume.m"

static void Near(double got, double expected) { assert(fabs(got - expected) < 1e-6); }
static double ReadCurrent(void) {
    double out = NAN;
    assert(ResonoReadNativeVolume(headphones, &out));
    return out;
}
static void CheckMainVolume(void) {
    Reset();
    FakeControl *volume = Add(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, 0, 0.8, YES);
    FakeControl *mute = Add(kAudioDevicePropertyMute, 0, 1, YES);
    Near(ReadCurrent(), 0);
    assert(writes == 0);
    assert(ResonoSetNativeVolume(headphones, 0.3));
    assert(writes == 2 && !mute->value);
    Near(volume->value, 0.3);
    assert(ResonoSetNativeVolume(headphones, 0));
    assert(mute->value && writes == 3);
    Near(volume->value, 0.3);
    assert(!ResonoSetNativeVolume(headphones, NAN));
    mute->writable = NO;
    assert(!ResonoSetNativeVolume(headphones, 0.9));
    assert(writes == 3);
    mute->writable = YES;
    defaultDevice = 7;
    assert(!ResonoSetNativeVolume(headphones, 0.2));
    defaultDevice = headphones;
    transport = kAudioDeviceTransportTypeBuiltIn;
    assert(!ResonoSetNativeVolume(headphones, 0.2));
    transport = kAudioDeviceTransportTypeUSB;
    assert(!ResonoSetNativeVolume(headphones, 0.2));
    transport = kAudioDeviceTransportTypeBluetoothLE;
    assert(ResonoSetNativeVolume(headphones, 1.5));
    Near(ReadCurrent(), 1);
}

static void CheckChannels(void) {
    Reset();
    preferred[0] = 3; preferred[1] = 4;
    Add(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, 0, 0.9, NO);
    FakeControl *left = Add(kAudioDevicePropertyVolumeScalar, 3, 0.8, YES);
    FakeControl *right = Add(kAudioDevicePropertyVolumeScalar, 4, 0.4, NO);
    double out = NAN;
    assert(!ResonoReadNativeVolume(headphones, &out) && !ResonoSetNativeVolume(headphones, 0.2) && writes == 0);
    right->writable = YES;
    Near(ReadCurrent(), 0.8);
    assert(ResonoSetNativeVolume(headphones, 0.3));
    Near(left->value, 0.3); Near(right->value, 0.15);
    failWrite = writes + 2;
    assert(!ResonoSetNativeVolume(headphones, 0.9));
    Near(left->value, 0.3); Near(right->value, 0.15);
    switchAfterWrite = writes + 1;
    assert(!ResonoSetNativeVolume(headphones, 0.1));
    assert(defaultDevice != headphones && writes == switchAfterWrite);
    Near(right->value, 0.15);

    Reset();
    channelsInStream = 1;
    Add(kAudioDevicePropertyVolumeScalar, 1, 0.2, YES);
    Near(ReadCurrent(), 0.2);
    assert(ResonoSetNativeVolume(headphones, 0.4));
    Near(ReadCurrent(), 0.4);
    channelsInStream = 3;
    assert(!ResonoReadNativeVolume(headphones, &out));

    Reset();
    channelsInStream = 2;
    Add(kAudioDevicePropertyVolumeScalar, 0, 0.75, YES);
    FakeControl *muteL = Add(kAudioDevicePropertyMute, 1, 0, YES);
    FakeControl *muteR = Add(kAudioDevicePropertyMute, 2, 0, YES);
    assert(ResonoSetNativeVolume(headphones, 0));
    assert(muteL->value == 1 && muteR->value == 1 && writes == 2);
    Near(ReadCurrent(), 0);
    assert(ResonoSetNativeVolume(headphones, 0.33));
    Near(ReadCurrent(), 0.33);
    muteL->value = 1;
    assert(!ResonoSetNativeVolume(headphones, 0.99));
    assert(muteL->value == 1 && muteR->value == 0);
}

int main(void) {
    @autoreleasepool {
        CheckMainVolume();
        CheckChannels();
    }
}
