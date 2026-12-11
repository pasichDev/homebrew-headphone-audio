#define AudioObjectGetPropertyData FakeProperty
#define AudioObjectGetPropertyDataSize FakeSize
#import "Route.m"
#include <assert.h>

// A single active process and one input device are enough to exercise each HAL branch.
enum { Process = 100, Input = 101, Subdevice = 102 };
static pid_t listener = 1234;
static UInt32 running = 1, transport = kAudioDeviceTransportTypeBuiltIn, inputStreams = 1;
static BOOL processListAvailable = YES, hasSubdevice = NO;
OSStatus FakeSize(AudioObjectID object, const AudioObjectPropertyAddress *prop, UInt32 n,
                  const void *qualifier, UInt32 *size) {
    switch (prop->mSelector) {
        case kAudioHardwarePropertyProcessObjectList:
            if (!processListAvailable) return kAudioHardwareUnspecifiedError;
            *size = sizeof(AudioObjectID); return noErr;
        case kAudioProcessPropertyDevices:
            assert(prop->mScope == kAudioObjectPropertyScopeInput);
            *size = sizeof(AudioObjectID); return noErr;
        case kAudioAggregateDevicePropertyActiveSubDeviceList:
            *size = hasSubdevice ? sizeof(AudioObjectID) : 0; return noErr;
        case kAudioDevicePropertyStreams:
            assert(prop->mScope == kAudioObjectPropertyScopeInput);
            *size = inputStreams * sizeof(AudioObjectID); return noErr;
        default: return kAudioHardwareUnknownPropertyError;
    }
}
OSStatus FakeProperty(AudioObjectID object, const AudioObjectPropertyAddress *prop, UInt32 n,
                      const void *qualifier, UInt32 *size, void *data) {
    UInt32 value = 0;
    switch (prop->mSelector) {
        case kAudioHardwarePropertyProcessObjectList: value = Process; break;
        case kAudioProcessPropertyDevices: value = Input; break;
        case kAudioProcessPropertyPID: value = (UInt32)listener; break;
        case kAudioProcessPropertyIsRunningInput: value = running; break;
        case kAudioDevicePropertyTransportType: value = object == Subdevice ? kAudioDeviceTransportTypeUSB : transport; break;
        case kAudioAggregateDevicePropertyActiveSubDeviceList: value = Subdevice; break;
        default: return kAudioHardwareUnknownPropertyError;
    }
    assert(*size >= sizeof(value));
    memcpy(data, &value, sizeof(value));
    *size = sizeof(value);
    return noErr;
}
int main(void) {
    @autoreleasepool {
        listener = getpid();
        assert(OtherMicrophoneActivity() == MicrophoneQuiet);
        listener++;
        assert(OtherMicrophoneActivity() == MicrophoneActive);
        running = 0; assert(OtherMicrophoneActivity() == MicrophoneQuiet);
        running = 1;
        transport = kAudioDeviceTransportTypeBluetooth; assert(OtherMicrophoneActivity() == MicrophoneActive);
        transport = kAudioDeviceTransportTypeUSB; assert(OtherMicrophoneActivity() == MicrophoneActive);
        transport = kAudioDeviceTransportTypeVirtual; assert(OtherMicrophoneActivity() == MicrophoneQuiet);
        transport = kAudioDeviceTransportTypeAggregate; assert(OtherMicrophoneActivity() == MicrophoneQuiet);
        hasSubdevice = YES; assert(OtherMicrophoneActivity() == MicrophoneActive);
        inputStreams = 0; assert(OtherMicrophoneActivity() == MicrophoneQuiet);
        processListAvailable = NO; assert(OtherMicrophoneActivity() == MicrophoneUnknown);
        assert(SameHeadsetUID(@"AA:BB:CC:11:22:33:output", @"aa-bb-cc-11-22-33:hfp"));
        assert(!SameHeadsetUID(@"AA:BB:CC:11:22:33:output", @"aa-bb-cc-11-22-34:hfp"));
        assert(!SameHeadsetUID(nil, nil));
    }
}
