#import "A2DPSource.h"
static int musicStarts;
@interface TestMusicSession : A2DPSource
@end
@implementation TestMusicSession
- (void)start { musicStarts++; }
- (void)stopWithReason:(NSString *)reason exitCode:(int)code {}
@end

#define A2DPSource TestMusicSession
#define DefaultDevice StubDefaultDevice
#define Liberty5HasControlService StubControlService
#define DefaultOutput StubDefaultOutput
#define ResonoReadNativeVolume StubReadNativeVolume
#define ResonoSetNativeVolume StubSetNativeVolume
#define OutputTransport StubTransport
#define OutputUID StubUID
#define DeviceName StubName
#define PairedOutput StubPair
#define OtherMicrophoneActivity StubMic
#define RestoreRoute StubRestore
#define DevicePresent StubPresent
#define main HeadphoneMain
#import "ResonoRouteReturn.m"
#import "ResonoAppDelegate.m"
#undef main
#include <assert.h>

static AudioObjectID selected;
static BOOL visible;
static BOOL nativeWritable;
static double nativeLevel;
static int nativeChanges;
static int restoreCalls, pairCalls;
static MicrophoneActivity activity = MicrophoneActive;
AudioObjectID StubDefaultOutput(void) { return selected; }
UInt32 StubTransport(AudioObjectID d) { return d == 1 ? kAudioDeviceTransportTypeBuiltIn : d == 5 ? kAudioDeviceTransportTypeBluetoothLE : d ? kAudioDeviceTransportTypeBluetooth : 0; }
BOOL StubReadNativeVolume(AudioObjectID d, double *level) {
    if (!nativeWritable || d != selected || d == 1) return NO;
    *level = nativeLevel;
    return YES;
}
BOOL StubSetNativeVolume(AudioObjectID d, double level) {
    if (!nativeWritable || d != selected || d == 1) return NO;
    nativeLevel = level;
    nativeChanges++;
    return YES;
}
NSString *StubUID(AudioObjectID d) { return d == 1 ? @"speakers" : d == 2 ? @"AA-BB-CC-DD-EE-01:output" : d == 3 ? @"headset-B" : d == 4 ? @"AA-BB-CC-DD-EE-01:hfp" : d == 6 ? @"AA-BB-CC-DD-EE-02:output" : nil; }
NSString *StubName(AudioObjectID d) { return d == 6 ? @"Second pair" : StubUID(d); }
@interface HeadsetStub : NSObject
@end
@implementation HeadsetStub
- (NSString *)name { return @"Test headset"; }
- (NSString *)addressString { return @"AA-BB-CC-DD-EE-01"; }
@end
IOBluetoothDevice *StubPair(AudioObjectID d) { pairCalls++; return visible && d ? (id)[HeadsetStub new] : nil; }
AudioObjectID StubDefaultDevice(AudioObjectPropertySelector selector) { return selected; }
BOOL StubControlService(IOBluetoothDevice *headphones) { return NO; }
MicrophoneActivity StubMic(void) { return activity; }
static NSString *restoreReplaceable;
static BOOL headsetPresent = YES;
BOOL StubPresent(NSString *uid) { return headsetPresent; }
BOOL StubRestore(AudioObjectPropertySelector s, NSString *uid, NSString *replaceable) {
    restoreCalls++;
    restoreReplaceable = replaceable;
    return NO;
}

@interface ControllerCheck : ResonoAppDelegate
@property NSString *automaticUID;
@property NSUserDefaults *testDefaults;
@end
@implementation ControllerCheck
- (NSUserDefaults *)profileDefaults { return self.testDefaults ?: [super profileDefaults]; }
- (BOOL)automaticForOutput:(NSString *)uid { return [uid isEqual:self.automaticUID]; }
- (void)rememberOutput:(NSString *)uid enabled:(BOOL)enabled { self.automaticUID = enabled ? uid : nil; }
@end

