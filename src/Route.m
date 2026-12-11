#import "Route.h"
#import <IOBluetooth/IOBluetooth.h>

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

IOBluetoothDevice *PairedOutput(AudioObjectID device) {
    if (OutputTransport(device) != kAudioDeviceTransportTypeBluetooth) return nil;
    NSString *uid = [StringProperty(device, kAudioDevicePropertyDeviceUID).uppercaseString
                     stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    NSString *name = DeviceName(device);
    IOBluetoothDevice *byName = nil;
    NSUInteger matches = 0;
    for (IOBluetoothDevice *paired in [IOBluetoothDevice pairedDevices]) {
        if (!paired.isConnected) continue;
        NSString *address = [paired.addressString.uppercaseString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
        if (address.length && [uid hasPrefix:address]) return paired;
        if (name.length && [paired.name isEqualToString:name]) {
            byName = paired;
            matches++;
        }
    }
    return matches == 1 ? byName : nil;
}

NSString *OutputUID(AudioObjectID device) {
    return StringProperty(device, kAudioDevicePropertyDeviceUID);
}

BOOL RestoreRoute(AudioObjectPropertySelector selector, NSString *uid) {
    if (!uid.length) return NO;
    AudioObjectID current = DefaultDevice(selector);
    if ([OutputUID(current) isEqual:uid]) return YES;
    // Leave an explicitly selected external output alone.
    if (current && OutputTransport(current) != kAudioDeviceTransportTypeBuiltIn) return NO;
    CFStringRef key = (__bridge CFStringRef)uid;
    AudioObjectPropertyAddress prop = {kAudioHardwarePropertyTranslateUIDToDevice,
                                      kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioObjectID target = 0;
    UInt32 size = sizeof(target);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &prop, sizeof(key), &key, &size, &target) != noErr || !target)
        return NO;
    prop.mSelector = selector;
    return AudioObjectSetPropertyData(kAudioObjectSystemObject, &prop, 0, NULL, size, &target) == noErr;
}

static NSData *Objects(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress property = {selector, scope, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &property, 0, NULL, &size) != noErr || !size) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (AudioObjectGetPropertyData(object, &property, 0, NULL, &size, data.mutableBytes) != noErr) return nil;
    data.length = size;
    return data;
}

BOOL HeadsetMicInUse(AudioObjectID output) {
    if (OutputTransport(output) != kAudioDeviceTransportTypeBluetooth) return NO;
    IOBluetoothDevice *paired = PairedOutput(output);
    NSString *address = [paired.addressString.uppercaseString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    if (!address.length) return NO;
    NSData *processes = Objects(kAudioObjectSystemObject, kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal);
    const AudioObjectID *process = processes.bytes;
    for (NSUInteger i = 0; i < processes.length / sizeof(*process); i++) {
        UInt32 active = 0;
        if (!Read(process[i], kAudioProcessPropertyIsRunningInput, &active, sizeof(active)) || !active) continue;
        NSData *inputs = Objects(process[i], kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput);
        const AudioObjectID *input = inputs.bytes;
        for (NSUInteger j = 0; j < inputs.length / sizeof(*input); j++) {
            if (OutputTransport(input[j]) != kAudioDeviceTransportTypeBluetooth) continue;
            NSString *uid = [OutputUID(input[j]).uppercaseString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
            if ([uid hasPrefix:address] || input[j] == output) return YES;
        }
    }
    return NO;
}
