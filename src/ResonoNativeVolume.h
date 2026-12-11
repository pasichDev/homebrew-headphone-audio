#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>

// Native macOS playback. Both calls require a usable volume control on this exact
// currently selected Bluetooth output. Reads have no side effects.
BOOL ResonoReadNativeVolume(AudioObjectID device, double *level);
BOOL ResonoSetNativeVolume(AudioObjectID device, double level);