@interface PanelCheck : NSObject
@property(copy) NSString *device, *status, *action;
@property BOOL enabled, graph;
@property double volume;
@property BOOL volumeEnabled;
@property BOOL trackingVolume;
@property BOOL detailsExpanded, video, editable;
@property double frequency, gain, q;
@end
@implementation PanelCheck
- (void)showDetailsWithCapabilities:(NSArray *)caps health:(NSArray *)health hint:(NSString *)hint {}
- (void)showDSPWithVideo:(BOOL)video frequency:(double)hz gain:(double)gain q:(double)q editable:(BOOL)editable {
    self.video = video; self.frequency = hz; self.gain = gain; self.q = q; self.editable = editable;
}
- (void)showBattery:(ResonoBatterySnapshot *)state overall:(NSInteger)percent volume:(double)level canChangeVolume:(BOOL)enabled {
    self.volume = level; self.volumeEnabled = enabled;
}
- (NSSize)preferredContentSize { return NSMakeSize(352,200); }
- (void)showDevice:(NSString *)d status:(NSString *)s action:(NSString *)a enabled:(BOOL)e
    streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps trace:(const HABitrateTrace *)trace time:(double)time {
    self.device = d; self.status = s; self.action = a; self.enabled = e; self.graph = streaming || paused;
}
@end

@interface FakeSource : NSObject
@end
@implementation FakeSource
- (void)stopWithReason:(NSString *)reason exitCode:(int)code {}
- (double)recentKbps { return 0; }
@end

