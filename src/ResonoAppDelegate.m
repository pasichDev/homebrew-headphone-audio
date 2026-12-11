#import <AppKit/AppKit.h>
#import <IOBluetooth/IOBluetooth.h>
#import "A2DPSource.h"
#import "BBLog.h"
#import "ResonoOutputVolume.h"
#import "ResonoNativeVolume.h"
#import "ResonoBatteryMonitor.h"
#include <math.h>
#import "PCMSource.h"
#import "Route.h"
#import "CodecCheck.h"
#import "ResonoPlaybackPanel.h"
#import "ResonoSessionWindow.h"
#import "ResonoDiagnostics.h"
#import "ResonoAppMenu.h"
#import "ResonoPlaybackSettings.h"
#import "ResonoRetryPolicy.h"
#import "ResonoRouteReturn.h"

#import "VirtualDeviceKeepAlive.h"
#import "AvrcpController.h"

#define ExtraText(key) NSLocalizedStringFromTable(key, @"AppMenu", nil)

// What the app is doing with the selected pair. Derived from the fields below, in the order tick: serves them.
typedef NS_ENUM(NSInteger, ResonoPhase) {
    ResonoPhaseSystemAudio,       // macOS plays. Nothing is pending.
    ResonoPhasePairingWait,       // Core Audio selected the output before IOBluetooth reported the pair.
    ResonoPhaseCallWait,          // A microphone is in use. Music resumes when it is released.
    ResonoPhaseRetryWait,         // A reconnect attempt is scheduled after a lost link.
    ResonoPhaseHeadsetSetting,    // A Liberty 5 setting request is in flight.
    ResonoPhaseSettingReconnect,  // The headset is reconnecting after the LDAC setting changed.
    ResonoPhaseSession,           // The engine owns the headset.
    ResonoPhaseStopping,          // The engine is handing the headset back.
    ResonoPhaseReturning          // The default routes are going back to the headset.
};

@interface ResonoAppDelegate : NSObject <NSApplicationDelegate, NSPopoverDelegate>
@property BOOL trial;
@property BOOL enableLiberty;
@end

@implementation ResonoAppDelegate {
    NSStatusItem *_item;
    NSPopover *_popover;
    ResonoPlaybackPanel *_panel;
    ResonoSessionWindow *_window;
    ResonoDiagnostics *_diagnostics;
    ResonoAppMenu *_appMenu;
    ResonoPlaybackSettings *_profile;
    __weak ResonoPlaybackSettings *_detailsProfile;
    IOBluetoothDevice *_sessionDevice;
    ResonoLiberty5Request *_noiseRequest;
    NSInteger _battery;
    ResonoBatteryMonitor *_batteryMonitor;
    NSString *_pendingCodecUID, *_requestedUID;
    ResonoRetryPolicy *_retry;
    ResonoRouteReturn *_routes;
    HABitrateTrace _trace;
    LinkStatus _linkStatus;
    BOOL _sleeping, _resumeWake;
    NSString *_callUID;
    NSTimer *_timer;
    AudioObjectPropertyListenerBlock _routeListener;
    NSTimeInterval _callQuietSince;
    A2DPSource *_source;
    ResonoOutputVolume *_volume;
    __weak ResonoOutputVolume *_panelVolume;
    AudioObjectID _nativeVolumeDevice;
    ResonoLiberty5Request *_settingRequest;
    NSString *_offerUID, *_settingUID, *_deviceName, *_uid, *_message, *_lastRoute;
    NSDate *_settingReady, *_settingDeadline, *_pairingDeadline, *_deadline, *_trialEnd;
    BOOL _settingAttempted, _stopping, _quitting, _trialStream, _nativeFallback;
    id _activity;
}

- (instancetype)init {
    if ((self = [super init])) {
        _retry = [ResonoRetryPolicy new];
        _routes = [ResonoRouteReturn new];
    }
    return self;
}

- (ResonoPhase)phase {
    if (_settingUID) return ResonoPhaseSettingReconnect;
    if (_routes.returnUID) return ResonoPhaseReturning;
    if (_source) return _stopping ? ResonoPhaseStopping : ResonoPhaseSession;
    if (_settingRequest) return ResonoPhaseHeadsetSetting;
    if (_callUID) return ResonoPhaseCallWait;
    if (_retry.waiting) return ResonoPhaseRetryWait;
    return _pairingDeadline ? ResonoPhasePairingWait : ResonoPhaseSystemAudio;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    _item.button.image = [NSImage imageWithSystemSymbolName:@"headphones" accessibilityDescription:@"Resono"];
    _item.button.toolTip = @"Resono";
    _panel = [[ResonoPlaybackPanel alloc] initWithTarget:self action:@selector(toggle:)];
    _diagnostics = [ResonoDiagnostics new];
    _appMenu = [ResonoAppMenu new];
    _battery = -1;
    __weak ResonoAppDelegate *weakSelf = self;
    if (!self.trial) {
        _profile = [ResonoPlaybackSettings lastProfileWithDefaults:[self profileDefaults]];
        _batteryMonitor = [ResonoBatteryMonitor new];
        _batteryMonitor.didChange = ^{ [weakSelf refresh]; };
        ResonoDiagnostics *diagnostics = _diagnostics;
        BBLogSetSink(^(NSString *line) { [diagnostics writeLine:line]; });
    }
    _panel.optionItems = ^{ return [weakSelf applicationItems]; };
    _panel.detailsChanged = ^{ [weakSelf refreshPanel:YES]; };
    _panel.codecItems = ^{ return [weakSelf codecChoices:NO]; };
    _panel.ldacQualityItems = ^{ return [weakSelf codecChoices:YES]; };
    _panel.volumeChanged = ^(double level) { [weakSelf changePanelVolume:level]; };
    _panel.dspChanged = ^(BOOL video, double hz, double gain, double q) {
        [weakSelf changeVideo:video band:(HAEQBand){hz, gain, q}];
    };
    _popover = [NSPopover new];
    _popover.delegate = self;
    _popover.behavior = NSPopoverBehaviorTransient;
    _popover.contentViewController = _panel;
    _item.button.target = self;
    _item.button.action = @selector(showPanel:);
    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    [workspace addObserver:self selector:@selector(willSleep:) name:NSWorkspaceWillSleepNotification object:nil];
    [workspace addObserver:self selector:@selector(didWake:) name:NSWorkspaceDidWakeNotification object:nil];
    AudioObjectPropertyAddress route = {kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal,
                                        kAudioObjectPropertyElementMain};
    _routeListener = ^(UInt32 count, const AudioObjectPropertyAddress *properties) { [weakSelf tick:nil]; };
    if (AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &route, dispatch_get_main_queue(), _routeListener) != noErr)
        _routeListener = nil;
    if (self.enableLiberty) [self enableHeadset];
    else if (self.trial) [self start];
    else [self tick:nil];
}

