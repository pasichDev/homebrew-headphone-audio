#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
@class IOBluetoothDevice;

AudioObjectID DefaultOutput(void);
UInt32 OutputTransport(AudioObjectID device);
NSString *DeviceName(AudioObjectID device);
Float64 OutputRate(AudioObjectID device);
IOBluetoothDevice *PairedOutput(AudioObjectID device);
NSString *OutputUID(AudioObjectID device);
AudioObjectID DefaultDevice(AudioObjectPropertySelector selector);
BOOL RestoreRoute(AudioObjectPropertySelector selector, NSString *uid);
typedef NS_ENUM(NSInteger, MicrophoneActivity) {
    MicrophoneUnknown, MicrophoneQuiet, MicrophoneActive
};
MicrophoneActivity OtherMicrophoneActivity(void);
BOOL SameHeadsetUID(NSString *first, NSString *second);
NSString *BluetoothAddressForUID(NSString *uid);