int main(void) {
    @autoreleasepool {
        ControllerCheck *app = [ControllerCheck new];
        PanelCheck *panel = [PanelCheck new];
        [app setValue:panel forKey:@"panel"];
        selected = 1;
        [app setValue:@"LDAC · 48 kHz" forKey:@"message"];
        [app refreshPanel:YES];
        assert([panel.action isEqual:NSLocalizedString(@"Open Sound Settings", nil)] && panel.enabled && !panel.graph);
        assert([panel.device isEqual:NSLocalizedString(@"Select your headphones", nil)] && ![panel.status containsString:@"LDAC"]);
        app.automaticUID = StubUID(2);
        selected = 2;
        [app tick:nil];
        NSDate *deadline = [app valueForKey:@"pairingDeadline"];
        assert(deadline && pairCalls == 1);
        [app tick:nil];
        assert(deadline == [app valueForKey:@"pairingDeadline"] && pairCalls == 2);
        visible = YES;
        [app tick:nil];
        assert(![app valueForKey:@"pairingDeadline"] && [[app valueForKey:@"callUID"] isEqual:StubUID(2)]);
        [app refreshPanel:YES];
        assert([panel.action isEqual:NSLocalizedString(@"Cancel waiting", nil)]);
        selected = 1;
        [app tick:nil];
        assert(![app valueForKey:@"callUID"]);
        visible = NO;
        selected = 2;
        [app tick:nil];
        [app setValue:NSDate.distantPast forKey:@"pairingDeadline"];
        [app tick:nil];
        assert(![app valueForKey:@"pairingDeadline"]);
        int attempts = pairCalls;
        [app tick:nil]; assert(attempts == pairCalls);
        [app toggle:nil]; assert([app valueForKey:@"pairingDeadline"]);
        [app toggle:nil]; assert(![app valueForKey:@"pairingDeadline"] && !app.automaticUID);
        [app setValue:StubUID(2) forKeyPath:@"routes.returnUID"];
        [app setValue:@{@(kAudioHardwarePropertyDefaultSystemOutputDevice):StubUID(2), @(kAudioHardwarePropertyDefaultInputDevice):StubUID(2)} forKeyPath:@"routes.savedRoutes"];
        selected = 3;
        app.automaticUID = @"headset-B";
        [app tick:nil];
        assert(![app valueForKeyPath:@"routes.returnUID"] && restoreCalls == 0);
        [app tick:nil]; assert([app valueForKey:@"pairingDeadline"]);
        selected = 0;
        [app tick:nil]; assert(![app valueForKey:@"pairingDeadline"]);
        [app willSleep:nil];
        selected = 3;
        attempts = pairCalls;
        [app tick:nil]; assert(pairCalls == attempts);
        [app didWake:nil]; assert(pairCalls == attempts + 1);
        // Audio is currently captured from the built-in output while our A2DP session owns the headset.
        selected = 1;
        [app setValue:nil forKey:@"pairingDeadline"];
        [app setValue:StubUID(2) forKey:@"uid"];
        [app setValue:[FakeSource new] forKey:@"source"];
        [app tick:nil];
        assert([[app valueForKey:@"callUID"] isEqual:StubUID(2)] && [[app valueForKey:@"stopping"] boolValue]);
        [app ended:0];
        selected = 4;
        [app setValue:@{} forKeyPath:@"routes.savedRoutes"];
        [app tick:nil]; [app tick:nil];
        assert([[app valueForKey:@"callUID"] isEqual:StubUID(2)]);
        activity = MicrophoneQuiet;
        [app tick:nil]; assert([[app valueForKey:@"callQuietSince"] doubleValue] > 0);
        activity = MicrophoneUnknown;
        [app tick:nil]; assert([[app valueForKey:@"callQuietSince"] doubleValue] == 0);
        activity = MicrophoneQuiet;
        [app tick:nil];
        activity = MicrophoneActive;
        [app tick:nil]; assert([[app valueForKey:@"callQuietSince"] doubleValue] == 0);
        activity = MicrophoneQuiet;
        [app tick:nil];
        [app setValue:@(NSProcessInfo.processInfo.systemUptime - 4) forKey:@"callQuietSince"];
        visible = YES;
        [app tick:nil];
        assert(musicStarts == 1 && [app valueForKey:@"source"] && ![app valueForKey:@"callUID"]);
        [app ended:0];
        ControllerCheck *controls = [ControllerCheck new];
        [controls setValue:panel forKey:@"panel"];
        [controls setValue:StubUID(2) forKey:@"offerUID"];
        [controls setValue:[NSObject new] forKey:@"noiseRequest"];
        selected = 2;
        [controls refreshPanel:YES];
        assert(!panel.enabled);
        [controls toggle:nil];
        [controls enableHeadset];
        assert(![controls valueForKey:@"settingRequest"] && ![controls valueForKey:@"requestedUID"]);
        ControllerCheck *retry = [ControllerCheck new];
        retry.automaticUID = StubUID(2);
        selected = 2;
        [retry setValue:StubUID(2) forKey:@"uid"];
        for (int count = 0; count < 3; count++) {
            [[retry valueForKey:@"retry"] scheduleAfterLossOf:[retry valueForKey:@"uid"]];
            NSTimeInterval wait = [[retry valueForKeyPath:@"retry.retryAfter"] timeIntervalSinceNow];
            assert(wait > (2 << count) - 1 && wait <= (2 << count));
            [retry setValue:nil forKeyPath:@"retry.retryAfter"];
        }
        [[retry valueForKey:@"retry"] scheduleAfterLossOf:[retry valueForKey:@"uid"]];
        assert(![retry valueForKeyPath:@"retry.retryAfter"]);
        [retry setValue:@2 forKeyPath:@"retry.retryCount"];
        [retry setValue:nil forKey:@"source"];
        [[retry valueForKey:@"retry"] scheduleAfterLossOf:[retry valueForKey:@"uid"]];
        selected = 3;
        [retry tick:nil];
        assert(![retry valueForKeyPath:@"retry.retryAfter"] && ![[retry valueForKeyPath:@"retry.retryCount"] unsignedIntegerValue]);
        selected = 2;
        [retry setValue:@YES forKey:@"nativeFallback"];
        NSString *suite = [@"HeadphoneAudio.CallTests." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        ResonoPlaybackSettings *settings = [[ResonoPlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"AA-BB-CC-DD-EE-01"];
        id aac = [A2DPCodec remoteCodecForElement:[A2DPCodec codecWithID:CodecIDAAC].fullCapabilityElement];
        [settings rememberCapabilities:@[aac]];
        assert([settings selectCodec:CodecIDAAC]);
        [retry setValue:settings forKey:@"profile"];
        int before = musicStarts;
        retry.automaticUID = nil;
        [retry applyCodecSelection:settings];
        assert(musicStarts == before);
        retry.automaticUID = StubUID(2);
        [retry applyCodecSelection:settings];
        assert(musicStarts == before + 1);
        [retry ended:0];
        ControllerCheck *cycling = [ControllerCheck new];
        [cycling setValue:settings forKey:@"profile"];
        [cycling setValue:panel forKey:@"panel"];
        [cycling start];
        [cycling setValue:@(LinkStatusStreaming) forKey:@"linkStatus"];
        [cycling refreshPanel:YES];
        [cycling changePanelVolume:0.17];
        A2DPSource *original = [cycling valueForKey:@"source"];
        assert(original && fabs(original.playbackGain - 0.17) < 0.00001);
        assert([settings.preferredVolume isEqual:@0.17]); // Persist before teardown or any AVRCP acknowledgement.
        [cycling ended:0];
        [cycling setValue:nil forKeyPath:@"routes.returnUID"];
        [cycling start];
        A2DPSource *replacement = [cycling valueForKey:@"source"];
        assert(replacement && original != replacement && fabs(replacement.playbackGain - 0.17) < 0.00001);
        [cycling ended:0];
        [cycling setValue:nil forKeyPath:@"routes.returnUID"];
        nativeWritable = YES;
        nativeLevel = 0.25;
        [cycling refreshPanel:YES];
        assert(panel.volume == 0.25);
        [cycling changePanelVolume:0.5];
        assert(nativeChanges == 1 && nativeLevel == 0.5);
        selected = 5; // Switching from Classic to LE in the middle of a drag.
        panel.trackingVolume = YES;
        [cycling refreshPanel:YES];
        [cycling changePanelVolume:0.75];
        assert(nativeChanges == 1);
        panel.trackingVolume = NO;
        [cycling refreshPanel:YES];
        [cycling changePanelVolume:0.75];
        assert(nativeChanges == 2 && nativeLevel == 0.75);
        selected = 1;
        panel.detailsExpanded = YES;
        [cycling refreshPanel:YES];
        assert([panel.device isEqual:@"Test headset"] && [panel.status containsString:@"Saved"]);
        assert(panel.editable && panel.volume == 0.5 && !panel.graph);
        [cycling changePanelVolume:0]; // An offline control cannot write to the speakers or the saved level.
        [cycling changeVideo:YES band:(HAEQBand){200, 3, 1.5}];
        [cycling refreshPanel:YES];
        assert(nativeChanges == 2 && panel.volume == 0.5 && !panel.volumeEnabled && panel.video && panel.frequency == 200 && panel.gain == 3);
        ControllerCheck *relaunched = [ControllerCheck new];
        [relaunched setValue:[ResonoPlaybackSettings lastProfileWithDefaults:defaults] forKey:@"profile"];
        [relaunched setValue:panel forKey:@"panel"];
        [relaunched refreshPanel:YES];
        assert(panel.volume == 0.5 && !panel.volumeEnabled && panel.video && panel.q == 1.5 && [panel.device isEqual:@"Test headset"]);
        selected = 2;
        visible = NO; // HAL announces a Bluetooth output before the pair can be identified.
        [relaunched refreshPanel:YES];
        assert(!panel.editable && ![[relaunched displayedProfile] isEqual:settings]);
        visible = YES;
        [relaunched start];
        A2DPSource *reconnected = [relaunched valueForKey:@"source"];
        assert(reconnected && reconnected.videoMode && reconnected.equalizerBand.frequencyHz == 200 && reconnected.playbackGain == 0.5);
        assert([reconnected.options.preferredCodec isEqual:CodecIDAAC]);
        [relaunched ended:0];
        ControllerCheck *systemAudio = [ControllerCheck new];
        systemAudio.testDefaults = defaults;
        selected = 6;
        [systemAudio tick:nil]; // Native playback on a different device with the panel closed.
        selected = 1;
        [systemAudio tick:nil];
        ResonoPlaybackSettings *saved = [ResonoPlaybackSettings lastProfileWithDefaults:defaults];
        assert([saved.deviceAddress isEqual:@"AA-BB-CC-DD-EE-02"] && [saved.displayName isEqual:@"Second pair"]);
        assert(!saved.preferredVolume && !saved.videoMode && settings.videoMode);
        // macOS moves the output to an external device once the session takes the headset.
        ControllerCheck *docked = [ControllerCheck new];
        docked.testDefaults = defaults;
        activity = MicrophoneQuiet;
        visible = YES;
        selected = 2;
        [docked start];
        assert([docked valueForKey:@"source"]);
        headsetPresent = NO;
        selected = 3;
        [docked tick:nil];
        assert([docked valueForKey:@"source"] && ![[docked valueForKey:@"stopping"] boolValue]);
        [docked ended:0];
        int restoresBefore = restoreCalls;
        restoreReplaceable = nil;
        [docked tick:nil];
        assert(restoreCalls > restoresBefore && [restoreReplaceable isEqual:StubUID(3)] && ![[docked valueForKeyPath:@"routes.routeChanged"] boolValue]);
        // A change made while macOS still publishes the headset is the user's choice.
        ControllerCheck *chosen = [ControllerCheck new];
        chosen.testDefaults = defaults;
        headsetPresent = YES;
        selected = 2;
        [chosen start];
        selected = 3;
        [chosen tick:nil];
        assert([[chosen valueForKey:@"stopping"] boolValue] && [[chosen valueForKeyPath:@"routes.routeChanged"] boolValue]);
        [defaults removePersistentDomainForName:suite];
        puts("PASS disconnected panel, delayed pair, call deferral, unplug, timeout, cancel, alternate route and wake");
    }
}
