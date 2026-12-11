#import <AppKit/AppKit.h>
#import <IOBluetooth/IOBluetooth.h>
#import "A2DPSource.h"
#import "BBLog.h"
#import "OutputVolume.h"
#import "PCMSource.h"
#import "Route.h"
#import "Liberty5.h"
#import "CodecCheck.h"
#import "PlaybackPanel.h"
#import "VirtualDeviceKeepAlive.h"
#import "AvrcpController.h"

@interface App : NSObject <NSApplicationDelegate>
@property BOOL trial;
@property BOOL enableLiberty;
@end

@implementation App {
    NSStatusItem *_item;
    NSPopover *_popover;
    PlaybackPanel *_panel;
    HABitrateTrace _trace;
    LinkStatus _linkStatus;
    BOOL _sleeping, _resumeWake;
    NSString *_callUID;
    NSTimer *_timer;
    A2DPSource *_source;
    OutputVolume *_volume;
    Liberty5Request *_settingRequest;
    NSString *_offerUID, *_settingUID, *_deviceName, *_uid, *_message, *_lastRoute, *_returnUID;
    NSDate *_settingReady, *_settingDeadline, *_deadline, *_restoreDeadline, *_trialEnd;
    BOOL _routeChanged, _settingAttempted, _stopping, _quitting, _trialStream, _nativeFallback;
    NSDictionary<NSNumber *, NSString *> *_savedRoutes;
    id _activity;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    _item.button.image = [NSImage imageWithSystemSymbolName:@"headphones" accessibilityDescription:@"Headphone Audio"];
    _item.button.toolTip = @"Headphone Audio";
    _panel = [[PlaybackPanel alloc] initWithTarget:self action:@selector(toggle:)];
    _popover = [NSPopover new];
    _popover.behavior = NSPopoverBehaviorTransient;
    _popover.contentViewController = _panel;
    _item.button.target = self;
    _item.button.action = @selector(showPanel:);
    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    [workspace addObserver:self selector:@selector(willSleep:) name:NSWorkspaceWillSleepNotification object:nil];
    [workspace addObserver:self selector:@selector(didWake:) name:NSWorkspaceDidWakeNotification object:nil];
    _timer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    if (self.enableLiberty) [self enableHeadset];
    else if (self.trial) [self start];
    else [self tick:nil];
}

- (BOOL)automaticForOutput:(NSString *)uid {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    return [[prefs stringArrayForKey:@"AutomaticOutputs"] containsObject:uid] ||
           [uid isEqual:[prefs stringForKey:@"AutomaticOutput"]];
}

- (void)rememberOutput:(NSString *)uid enabled:(BOOL)enabled {
    if (!uid) return;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSMutableOrderedSet *devices = [NSMutableOrderedSet orderedSetWithArray:[prefs stringArrayForKey:@"AutomaticOutputs"] ?: @[]];
    NSString *previous = [prefs stringForKey:@"AutomaticOutput"];
    if (previous) [devices addObject:previous];
    if (enabled) [devices addObject:uid];
    else [devices removeObject:uid];
    [prefs setObject:devices.array forKey:@"AutomaticOutputs"];
    [prefs removeObjectForKey:@"AutomaticOutput"];
}