- (NSUserDefaults *)profileDefaults { return NSUserDefaults.standardUserDefaults; }

static NSString *const KeepMusicPreference = @"KeepMusicDuringMicrophoneUse";

- (BOOL)changingHeadsetSetting { return _settingRequest || _settingUID || _noiseRequest; }
- (BOOL)returningAudio { return _stopping || _routes.returnUID; }
// Programs that listen all the time would otherwise hold the pair in call mode.
- (MicrophoneActivity)microphoneActivity {
    return [NSUserDefaults.standardUserDefaults boolForKey:KeepMusicPreference] ? MicrophoneQuiet : OtherMicrophoneActivity();
}
- (void)toggleKeepMusic:(id)sender {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs setBool:![prefs boolForKey:KeepMusicPreference] forKey:KeepMusicPreference];
    [self tick:nil];
}
- (ResonoPlaybackSettings *)profileForAddress:(NSString *)rawAddress name:(NSString *)name {
    NSString *address = [rawAddress.uppercaseString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    if (!address.length) return nil;
    if (![_profile.deviceAddress isEqual:address]) {
        _profile = [[ResonoPlaybackSettings alloc] initWithDefaults:[self profileDefaults] deviceAddress:address];
    }
    if (!self.trial) [_profile rememberAsLastWithName:name];
    return _profile;
}
- (ResonoPlaybackSettings *)profileForDevice:(IOBluetoothDevice *)device {
    return [self profileForAddress:device.addressString name:device.name];
}
- (ResonoPlaybackSettings *)displayedProfile {
    if (_sessionDevice) return [self profileForDevice:_sessionDevice];
    AudioObjectID output = DefaultOutput();
    UInt32 transport = OutputTransport(output);
    if (transport == kAudioDeviceTransportTypeBluetooth) return [self profileForDevice:PairedOutput(output)];
    return transport == kAudioDeviceTransportTypeBluetoothLE ? nil : _profile;
}
- (NSArray<NSMenuItem *> *)codecChoices:(BOOL)quality {
    ResonoPlaybackSettings *profile = [self displayedProfile];
    if (!profile || profile != _detailsProfile || [self changingHeadsetSetting]) return @[];
    __weak ResonoAppDelegate *weakSelf = self;
    BOOL (^canApply)(void) = ^BOOL{
        ResonoAppDelegate *app = weakSelf;
        return app && ![app changingHeadsetSetting] &&
            app->_detailsProfile == profile && [app displayedProfile] == profile;
    };
    void (^changed)(void) = ^{ [weakSelf applyCodecSelection:profile]; };
    if (quality) return [profile ldacQualityItemsForRate:_source.configuration.sampleRate selectionGuard:canApply didChange:changed];
    return [profile codecItemsWithSelectionGuard:canApply didChange:changed];
}
- (void)applyCodecSelection:(ResonoPlaybackSettings *)profile {
    if ([self changingHeadsetSetting] || [self displayedProfile] != profile) return;
    if (_source && !_stopping) {
        if (_source.remoteCodecs.count && ![profile shouldStream:_source.remoteCodecs]) {
            _nativeFallback = YES;
            [self stop:NSLocalizedString(@"Returning audio to macOS…", nil)];
        } else [_source updateOptions:profile.options];
    } else if (_nativeFallback && profile.options.preferredCodec && !_sleeping && !_callUID &&
               (_routes.returnUID || OutputTransport(DefaultOutput()) == kAudioDeviceTransportTypeBluetooth)) {
        NSString *uid = _uid ?: _routes.returnUID ?: OutputUID(DefaultOutput());
        if (SameHeadsetUID(_requestedUID, uid) || [self automaticForOutput:uid]) {
            _offerUID = nil;
            if (_stopping || _routes.returnUID) _pendingCodecUID = uid;
            else [self start];
        }
    }
    [self refresh];
}
- (void)changePanelVolume:(double)level {
    if (_sleeping || [self returningAudio]) return;
    if (_source) {
        if (_volume && _panelVolume == _volume && (_linkStatus == LinkStatusStreaming || _linkStatus == LinkStatusIdle))
            [_volume setPanelLevel:level];
    } else if (_nativeVolumeDevice) {
        if (ResonoSetNativeVolume(_nativeVolumeDevice, level)) {
            // Keep an explicit native slider choice for this pair's next app-managed stream.
            if (DefaultOutput() == _nativeVolumeDevice && OutputTransport(_nativeVolumeDevice) == kAudioDeviceTransportTypeBluetooth)
                [self profileForDevice:PairedOutput(_nativeVolumeDevice)].preferredVolume = @(level);
        } else [self refreshPanel:NO];
    }
}
- (void)changeVideo:(BOOL)video band:(HAEQBand)band {
    ResonoPlaybackSettings *profile = [self displayedProfile];
    if (!profile || profile != _detailsProfile || [self returningAudio]) return;
    profile.videoMode = video;
    profile.equalizerBand = band;
    _source.videoMode = profile.videoMode;
    _source.equalizerBand = profile.equalizerBand;
    [self refresh];
}
- (void)openWindow:(id)sender {
    if (!_window) {
        __weak ResonoAppDelegate *weakSelf = self;
        _window = [[ResonoSessionWindow alloc] initWithTarget:self action:@selector(toggle:)];
        _window.codecItems = ^{ return [weakSelf codecChoices:NO]; };
        _window.ldacQualityItems = ^{ return [weakSelf codecChoices:YES]; };
        _window.volumeChanged = ^(double level) { [weakSelf changePanelVolume:level]; };
        _window.dspChanged = ^(BOOL video, double hz, double gain, double q) {
            [weakSelf changeVideo:video band:(HAEQBand){hz, gain, q}];
        };
        _window.visibilityChanged = ^{ [weakSelf refresh]; };
    }
    if (_popover.shown) [_popover performClose:sender];
    [_window present];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    [self openWindow:sender];
    return NO;
}
- (NSArray<NSMenuItem *> *)applicationItems {
    NSMenuItem *window = [[NSMenuItem alloc] initWithTitle:ExtraText(@"Open Resono window") action:@selector(openWindow:) keyEquivalent:@""];
    window.target = self;
    NSMutableArray *items = [NSMutableArray arrayWithObjects:window, NSMenuItem.separatorItem, nil];
    [items addObjectsFromArray:_appMenu.items];
    IOBluetoothDevice *device = _sessionDevice ?: PairedOutput(DefaultOutput());
    if (![self changingHeadsetSetting] && ![self returningAudio] && Liberty5HasControlService(device)) {
        NSMenuItem *noise = [[NSMenuItem alloc] initWithTitle:ExtraText(@"Noise control") action:nil keyEquivalent:@""];
        noise.submenu = [NSMenu new];
        NSArray *titles = @[ExtraText(@"Noise cancellation"), ExtraText(@"Transparency"), ExtraText(@"Normal")];
        for (NSUInteger i = 0; i < titles.count; i++) {
            NSMenuItem *mode = [noise.submenu addItemWithTitle:titles[i] action:@selector(changeNoise:) keyEquivalent:@""];
            mode.target = self;
            mode.representedObject = device.addressString;
            mode.tag = i;
        }
        [items addObject:noise];
    }
    NSMenuItem *keep = [[NSMenuItem alloc] initWithTitle:ExtraText(@"Keep music while a microphone is in use")
                                                  action:@selector(toggleKeepMusic:) keyEquivalent:@""];
    keep.target = self;
    keep.state = [NSUserDefaults.standardUserDefaults boolForKey:KeepMusicPreference] ? NSControlStateValueOn : NSControlStateValueOff;
    [items addObject:keep];
    [items addObject:NSMenuItem.separatorItem];
    [items addObjectsFromArray:[self diagnosticItems]];
    return items;
}
- (void)changeNoise:(NSMenuItem *)sender {
    IOBluetoothDevice *device = _sessionDevice ?: PairedOutput(DefaultOutput());
    if ([self changingHeadsetSetting] || [self returningAudio] ||
        ![sender.representedObject isEqual:device.addressString] || !Liberty5HasControlService(device)) return;
    [_batteryMonitor reset];
    _noiseRequest = [[ResonoLiberty5Request alloc] initWithDevice:device];
    __weak ResonoAppDelegate *weakSelf = self;
    [_noiseRequest setAmbientMode:sender.tag completion:^(NSString *error) {
        ResonoAppDelegate *app = weakSelf;
        if (!app) return;
        app->_noiseRequest = nil;
        [app refresh];
        if (error) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = ExtraText(@"Noise control");
            alert.informativeText = error;
            // An app without a Dock icon must come forward or the alert opens behind other windows.
            [NSApp activate];
            [alert runModal];
        }
    }];
    [self refresh];
}
- (NSArray<NSMenuItem *> *)diagnosticItems {
    NSMenuItem *record = [[NSMenuItem alloc] initWithTitle:_diagnostics.enabled ? NSLocalizedString(@"Stop diagnostics", nil) : NSLocalizedString(@"Record diagnostics", nil)
                                                   action:@selector(toggleDiagnostics:) keyEquivalent:@""];
    record.target = self;
    if (![NSFileManager.defaultManager fileExistsAtPath:_diagnostics.fileURL.path]) return @[record];
    NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Show log in Finder", nil) action:@selector(revealLog:) keyEquivalent:@""];
    reveal.target = self;
    return @[record, reveal];
}
- (void)revealLog:(id)sender {
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[_diagnostics.fileURL]];
}
- (void)toggleDiagnostics:(id)sender {
    if (_diagnostics.enabled) { [_diagnostics stop]; return; }
    NSError *error = nil;
    if (![_diagnostics start:&error]) { [NSApp presentError:error]; return; }
    BBLog(@"Resono %@, %@, extended codecs=%d, state=%@",
          [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
          NSProcessInfo.processInfo.operatingSystemVersionString, HA_EXTENDED_CODECS, _message ?: @"system");
}
- (NSMutableOrderedSet<NSString *> *)rememberedOutputs {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSMutableOrderedSet *devices = [NSMutableOrderedSet orderedSetWithArray:[prefs stringArrayForKey:@"AutomaticOutputs"] ?: @[]];
    NSString *legacyUID = [prefs stringForKey:@"AutomaticOutput"];
    if (legacyUID) [devices addObject:legacyUID];
    return devices;
}
- (BOOL)automaticForOutput:(NSString *)uid {
    for (NSString *saved in [self rememberedOutputs]) if (SameHeadsetUID(saved, uid)) return YES;
    return NO;
}
- (void)rememberOutput:(NSString *)uid enabled:(BOOL)enabled {
    if (!uid) return;
    NSMutableOrderedSet *devices = [self rememberedOutputs];
    for (NSString *saved in devices.array.copy)
        if (SameHeadsetUID(saved, uid)) [devices removeObject:saved];
    if (enabled) [devices addObject:uid];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs setObject:devices.array forKey:@"AutomaticOutputs"];
    [prefs removeObjectForKey:@"AutomaticOutput"];
}

