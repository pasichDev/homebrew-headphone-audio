#import "Route.h"
#import <IOBluetooth/IOBluetooth.h>
#include <unistd.h>

static BOOL Read(AudioObjectID object, AudioObjectPropertySelector selector, void *data, UInt32 size) {
    AudioObjectPropertyAddress property = {selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    return object && AudioObjectGetPropertyData(object, &property, 0, NULL, &size, data) == noErr;
}

AudioObjectID DefaultDevice(AudioObjectPropertySelector selector) {
    AudioObjectID device = kAudioObjectUnknown;
    Read(kAudioObjectSystemObject, selector, &device, sizeof(device));
    return device;
}

AudioObjectID DefaultOutput(void) { return DefaultDevice(kAudioHardwarePropertyDefaultOutputDevice); }

UInt32 OutputTransport(AudioObjectID device) {
    UInt32 type = 0;
    Read(device, kAudioDevicePropertyTransportType, &type, sizeof(type));
    return type;
}

Float64 OutputRate(AudioObjectID device) {
    Float64 rate = 0;
    Read(device, kAudioDevicePropertyNominalSampleRate, &rate, sizeof(rate));
    return rate;
}

static NSString *StringProperty(AudioObjectID device, AudioObjectPropertySelector property) {
    CFStringRef value = NULL;
    if (!Read(device, property, &value, sizeof(value))) return nil;
    return CFBridgingRelease(value);
}

NSString *DeviceName(AudioObjectID device) {
    return StringProperty(device, kAudioObjectPropertyName);
}

static BOOL AddressFromUID(NSString *uid, BluetoothDeviceAddress *address) {
    NSString *normalized = [uid.uppercaseString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    return normalized.length >= 17 &&
        IOBluetoothNSStringToDeviceAddress([normalized substringToIndex:17], address) == kIOReturnSuccess;
}

BOOL SameHeadsetUID(NSString *first, NSString *second) {
    if ([first isEqual:second]) return YES;
    BluetoothDeviceAddress a, b;
    return AddressFromUID(first, &a) && AddressFromUID(second, &b) && memcmp(&a, &b, sizeof(a)) == 0;
}

NSString *BluetoothAddressForUID(NSString *uid) {
    BluetoothDeviceAddress address;
    return AddressFromUID(uid, &address) ? IOBluetoothNSStringFromDeviceAddress(&address) : nil;
}

static IOBluetoothDevice *ConnectedPair(NSString *uid, NSString *name, NSArray<IOBluetoothDevice *> *devices) {
    BluetoothDeviceAddress parsed;
    BOOL hasAddress = AddressFromUID(uid, &parsed);
    IOBluetoothDevice *byName = nil;
    NSUInteger matches = 0;
    for (IOBluetoothDevice *paired in devices) {
        if (!paired.isConnected) continue;
        if (hasAddress) {
            const BluetoothDeviceAddress *address = paired.getAddress;
            if (address && memcmp(address, &parsed, sizeof(parsed)) == 0) return paired;
        } else if (name.length && [paired.name isEqualToString:name]) {
            byName = paired;
            matches++;
        }
    }
    return matches == 1 ? byName : nil;
}

IOBluetoothDevice *PairedOutput(AudioObjectID device) {
    if (OutputTransport(device) != kAudioDeviceTransportTypeBluetooth) return nil;
    return ConnectedPair(OutputUID(device), DeviceName(device), [IOBluetoothDevice pairedDevices]);
}

NSString *OutputUID(AudioObjectID device) {
    return StringProperty(device, kAudioDevicePropertyDeviceUID);
}

static AudioObjectID DeviceForUID(NSString *uid) {
    CFStringRef key = (__bridge CFStringRef)uid;
    AudioObjectPropertyAddress prop = {kAudioHardwarePropertyTranslateUIDToDevice,
                                      kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioObjectID target = kAudioObjectUnknown;
    UInt32 size = sizeof(target);
    if (!uid.length || AudioObjectGetPropertyData(kAudioObjectSystemObject, &prop, sizeof(key), &key, &size, &target) != noErr)
        return kAudioObjectUnknown;
    return target;
}

BOOL DevicePresent(NSString *uid) { return DeviceForUID(uid) != kAudioObjectUnknown; }

BOOL RestoreRoute(AudioObjectPropertySelector selector, NSString *uid, NSString *replaceableUID) {
    if (!uid.length) return NO;
    AudioObjectID current = DefaultDevice(selector);
    NSString *currentUID = OutputUID(current);
    if (SameHeadsetUID(currentUID, uid)) return YES;
    // Leave an explicitly selected external output alone.
    if (current && OutputTransport(current) != kAudioDeviceTransportTypeBuiltIn &&
        !(replaceableUID && [currentUID isEqual:replaceableUID])) return NO;
    AudioObjectID target = DeviceForUID(uid);
    if (!target) return NO;
    AudioObjectPropertyAddress prop = {selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    if (AudioObjectSetPropertyData(kAudioObjectSystemObject, &prop, 0, NULL, sizeof(target), &target) != noErr) return NO;
    return SameHeadsetUID(OutputUID(DefaultDevice(selector)), uid);
}

static NSData *Objects(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress property = {selector, scope, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &property, 0, NULL, &size) != noErr) return nil;
    if (!size) return [NSData data];
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (AudioObjectGetPropertyData(object, &property, 0, NULL, &size, data.mutableBytes) != noErr) return nil;
    data.length = size;
    return data;
}

// The Bluetooth music session can temporarily hide the headset mic. A call may
// start on the built-in or USB mic before macOS regains the headset profile.
static BOOL PhysicalInput(AudioObjectID device) {
    UInt32 transport = OutputTransport(device);
    if (!transport || transport == kAudioDeviceTransportTypeVirtual ||
        transport == kAudioDeviceTransportTypeAggregate || transport == kAudioDeviceTransportTypeAutoAggregate) return NO;
    AudioObjectPropertyAddress streams = {kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput,
                                           kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    return AudioObjectGetPropertyDataSize(device, &streams, 0, NULL, &size) == noErr && size > 0;
}

MicrophoneActivity OtherMicrophoneActivity(void) {
    NSData *processes = Objects(kAudioObjectSystemObject, kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal);
    if (!processes) return MicrophoneUnknown;
    MicrophoneActivity activity = MicrophoneQuiet;
    const AudioObjectID *process = processes.bytes;
    for (NSUInteger i = 0; i < processes.length / sizeof(*process); i++) {
        UInt32 running = 0;
        if (!Read(process[i], kAudioProcessPropertyIsRunningInput, &running, sizeof(running))) {
            activity = MicrophoneUnknown;
            continue;
        }
        if (!running) continue;
        pid_t pid = 0;
        if (!Read(process[i], kAudioProcessPropertyPID, &pid, sizeof(pid))) { activity = MicrophoneUnknown; continue; }
        if (pid == getpid()) continue;
        NSData *inputs = Objects(process[i], kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput);
        if (!inputs) { activity = MicrophoneUnknown; continue; }
        const AudioObjectID *devices = inputs.bytes;
        for (NSUInteger j = 0; j < inputs.length / sizeof(*devices); j++) {
            if (PhysicalInput(devices[j])) return MicrophoneActive;
            UInt32 transport = OutputTransport(devices[j]);
            if (transport != kAudioDeviceTransportTypeAggregate && transport != kAudioDeviceTransportTypeAutoAggregate) continue;
            NSData *subdevices = Objects(devices[j], kAudioAggregateDevicePropertyActiveSubDeviceList, kAudioObjectPropertyScopeGlobal);
            if (!subdevices) { activity = MicrophoneUnknown; continue; }
            const AudioObjectID *parts = subdevices.bytes;
            for (NSUInteger k = 0; k < subdevices.length / sizeof(*parts); k++)
                if (PhysicalInput(parts[k])) return MicrophoneActive;
        }
    }
    return activity;
}