- (void)refreshPanel:(BOOL)opening {
    AudioObjectID output = DefaultOutput();
    NSString *name = _deviceName ?: DeviceName(output) ?: @"Аудіовихід недоступний";
    BOOL bluetooth = OutputTransport(output) == kAudioDeviceTransportTypeBluetooth;
    NSString *state = _message ?: (bluetooth ? @"Системний звук macOS" : @"Виберіть Bluetooth-навушники в меню «Звук».");
    _item.button.toolTip = [NSString stringWithFormat:@"%@ · %@", name, state];
    if (!opening && !_popover.shown) return;
    NSString *action = _source ? @"Повернути звук macOS" : @"Увімкнути автоматичну якість";
    if (!_source && [_offerUID isEqual:OutputUID(output)]) action = @"Увімкнути LDAC на Liberty 5";
    if (_callUID) action = @"Скасувати очікування";
    BOOL enabled = !_settingRequest && !_settingUID && !_stopping && !_returnUID && (_source || bluetooth);
    BOOL active = _source && !_stopping && _linkStatus == LinkStatusStreaming;
    BOOL paused = _source && !_stopping && _linkStatus == LinkStatusIdle;
    [_panel showDevice:name status:state action:action enabled:enabled streaming:active paused:paused
                  kbps:_source.recentKbps trace:&_trace time:NSProcessInfo.processInfo.systemUptime];
    _popover.contentSize = _panel.preferredContentSize;
}
- (void)refresh { [self refreshPanel:NO]; }
- (void)showPanel:(id)sender {
    if (_popover.shown) { [_popover performClose:sender]; return; }
    [self refreshPanel:YES];
    [_popover showRelativeToRect:_item.button.bounds ofView:_item.button preferredEdge:NSMinYEdge];
}
- (void)willSleep:(NSNotification *)note {
    _sleeping = YES;
    _resumeWake = !self.trial && !_stopping && _source && [self automaticForOutput:_uid];
    if (_source) [self stop:@"Mac переходить у режим сну"];
}
- (void)didWake:(NSNotification *)note {
    _sleeping = NO;
    if (!_source && !_returnUID) { _lastRoute = nil; _resumeWake = NO; }
}

- (void)tick:(NSTimer *)timer {
    if (_settingUID) {
        if (_settingDeadline.timeIntervalSinceNow <= 0) {
            _message = @"Підключіть Liberty 5 і повторіть перевірку";
            _settingUID = nil;
            if (self.trial) { puts("headset_reconnect_timeout"); exit(1); }
        } else if (_settingReady.timeIntervalSinceNow <= 0 && [_settingUID isEqual:OutputUID(DefaultOutput())]) {
            _settingUID = nil;
            [self start];
        }
    } else if (_returnUID) {
        BOOL restored = YES;
        for (NSNumber *selector in _savedRoutes) {
            // Respect an external output explicitly selected during playback.
            if (_routeChanged && selector.unsignedIntValue != kAudioHardwarePropertyDefaultInputDevice) continue;
            if (!RestoreRoute(selector.unsignedIntValue, _savedRoutes[selector])) restored = NO;
        }
        if (restored || _restoreDeadline.timeIntervalSinceNow <= 0) {
            if (!self.trial) _lastRoute = (_routeChanged || _resumeWake) ? nil : OutputUID(DefaultOutput());
            _resumeWake = NO;
            _returnUID = nil;
            if (_quitting) { [NSApp replyToApplicationShouldTerminate:YES]; return; }
            if (self.trial) { printf("routes_restored=%s\n", restored ? "yes" : "no"); exit(_trialStream && restored ? 0 : 1); }
        }
    } else if (_source) {
        AudioObjectID current = DefaultOutput();
        if (current && !_stopping && OutputTransport(current) != kAudioDeviceTransportTypeBuiltIn &&
            ![_uid isEqual:OutputUID(current)]) {
            _routeChanged = YES;
            [self stop:@"Вибрано інший аудіовихід"];
        }
        if (!_stopping) {
            [_volume poll];
            if (_linkStatus == LinkStatusStreaming && _source.recentKbps > 0)
                HAAppendBitrate(&_trace, NSProcessInfo.processInfo.systemUptime, _source.recentKbps);
        }
        if (!_stopping && _deadline && _deadline.timeIntervalSinceNow <= 0) {
            [self stop:@"Час підключення вичерпано"];
        } else if (!_stopping && _trialEnd && _trialEnd.timeIntervalSinceNow <= 0) {
            [self stop:@"Перевірку завершено"];
        }
    } else if (!self.trial && !_settingRequest && !_sleeping) {
        NSString *uid = OutputUID(DefaultOutput());
        BOOL waitingForCall = _callUID && [_callUID isEqual:uid];
        if (waitingForCall && !HeadsetMicInUse(DefaultOutput())) {
            _callUID = nil;
            _lastRoute = uid;
            [self start];
            return;
        }
        if (![_lastRoute isEqual:uid] && (_lastRoute || uid)) {
            _callUID = nil;
            _lastRoute = uid;
            _message = nil;
            if (uid && [self automaticForOutput:uid]) {
                [self start];
            }
        }
    }
    [self refresh];
}