- (void)refreshPanel:(BOOL)opening {
    AudioObjectID output = DefaultOutput();
    UInt32 transport = OutputTransport(output);
    BOOL bluetooth = transport == kAudioDeviceTransportTypeBluetooth;
    BOOL lowEnergy = transport == kAudioDeviceTransportTypeBluetoothLE;
    BOOL needsOutput = !bluetooth && !lowEnergy && !_source && !_routes.returnUID && !_settingRequest && !_settingUID;
    NSString *name = needsOutput ? NSLocalizedString(@"Select your headphones", nil) : (_deviceName ?: DeviceName(output) ?: NSLocalizedString(@"Bluetooth headphones", nil));
    NSString *state = needsOutput ? NSLocalizedString(@"Connect Bluetooth headphones and select them as the output in Sound Settings.", nil)
                                  : (_message ?: NSLocalizedString(@"System audio", nil));
    ResonoPlaybackSettings *saved = needsOutput ? _profile : nil;
    if (saved) {
        name = saved.displayName ?: NSLocalizedString(@"Saved headphones", nil);
        state = NSLocalizedString(@"Saved on this Mac · Headphones not selected", nil);
    }
    _item.button.toolTip = [NSString stringWithFormat:@"%@ · %@", name, state];
    BOOL panelShown = opening || _popover.shown, windowShown = _window.visible;
    if (!panelShown && !windowShown) return;
    NSMutableArray<id<ResonoPlaybackPresenting>> *views = [NSMutableArray array];
    if (panelShown && _panel) [views addObject:_panel];
    if (windowShown) [views addObject:_window];
    NSString *action = _source ? NSLocalizedString(@"Return audio to macOS", nil) : NSLocalizedString(@"Enable automatic quality", nil);
    if (!_source && [_offerUID isEqual:OutputUID(output)]) action = NSLocalizedString(@"Enable LDAC on Liberty 5", nil);
    if (_callUID || _pairingDeadline) action = NSLocalizedString(@"Cancel waiting", nil);
    if (_routes.returnUID || _stopping) action = NSLocalizedString(@"Returning audio to macOS…", nil);
    if (needsOutput || (lowEnergy && !_source && !_routes.returnUID)) action = NSLocalizedString(@"Open Sound Settings", nil);
    BOOL enabled = ![self changingHeadsetSetting] && ![self returningAudio];
    BOOL active = _source && !_stopping && _linkStatus == LinkStatusStreaming;
    BOOL paused = _source && !_stopping && _linkStatus == LinkStatusIdle;
    for (id<ResonoPlaybackPresenting> view in views)
        [view showDevice:name status:state action:action enabled:enabled streaming:active paused:paused
                    kbps:_source.recentKbps trace:&_trace time:NSProcessInfo.processInfo.systemUptime];
    ResonoBatterySnapshot *parts = nil;
    if (_batteryMonitor && ![self changingHeadsetSetting] && ![self returningAudio] &&
        !_sleeping && !_quitting && !_callUID && (!_source || active || paused)) {
        IOBluetoothDevice *device = _sessionDevice ?: (bluetooth ? PairedOutput(output) : nil);
        parts = [_batteryMonitor readingForDevice:device];
    }
    BOOL streamVolume = _volume && (active || paused);
    double level = streamVolume ? _volume.level : NAN;
    BOOL nativeVolume = !_source && !_routes.returnUID && !_stopping && !_sleeping &&
        (bluetooth || lowEnergy) && ResonoReadNativeVolume(output, &level);
    NSNumber *savedLevel = saved.preferredVolume;
    if (!savedLevel && saved && saved.playbackGain < 1) savedLevel = @(saved.playbackGain);
    // Keep a drag attached to the pair and session on which it started.
    if (!_panel.trackingVolume && !_window.trackingVolume) {
        _panelVolume = streamVolume ? _volume : nil;
        _nativeVolumeDevice = nativeVolume ? output : kAudioObjectUnknown;
    }
    for (id<ResonoPlaybackPresenting> view in views)
        [view showBattery:parts overall:(_source && !_stopping ? _battery : -1)
                   volume:(savedLevel ? savedLevel.doubleValue : level) canChangeVolume:streamVolume || nativeVolume];
    // The window always shows what the panel keeps behind its disclosure.
    if (windowShown || _panel.detailsExpanded) {
        ResonoPlaybackSettings *profile = saved ?: [self displayedProfile];
        _detailsProfile = profile;
        NSArray *health = [profile healthLinesForSource:_source] ?: @[];
        NSString *hint = nil;
        if (saved) {
            hint = NSLocalizedString(@"Changes apply the next time this pair plays through Resono.", nil);
        } else if (profile && !_source) {
            hint = _nativeFallback && HA_EXTENDED_CODECS ?
                ExtraText(@"macOS is playing. Select an available codec to use EQ and playback modes in Resono.") :
                ExtraText(@"Settings are saved for this pair and take effect during Resono playback.");
        }
        HAEQBand band = profile ? profile.equalizerBand : HAEQDefaultBand();
        for (id<ResonoPlaybackPresenting> view in views) {
            if (view != (id)_window && !_panel.detailsExpanded) continue;
            [view showDetailsWithCapabilities:profile.capabilityLines ?: @[] health:health hint:hint];
            [view showDSPWithVideo:profile.videoMode frequency:band.frequencyHz gain:band.gainDB q:band.q
                          editable:profile && !_stopping && !_routes.returnUID && !_settingRequest];
        }
    }
    if (panelShown) _popover.contentSize = _panel.preferredContentSize;
}
- (void)refresh {
    [self refreshPanel:NO];
    if (!_item) return;
    NSTimeInterval interval = [self phase] != ResonoPhaseSystemAudio ? 0.5 : (_popover.shown || _window.visible ? 2 : (!_routeListener ? 5 : 0));
    if (_timer.timeInterval == interval) return;
    [_timer invalidate];
    _timer = nil;
    if (interval > 0) {
        _timer = [NSTimer timerWithTimeInterval:interval target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        _timer.tolerance = interval * 0.15;
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [_batteryMonitor reset];
    [_diagnostics stop];
    [_timer invalidate];
    if (_routeListener) {
        AudioObjectPropertyAddress route = {kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal,
                                            kAudioObjectPropertyElementMain};
        AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject, &route, dispatch_get_main_queue(), _routeListener);
    }
}
- (void)popoverDidShow:(NSNotification *)notification { [self refresh]; }
- (void)popoverDidClose:(NSNotification *)notification { [self refresh]; }
- (void)showPanel:(id)sender {
    if (_popover.shown) { [_popover performClose:sender]; return; }
    [self refreshPanel:YES];
    [_popover showRelativeToRect:_item.button.bounds ofView:_item.button preferredEdge:NSMinYEdge];
}
- (void)willSleep:(NSNotification *)note {
    _sleeping = YES;
    [_batteryMonitor reset];
    [_retry reset];
    _pairingDeadline = nil;
    _resumeWake = !self.trial && !_stopping && _source && [self automaticForOutput:_uid];
    if (_source) [self stop:NSLocalizedString(@"Mac is going to sleep", nil)];
}
- (void)didWake:(NSNotification *)note {
    _sleeping = NO;
    if (!_source && !_routes.returnUID) { _lastRoute = nil; _resumeWake = NO; }
    _callQuietSince = 0;
    [self tick:nil];
}

- (void)tick:(NSTimer *)timer {
    ResonoPhase phase = [self phase];
    if (_sleeping && !_routes.returnUID) return;
    switch (phase) {
        case ResonoPhaseSettingReconnect: [self tickSettingReconnect]; break;
        case ResonoPhaseReturning: if ([self tickReturning]) return; break;
        case ResonoPhaseSession:
        case ResonoPhaseStopping: [self tickSession]; break;
        case ResonoPhaseHeadsetSetting: break;
        default: if (!self.trial) [self tickSystemAudio];
    }
    [self refresh];
}

- (void)tickSettingReconnect {
    if (_settingDeadline.timeIntervalSinceNow <= 0) {
        _message = NSLocalizedString(@"Reconnect Liberty 5 and try again.", nil);
        _settingUID = nil;
        if (self.trial) { puts("headset_reconnect_timeout"); exit(1); }
    } else if (_settingReady.timeIntervalSinceNow <= 0 && [_settingUID isEqual:OutputUID(DefaultOutput())]) {
        _settingUID = nil;
        [self start];
    }
}

// YES when the app is quitting and has already answered AppKit.
- (BOOL)tickReturning {
    NSString *returned = _routes.returnUID;
    ResonoReturnOutcome outcome = [_routes poll];
    if (outcome == ResonoReturnPending) return NO;
    BOOL routeChanged = _routes.routeChanged;
    if (!self.trial) _lastRoute = (routeChanged || _resumeWake) ? nil : returned;
    _resumeWake = NO;
    if (_pendingCodecUID) {
        NSString *pending = _pendingCodecUID;
        _pendingCodecUID = nil;
        if (!_sleeping && !_quitting && !routeChanged && !_callUID && SameHeadsetUID(pending, OutputUID(DefaultOutput())))
            [self start];
    }
    if (_quitting) { [NSApp replyToApplicationShouldTerminate:YES]; return YES; }
    if (!_lastRoute && !self.trial && !_source && !_sleeping)
        dispatch_async(dispatch_get_main_queue(), ^{ [self tick:nil]; });
    if (self.trial) {
        BOOL originalRoutes = outcome == ResonoReturnRestored && !routeChanged;
        printf("routes_restored=%s\n", originalRoutes ? "yes" : "no");
        exit(_trialStream && originalRoutes ? 0 : 1);
    }
    return NO;
}

- (void)tickSession {
    AudioObjectID current = DefaultOutput();
    if (!_stopping) [_routes noteFallbackForHeadset:_uid];
    if (current && !_stopping && OutputTransport(current) != kAudioDeviceTransportTypeBuiltIn &&
        !SameHeadsetUID(_uid, OutputUID(current)) && ![_routes isFallbackOutput:OutputUID(current)]) {
        _routes.routeChanged = YES;
        [self stop:NSLocalizedString(@"Sound output changed", nil)];
    }
    if (!_stopping && !self.trial && [self microphoneActivity] == MicrophoneActive) {
        _callUID = _uid;
        _callQuietSince = 0;
        BBLog(@"Handing audio to macOS because another process opened a microphone");
        [self stop:NSLocalizedString(@"Microphone in use. Switching to macOS audio.", nil)];
    }
    if (!_stopping) {
        [_retry pollAt:NSProcessInfo.processInfo.systemUptime];
        [_volume poll];
        if (_linkStatus == LinkStatusStreaming && _source.recentKbps > 0)
            HAAppendBitrate(&_trace, NSProcessInfo.processInfo.systemUptime, _source.recentKbps);
    }
    if (!_stopping && _deadline && _deadline.timeIntervalSinceNow <= 0) {
        if (!self.trial && [self automaticForOutput:_uid]) [_retry scheduleAfterLossOf:_uid];
        [self stop:NSLocalizedString(@"Connection timed out", nil)];
    } else if (!_stopping && _trialEnd && _trialEnd.timeIntervalSinceNow <= 0) {
        [self stop:NSLocalizedString(@"Check complete", nil)];
    }
}

- (void)tickSystemAudio {
    AudioObjectID output = DefaultOutput();
    NSString *uid = OutputUID(output);
    [_retry selectedOutput:uid];
    if (!_callUID && [_retry waitingFor:uid]) {
        if ([_retry takeDueRetry] && [self automaticForOutput:uid]) [self start];
    } else if (_callUID && SameHeadsetUID(_callUID, uid)) {
        _lastRoute = uid;
        MicrophoneActivity mic = [self microphoneActivity];
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (mic != MicrophoneQuiet) {
            _callQuietSince = 0;
            _message = mic == MicrophoneActive ? NSLocalizedString(@"Call mode · microphone in use, audio with macOS.", nil)
                                               : NSLocalizedString(@"Waiting for microphone status. Audio is with macOS.", nil);
        } else if (_callQuietSince == 0) {
            _callQuietSince = now;
            _message = NSLocalizedString(@"Microphone released. Returning to music…", nil);
        } else if (now - _callQuietSince >= 3) {
            BBLog(@"Microphone idle for three seconds, resuming music");
            [self start];
        }
    } else if (_callUID || (![_lastRoute isEqual:uid] && (_lastRoute || uid))) {
        _pairingDeadline = nil;
        _callUID = nil;
        _offerUID = nil;
        _settingAttempted = NO;
        _lastRoute = uid;
        _message = nil;
        if (uid && [self automaticForOutput:uid]) {
            [self start];
        } else if (OutputTransport(output) == kAudioDeviceTransportTypeBluetooth) {
            // Keep the last selected native pair even when the panel stays closed.
            NSString *address = BluetoothAddressForUID(uid);
            if (address) [self profileForAddress:address name:DeviceName(output)];
            else [self profileForDevice:PairedOutput(output)];
        }
    } else if (_pairingDeadline) {
        if (_pairingDeadline.timeIntervalSinceNow <= 0) {
            _pairingDeadline = nil;
            _message = NSLocalizedString(@"Check Bluetooth permission and reconnect.", nil);
        } else [self start];
    }
}

- (void)toggle:(id)sender {
    if (_sleeping || [self changingHeadsetSetting] || [self returningAudio]) return;
    [_retry reset];
    if (_source) {
        _requestedUID = nil;
        [self rememberOutput:_uid enabled:NO];
        [self stop:NSLocalizedString(@"macOS audio", nil)];
        return;
    }
    AudioObjectID output = DefaultOutput();
    if (OutputTransport(output) != kAudioDeviceTransportTypeBluetooth) {
        NSURL *settings = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.Sound-Settings.extension"];
        [NSWorkspace.sharedWorkspace openURL:settings];
        return;
    }
    NSString *uid = OutputUID(output);
    if (SameHeadsetUID(_callUID, uid) || (_pairingDeadline && [_lastRoute isEqual:uid])) {
        _requestedUID = nil;
        [self rememberOutput:uid enabled:NO];
        _callUID = nil;
        _pairingDeadline = nil;
        _message = NSLocalizedString(@"System audio", nil);
        [self refresh];
        return;
    }
    _requestedUID = uid;
    if ([_offerUID isEqual:uid]) [self enableHeadset];
    else { _settingAttempted = NO; [self start]; }
}

- (void)enableHeadset {
    if ([self changingHeadsetSetting]) return;
    AudioObjectID output = DefaultOutput();
    NSString *originalUID = OutputUID(output);
    IOBluetoothDevice *headset = PairedOutput(output);
    if (!originalUID || !headset) {
        _message = NSLocalizedString(@"Select Liberty 5 as your sound output.", nil);
        if (self.trial) { fprintf(stderr, "%s\n", _message.UTF8String); exit(1); }
        return;
    }
    _message = NSLocalizedString(@"Connecting to headphones…", nil);
    [_batteryMonitor reset];
    _settingRequest = [[ResonoLiberty5Request alloc] initWithDevice:headset];
    [_settingRequest enableLDAC:^(NSString *error) {
        self->_settingRequest = nil;
        if (error) {
            self->_message = error;
            if (self.trial) { fprintf(stderr, "%s\n", error.UTF8String); exit(1); }
        } else {
            self->_settingAttempted = YES;
            self->_settingUID = originalUID;
            self->_offerUID = nil;
            self->_message = NSLocalizedString(@"Checking LDAC after reconnection…", nil);
            self->_settingReady = [NSDate dateWithTimeIntervalSinceNow:4];
            self->_settingDeadline = [NSDate dateWithTimeIntervalSinceNow:24];
            if (self.trial) puts("liberty_ldac_request=verify");
        }
        [self refresh];
    }];
    [self refresh];
}

- (void)start {
    if (_sleeping || _source || _routes.returnUID) return;
    AudioObjectID output = DefaultOutput();
    NSString *uid = OutputUID(output);
    if (![_lastRoute isEqual:uid]) _pairingDeadline = nil;
    _lastRoute = uid;
    _callUID = nil;
    IOBluetoothDevice *headphones = PairedOutput(output);
    if (!headphones) {
        if (!self.trial && uid && OutputTransport(output) == kAudioDeviceTransportTypeBluetooth) {
            // Core Audio may select the output before IOBluetooth reports the pair as connected.
            if (!_pairingDeadline) _pairingDeadline = [NSDate dateWithTimeIntervalSinceNow:8];
            _message = NSLocalizedString(@"Waiting for the Bluetooth connection…", nil);
        } else {
            _message = NSLocalizedString(@"Check Bluetooth access and your selected sound output.", nil);
            if (self.trial) { fprintf(stderr, "%s\n", _message.UTF8String); exit(1); }
        }
        [self refresh];
        return;
    }
    _pairingDeadline = nil;
    MicrophoneActivity mic = [self microphoneActivity];
    if (mic != MicrophoneQuiet) {
        _callUID = uid;
        _callQuietSince = 0;
        _message = mic == MicrophoneActive ? NSLocalizedString(@"Microphone in use. Music mode will resume when it is released.", nil)
                                           : NSLocalizedString(@"Waiting for microphone status. Audio is with macOS.", nil);
        if (self.trial) { fprintf(stderr, "%s\n", _message.UTF8String); exit(1); }
        [self refresh];
        return;
    }
    _uid = uid;
    BOOL offersLibertyControl = [A2DPCodec codecWithID:CodecIDLDAC] && Liberty5HasControlService(headphones);
    NSMutableDictionary *routes = [NSMutableDictionary dictionary];
    for (NSNumber *number in @[@(kAudioHardwarePropertyDefaultOutputDevice), @(kAudioHardwarePropertyDefaultInputDevice),
                               @(kAudioHardwarePropertyDefaultSystemOutputDevice)]) {
        AudioObjectID device = DefaultDevice(number.unsignedIntValue);
        NSString *uid = OutputUID(device);
        if (uid && (device == output || [PairedOutput(device).addressString isEqual:headphones.addressString]))
            routes[number] = uid;
    }
    [_routes beginSessionWithRoutes:routes];
    _deviceName = headphones.name;
    [_batteryMonitor reset];
    _sessionDevice = headphones;
    _battery = -1;
    [_retry sessionStarted];
    ResonoPlaybackSettings *profile = [self profileForDevice:headphones];
    _message = NSLocalizedString(@"Preparing system audio. Allow access if macOS asks.", nil);
    _deadline = nil;
    _linkStatus = LinkStatusConnecting;
    _trace = (HABitrateTrace){0};
    _nativeFallback = NO;
    _source = [[A2DPSource alloc] initWithDevice:headphones mode:SourceModePlay rate:0 file:nil seconds:0 systemAudio:YES];
    _source.returnToSystemOnStop = YES;
    CodecOptions *options = profile.options ?: [CodecOptions new];
    options.sbcXQ = YES;
    _source.options = options;
    _source.equalizerBand = profile ? profile.equalizerBand : HAEQDefaultBand();
    _source.videoMode = profile.videoMode;
    _source.playbackGain = profile ? profile.playbackGain : 1;
    _source.codecLimitHandler = ^(CodecID codec, double maximum) { [profile rememberCodec:codec maximumKbps:maximum]; };
    _volume = [[ResonoOutputVolume alloc] initWithSource:_source preferredLevel:profile.preferredVolume];
    _volume.userLevelChanged = ^(double level) { profile.preferredVolume = @(level); };
    _activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                           reason:@"Bluetooth audio playback"];
    __weak ResonoAppDelegate *weakSelf = self;
    _source.capabilitiesHandler = ^BOOL(NSArray<RemoteCodec *> *codecs) {
        ResonoAppDelegate *app = weakSelf;
        if (!app) return NO;
        if (app.trial) printf("advertised=%s\n", [[codecs valueForKey:@"name"] componentsJoinedByString:@", "].UTF8String);
        [profile rememberCapabilities:codecs];
        if (profile && [profile shouldStream:codecs]) return YES;
        if (!profile) {
            for (RemoteCodec *codec in codecs) {
                A2DPCodec *available = codec.codec ? [A2DPCodec codecWithID:codec.codec] : nil;
                if (codec.sampleRates.count && available && (!HA_EXTENDED_CODECS || available.premium)) return YES;
            }
        }
        app->_nativeFallback = YES;
        app->_offerUID = offersLibertyControl && !app->_settingAttempted ? app->_uid : nil;
        return NO;
    };
    __weak ResonoOutputVolume *sessionVolume = _volume;
    _source.remoteVolumeHandler = ^(int level) { [sessionVolume receivedRemoteVolume:level]; };
    _source.remoteOperationHandler = ^(uint8_t operation) {
        ResonoAppDelegate *app = weakSelf;
        ResonoOutputVolume *volume = sessionVolume;
        if (!app || !volume || app->_volume != volume || app->_stopping) return;
        if (![volume handleRemoteVolumeButton:operation]) [VirtualDeviceKeepAlive forwardPlaybackButton:operation];
    };
    _source.statusHandler = ^(LinkStatus status, double rate, int battery) {
        ResonoAppDelegate *app = weakSelf;
        if (app) {
            app->_battery = battery >= 0 && battery <= 100 ? battery : -1;
            [app updateStatus:status rate:rate];
        }
    };
    _source.terminationHandler = ^(int code) {
        [weakSelf ended:code];
    };
    [_source start];
    [self refresh];
}

