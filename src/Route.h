#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
@class IOBluetoothDevice;

AudioObjectID DefaultOutput(void);
UInt32 OutputTransport(AudioObjectID device);
NSString *DeviceName(AudioObjectID device);
Float64 OutputRate(AudioObjectID device);
IOBluetoothDevice *PairedOutput(AudioObjectID device);
NSString *OutputUID(AudioObjectID device);
// Whether macOS still publishes an audio device with this UID.
BOOL DevicePresent(NSString *uid);
AudioObjectID DefaultDevice(AudioObjectPropertySelector selector);
// replaceableUID names the device macOS itself fell back to during the session, if any.
BOOL RestoreRoute(AudioObjectPropertySelector selector, NSString *uid, NSString *replaceableUID);
typedef NS_ENUM(NSInteger, MicrophoneActivity) {
    MicrophoneUnknown, MicrophoneQuiet, MicrophoneActive
};
MicrophoneActivity OtherMicrophoneActivity(void);
BOOL SameHeadsetUID(NSString *first, NSString *second);
NSString *BluetoothAddressForUID(NSString *uid);