- (void)toggle:(id)sender {
    if (_callUID) {
        [self rememberOutput:_callUID enabled:NO];
        _callUID = nil;
        _message = @"Системний звук macOS";
        [self refresh];
        return;
    }
    if (_source) {
        [self rememberOutput:_uid enabled:NO];
        [self stop:@"Звук macOS"];
    } else if ([_offerUID isEqual:OutputUID(DefaultOutput())]) [self enableHeadset];
    else { _settingAttempted = NO; [self start]; }
}

- (void)enableHeadset {
    AudioObjectID output = DefaultOutput();
    NSString *originalUID = OutputUID(output);
    IOBluetoothDevice *headset = PairedOutput(output);
    if (!originalUID || !headset) {
        _message = @"Виберіть Liberty 5 як аудіовихід";
        if (self.trial) { fprintf(stderr, "%s\n", _message.UTF8String); exit(1); }
        return;
    }
    _message = @"З’єднання з навушниками…";
    _settingRequest = [[Liberty5Request alloc] initWithDevice:headset];
    [_settingRequest enableLDAC:^(NSString *error) {
        self->_settingRequest = nil;
        if (error) {
            self->_message = error;
            if (self.trial) { fprintf(stderr, "%s\n", error.UTF8String); exit(1); }
        } else {
            self->_settingAttempted = YES;
            self->_settingUID = originalUID;
            self->_offerUID = nil;
            self->_message = @"Перевіряємо LDAC після перепідключення…";
            self->_settingReady = [NSDate dateWithTimeIntervalSinceNow:4];
            self->_settingDeadline = [NSDate dateWithTimeIntervalSinceNow:24];
            if (self.trial) puts("liberty_ldac_request=verify");
        }
        [self refresh];
    }];
    [self refresh];
}