- (void)updateStatus:(LinkStatus)status rate:(double)rate {
    [_retry linkStreaming:status == LinkStatusStreaming at:NSProcessInfo.processInfo.systemUptime];
    _linkStatus = status;
    if (status == LinkStatusConnecting && !_stopping && !_deadline) {
        _deadline = [NSDate dateWithTimeIntervalSinceNow:40];
        _message = NSLocalizedString(@"Negotiating codec…", nil);
        [self refresh];
    }
    if (_stopping || (status != LinkStatusStreaming && status != LinkStatusIdle)) return;
    CodecConfiguration *config = _source.configuration;
    if (!config) return;
    NSString *name = [A2DPCodec codecWithID:config.codec].displayName;
    _message = [NSString stringWithFormat:NSLocalizedString(@"%@ · %g kHz%@", nil), name, rate / 1000.,
                status == LinkStatusIdle ? NSLocalizedString(@" · paused", nil) : @""];
    if (!self.trial || !self.enableLiberty || [config.codec isEqual:CodecIDLDAC]) _deadline = nil;
    if (self.trial && !_trialStream && status == LinkStatusStreaming &&
        (!self.enableLiberty || [config.codec isEqual:CodecIDLDAC])) {
        _trialStream = YES;
        _trialEnd = [NSDate dateWithTimeIntervalSinceNow:4];
        printf("negotiated=%s rate=%.0f\n", name.UTF8String, rate);
    }
    if (!self.trial && _uid && ![self automaticForOutput:_uid]) [self rememberOutput:_uid enabled:YES];
    [self refresh];
}

