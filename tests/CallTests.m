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
#define OutputTransport StubTransport
#define OutputUID StubUID
#define DeviceName StubName
#define PairedOutput StubPair
#define OtherMicrophoneActivity StubMic
#define RestoreRoute StubRestore
#define main HeadphoneMain
#import "ResonoAppDelegate.m"
#undef main
#include <assert.h>

static AudioObjectID selected;
static BOOL visible;
static int restoreCalls, pairCalls;
static MicrophoneActivity activity = MicrophoneActive;
AudioObjectID StubDefaultOutput(void) { return selected; }
UInt32 StubTransport(AudioObjectID d) { return d == 1 ? kAudioDeviceTransportTypeBuiltIn : d ? kAudioDeviceTransportTypeBluetooth : 0; }
NSString *StubUID(AudioObjectID d) { return d == 1 ? @"speakers" : d == 2 ? @"AA-BB-CC-DD-EE-01:output" : d == 3 ? @"headset-B" : d == 4 ? @"AA-BB-CC-DD-EE-01:hfp" : nil; }
NSString *StubName(AudioObjectID d) { return StubUID(d); }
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
BOOL StubRestore(AudioObjectPropertySelector s, NSString *uid) { restoreCalls++; return NO; }

@interface ControllerCheck : ResonoAppDelegate
@property NSString *automaticUID;
@end
@implementation ControllerCheck
- (BOOL)automaticForOutput:(NSString *)uid { return [uid isEqual:self.automaticUID]; }
- (void)rememberOutput:(NSString *)uid enabled:(BOOL)enabled { self.automaticUID = enabled ? uid : nil; }
@end

@interface PanelCheck : NSObject
@property(copy) NSString *device, *status, *action;
@property BOOL enabled, graph;
@end
@implementation PanelCheck
- (BOOL)detailsExpanded { return NO; }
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
        [app setValue:StubUID(2) forKey:@"returnUID"];
        [app setValue:@{@(kAudioHardwarePropertyDefaultSystemOutputDevice):StubUID(2), @(kAudioHardwarePropertyDefaultInputDevice):StubUID(2)} forKey:@"savedRoutes"];
        selected = 3;
        app.automaticUID = @"headset-B";
        [app tick:nil];
        assert(![app valueForKey:@"returnUID"] && restoreCalls == 0);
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
        [app setValue:@{} forKey:@"savedRoutes"];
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
            [retry retryAfterLoss];
            NSTimeInterval wait = [[retry valueForKey:@"retryAfter"] timeIntervalSinceNow];
            assert(wait > (2 << count) - 1 && wait <= (2 << count));
            [retry setValue:nil forKey:@"retryAfter"];
        }
        [retry retryAfterLoss];
        assert(![retry valueForKey:@"retryAfter"]);
        [retry setValue:@2 forKey:@"retryCount"];
        [retry setValue:nil forKey:@"source"];
        [retry retryAfterLoss];
        selected = 3;
        [retry tick:nil];
        assert(![retry valueForKey:@"retryAfter"] && ![[retry valueForKey:@"retryCount"] unsignedIntegerValue]);
        selected = 2;
        [retry setValue:@YES forKey:@"nativeFallback"];
        NSString *suite = [@"HeadphoneAudio.CallTests." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        ResonoPlaybackSettings *settings = [[ResonoPlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"AA-BB-CC-DD-EE-01"];
        id aac = [A2DPCodec remoteCodecForElement:[A2DPCodec codecWithID:CodecIDAAC].fullCapabilityElement];
        [settings rememberCapabilities:@[aac]];
        assert([settings selectCodec:CodecIDAAC]);
        [retry setValue:settings forKey:@"profile"];
        [retry setValue:@"AA-BB-CC-DD-EE-01" forKey:@"profileAddress"];
        int before = musicStarts;
        retry.automaticUID = nil;
        [retry applyCodecSelection:settings];
        assert(musicStarts == before);
        retry.automaticUID = StubUID(2);
        [retry applyCodecSelection:settings];
        assert(musicStarts == before + 1);
        [retry ended:0];
        [defaults removePersistentDomainForName:suite];
        puts("PASS disconnected panel, delayed pair, call deferral, unplug, timeout, cancel, alternate route and wake");
    }
}