- (void)start {
    if (_sleeping || _source || _returnUID) return;
    AudioObjectID output = DefaultOutput();
    if (HeadsetMicInUse(output)) {
        _callUID = OutputUID(output);
        _message = @"Мікрофон навушників зайнятий. Музичний режим увімкнеться після розмови.";
        if (self.trial) { fprintf(stderr, "%s\n", _message.UTF8String); exit(1); }
        [self refresh];
        return;
    }
    IOBluetoothDevice *headphones = PairedOutput(output);
    if (!headphones) {
        _message = @"Перевірте Bluetooth-доступ і вибраний аудіовихід";
        if (self.trial) { fprintf(stderr, "%s\n", _message.UTF8String); exit(1); }
        [self refresh];
        return;
    }
    _uid = OutputUID(output);
    BOOL offersLibertyControl = [A2DPCodec codecWithID:CodecIDLDAC] && Liberty5HasControlService(headphones);
    NSMutableDictionary *routes = [NSMutableDictionary dictionary];
    for (NSNumber *number in @[@(kAudioHardwarePropertyDefaultOutputDevice), @(kAudioHardwarePropertyDefaultInputDevice),
                               @(kAudioHardwarePropertyDefaultSystemOutputDevice)]) {
        AudioObjectID device = DefaultDevice(number.unsignedIntValue);
        NSString *uid = OutputUID(device);
        if (uid && OutputTransport(device) == kAudioDeviceTransportTypeBluetooth &&
            [DeviceName(device) isEqual:headphones.name]) routes[number] = uid;
    }
    _savedRoutes = [routes copy];
    _deviceName = headphones.name;
    _message = @"Узгоджуємо кодек…";
    _deadline = [NSDate dateWithTimeIntervalSinceNow:40];
    _linkStatus = LinkStatusConnecting;
    _trace = (HABitrateTrace){0};
    _nativeFallback = NO;
    _routeChanged = NO;
    _source = [[A2DPSource alloc] initWithDevice:headphones mode:SourceModePlay rate:0 file:nil seconds:0 systemAudio:YES];
    _source.returnToSystemOnStop = YES;
    CodecOptions *options = [CodecOptions new];
    options.sbcXQ = YES;
    _source.options = options;
    _volume = [[OutputVolume alloc] initWithSource:_source];
    _activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                           reason:@"Bluetooth audio playback"];
    __weak App *weakSelf = self;
    _source.capabilitiesHandler = ^BOOL(NSArray<RemoteCodec *> *codecs) {
        App *app = weakSelf;
        if (!app) return NO;
        if (app.trial) printf("advertised=%s\n", [[codecs valueForKey:@"name"] componentsJoinedByString:@", "].UTF8String);
        for (RemoteCodec *codec in codecs) {
            A2DPCodec *available = codec.codec ? [A2DPCodec codecWithID:codec.codec] : nil;
            if (available && codec.sampleRates.count && (!HA_EXTENDED_CODECS || available.premium)) return YES;
        }
        app->_nativeFallback = YES;
        app->_offerUID = offersLibertyControl && !app->_settingAttempted ? app->_uid : nil;
        return NO;
    };
    _source.remoteVolumeHandler = ^(int level) {
        App *app = weakSelf;
        if (app) [app->_volume receivedRemoteVolume:level];
    };
    _source.remoteOperationHandler = ^(uint8_t operation) { [VirtualDeviceKeepAlive forwardPlaybackButton:operation]; };
    _source.statusHandler = ^(LinkStatus status, double rate, int battery) {
        App *app = weakSelf;
        if (app) [app updateStatus:status rate:rate];
    };
    _source.terminationHandler = ^(int code) {
        [weakSelf ended:code];
    };
    [_source start];
    // Creating the system audio tap may wait synchronously for the first privacy prompt.
    if (_deadline && !_stopping) _deadline = [NSDate dateWithTimeIntervalSinceNow:40];
    [self refresh];
}

- (void)updateStatus:(LinkStatus)status rate:(double)rate {
    _linkStatus = status;
    if (_stopping || (status != LinkStatusStreaming && status != LinkStatusIdle)) return;
    CodecConfiguration *config = _source.configuration;
    if (!config) return;
    NSString *name = [A2DPCodec codecWithID:config.codec].displayName;
    _message = [NSString stringWithFormat:@"%@ · %g кГц%@", name, rate / 1000.,
                status == LinkStatusIdle ? @" · пауза" : @""];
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
        if (_settingAttempted) _message = @"LDAC не оголошено · перевірте Sound Mode у soundcore на Android";
        else _message = _offerUID ? @"Звук macOS · навушники не оголосили LDAC" : @"Для цієї пари обрано звук macOS";
    }
    else if (!_stopping) _message = @"Сеанс завершився · звук macOS";
    _stopping = NO;
    _source = nil;
    _volume = nil;
    _deviceName = nil;
    _linkStatus = LinkStatusStopped;
    _returnUID = _uid;
    _restoreDeadline = [NSDate dateWithTimeIntervalSinceNow:6];
    _uid = nil;
    _deadline = _trialEnd = nil;
    if (_activity) [NSProcessInfo.processInfo endActivity:_activity];
    _activity = nil;
    if (!_returnUID && _quitting) [NSApp replyToApplicationShouldTerminate:YES];
    else if (!_returnUID && self.trial) [NSApp terminate:nil];
    [self refresh];
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (!_source && !_returnUID) return NSTerminateNow;
    _quitting = YES;
    [self stop:@"Завершення"];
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
        App *app = [App new];
        app.enableLiberty = argc == 2 && !strcmp(argv[1], "--check-liberty-ldac");
        app.trial = app.enableLiberty || (argc == 2 && !strcmp(argv[1], "--check-stream"));
        if (!app.trial) BBLogSetSink(^(NSString *line) {});
        NSApp.delegate = app;
        [NSApp run];
        return app.trial && ![app trialSucceeded] ? 1 : 0;
    }
}