- (void)stop:(NSString *)reason {
    if (!_source || _stopping) return;
    _stopping = YES;
    _message = reason;
    [_source stopWithReason:reason exitCode:0];
    [self refresh];
}

- (void)ended:(int)code {
    if (self.trial) printf("session_exit=%d\n", code);
    if (_nativeFallback) {
        if (_settingAttempted) _message = NSLocalizedString(@"LDAC is unavailable. Check Sound Mode in the soundcore app on Android.", nil);
        else _message = _offerUID ? NSLocalizedString(@"macOS audio · headphones did not advertise LDAC", nil) : NSLocalizedString(@"This pair is using macOS audio.", nil);
    }
    else if (!_stopping && !self.trial && _uid && [self microphoneActivity] == MicrophoneActive) {
        // The peer can close A2DP for a call before the next microphone poll.
        _callUID = _uid;
        _callQuietSince = 0;
        _message = NSLocalizedString(@"Call mode · microphone in use, audio with macOS.", nil);
    }
    else if (!_stopping) _message = code == 0 ? NSLocalizedString(@"Session ended · macOS audio", nil) :
        [NSString stringWithFormat:NSLocalizedString(@"Connection ended (code %d). Diagnostics are in the options menu.", nil), code];
    if (!self.trial && !_stopping && !_nativeFallback && !_callUID && !_quitting && !_sleeping &&
        (code != 0 || _source.headphonesLeft) && [self automaticForOutput:_uid]) [_retry scheduleAfterLossOf:_uid];
    _stopping = NO;
    [_batteryMonitor reset];
    if (_sessionDevice && _source && _volume && !_profile.preferredVolume) _profile.playbackGain = _source.playbackGain;
    [_volume restoreSystemOutput];
    _sessionDevice = nil;
    _source = nil;
    _volume = nil;
    _deviceName = nil;
    _linkStatus = LinkStatusStopped;
    [_routes beginReturnTo:_uid];
    _uid = nil;
    _deadline = _trialEnd = nil;
    if (_activity) [NSProcessInfo.processInfo endActivity:_activity];
    _activity = nil;
    if (!_routes.returnUID && _quitting) [NSApp replyToApplicationShouldTerminate:YES];
    else if (!_routes.returnUID && self.trial) [NSApp terminate:nil];
    [self refresh];
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (!_source && !_routes.returnUID) return NSTerminateNow;
    _quitting = YES;
    [self stop:NSLocalizedString(@"Quitting", nil)];
    return NSTerminateLater;
}
- (BOOL)trialSucceeded { return _trialStream; }
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        setlinebuf(stdout);
        if (argc >= 2 && !strcmp(argv[1], "--check-codecs")) {
            if (argc == 2) return CheckCodecs(true);
            if (argc == 3 && !strcmp(argv[2], "--bundled")) return CheckCodecs(false);
            fputs("Usage: HeadphoneAudio --check-codecs [--bundled]\n", stderr);
            return 2;
        }
        if (argc == 2 && !strcmp(argv[1], "--status")) {
            AudioObjectID output = DefaultOutput();
            printf("output=%s\nbluetooth_classic=%s\ncoreaudio_rate=%.0f\n",
                   DeviceName(output).UTF8String ?: "(unavailable)",
                   OutputTransport(output) == kAudioDeviceTransportTypeBluetooth ? "yes" : "no", OutputRate(output));
            return output ? 0 : 1;
        }
        [NSApplication sharedApplication];
        ResonoAppDelegate *app = [ResonoAppDelegate new];
        app.enableLiberty = argc == 2 && !strcmp(argv[1], "--check-liberty-ldac");
        app.trial = app.enableLiberty || (argc == 2 && !strcmp(argv[1], "--check-stream"));
        NSApp.delegate = app;
        [NSApp run];
        return app.trial && ![app trialSucceeded] ? 1 : 0;
    }
}
