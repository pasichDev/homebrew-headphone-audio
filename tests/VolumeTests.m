#import "ResonoOutputVolume.h"
#import "A2DPSource.h"
#import "AvrcpController.h"
#import <CoreAudio/CoreAudio.h>
#include <assert.h>
#include <math.h>
#include <sys/socket.h>
#include <unistd.h>

@interface ResonoOutputVolume (SyntheticOutput)
- (void)observeOutput:(AudioObjectID)device level:(double)level muted:(BOOL)muted;
@end

@interface VolumeSource : A2DPSource
@property (nonatomic) int lastCommand;
@property (nonatomic) NSUInteger commands;
@property (nonatomic) BOOL writable;
@property (nonatomic, copy) void (^reply)(int confirmed);
@end
@implementation VolumeSource
- (BOOL)setRemoteVolume:(int)volume completion:(void (^)(int))completion {
    if (!self.writable) return NO;
    self.commands++;
    self.lastCommand = volume;
    self.reply = completion;
    return YES;
}
@end

static void CheckLevel(double actual, double expected) { assert(fabs(actual - expected) < 0.00001); }

static void CheckRestoredListeningLevel(void) {
    VolumeSource *source = [VolumeSource new];
    source.playbackGain = 1;
    source.writable = YES;
    ResonoOutputVolume *volume = [[ResonoOutputVolume alloc] initWithSource:source preferredLevel:@0.25];
    __block NSNumber *saved;
    __block NSUInteger changes = 0;
    volume.userLevelChanged = ^(double level) { saved = @(level); changes++; };
    CheckLevel(source.playbackGain, 0.25);
    CheckLevel(volume.level, 0.25);
    [volume receivedRemoteVolume:0]; // Muted or momentarily uninitialized firmware.
    CheckLevel(source.playbackGain, 0.25);
    [volume receivedRemoteVolume:64];
    CheckLevel(source.playbackGain, 0.25 / (64.0 / 127));
    CheckLevel(volume.level, 0.25);
    assert(!source.commands && !changes);
    [volume setPanelLevel:0.37];
    CheckLevel(saved.doubleValue, 0.37);
    assert(changes == 1 && source.commands == 1);
    source.reply(44); // Quantization must not replace explicit listening intent.
    CheckLevel(saved.doubleValue, 0.37);
    assert(changes == 1);

    source.playbackGain = 1;
    volume = [[ResonoOutputVolume alloc] initWithSource:source preferredLevel:saved];
    volume.userLevelChanged = ^(double level) { saved = @(level); changes++; };
    [volume receivedRemoteVolume:127]; // Headset starts at full strength on reconnect.
    CheckLevel(source.playbackGain, 0.37);
    CheckLevel(volume.level, 0.37);
    assert(changes == 1 && source.commands == 1);
    [volume observeOutput:1 level:0.85 muted:NO]; // Baseline only.
    [volume observeOutput:1 level:0.80 muted:NO];
    CheckLevel(saved.doubleValue, 0.32);
    assert(changes == 2);
    source.reply(41);
    [volume observeOutput:1 level:0.80 muted:YES];
    assert(changes == 3 && saved.doubleValue == 0);
    source.reply(0);
    [volume receivedRemoteVolume:-1];
    CheckLevel(source.playbackGain, 0);
    NSUInteger writes = source.commands;
    source.playbackGain = 1;
    volume = [[ResonoOutputVolume alloc] initWithSource:source preferredLevel:saved];
    CheckLevel(source.playbackGain, 0);
    [volume receivedRemoteVolume:127];
    CheckLevel(source.playbackGain, 0);
    assert(!volume.level && writes == source.commands);

    source.playbackGain = 0.48;
    volume = [[ResonoOutputVolume alloc] initWithSource:source preferredLevel:nil];
    CheckLevel(volume.level, 0.48);
    [volume receivedRemoteVolume:64];
    CheckLevel(volume.level, 0.48 * 64 / 127);
    CheckLevel(source.playbackGain, 0.48);
    volume = [[ResonoOutputVolume alloc] initWithSource:source preferredLevel:@(NAN)];
    CheckLevel(volume.level, 0.48);
}

static void CheckHandoffs(void) {
    VolumeSource *source = [[VolumeSource alloc] initWithDevice:(id)[NSObject new] mode:SourceModePlay
                                                           rate:48000 file:nil seconds:0 systemAudio:NO];
    ResonoOutputVolume *volume = [[ResonoOutputVolume alloc] initWithSource:source];
    CheckLevel(volume.level, 1);
    CheckLevel(source.playbackGain, 1);
    [volume setPanelLevel:0.5];
    CheckLevel(source.playbackGain, 0.5);
    [volume receivedRemoteVolume:64];
    assert(!source.commands);
    CheckLevel(volume.level, 32.0 / 127);
    CheckLevel(source.playbackGain, 0.5);

    source.writable = YES;
    [volume setPanelLevel:0.75];
    assert(source.lastCommand == 95 && source.commands == 1);
    source.reply(96);
    CheckLevel(volume.level, 96.0 / 127);
    CheckLevel(source.playbackGain, 1);
    [volume receivedRemoteVolume:-1];
    CheckLevel(source.playbackGain, 1);
    [volume setPanelLevel:48.0 / 127];
    CheckLevel(source.playbackGain, 0.5);
    assert(source.commands == 1);

    [volume receivedRemoteVolume:96];
    [volume setPanelLevel:24.0 / 127];
    source.reply(-1); // The headphones reject the write or fail to acknowledge it.
    CheckLevel(source.playbackGain, 0.25);
    CheckLevel(volume.level, 24.0 / 127);
    [volume receivedRemoteVolume:96];
    [volume setPanelLevel:0.6];
    void (^stale)(int) = source.reply;
    [volume setPanelLevel:0];
    CheckLevel(source.playbackGain, 0);
    [volume receivedRemoteVolume:-1];
    stale(76);
    CheckLevel(source.playbackGain, 0);
    CheckLevel(volume.level, 0);

    [volume receivedRemoteVolume:80];
    [volume setPanelLevel:0.4];
    [volume setPanelLevel:0.2];
    assert(source.lastCommand == 51);
    source.reply(51);
    assert(source.lastCommand == 25);
    source.reply(25);
    CheckLevel(source.playbackGain, 1);
    CheckLevel(volume.level, 25.0 / 127);
    [volume setPanelLevel:0];
    source.reply(1); // Headset minimum above digital mute.
    CheckLevel(volume.level, 0);
    CheckLevel(source.playbackGain, 0);

    [volume receivedRemoteVolume:127];
    source.writable = NO;
    [volume setPanelLevel:0.3];
    CheckLevel(source.playbackGain, 0.3);
    [volume observeOutput:1 level:0.85 muted:NO];
    CheckLevel(volume.level, 0.3);
    [volume observeOutput:1 level:0.90 muted:NO];
    CheckLevel(volume.level, 0.35);
    [volume observeOutput:1 level:0.90 muted:YES];
    CheckLevel(volume.level, 0);
    [volume observeOutput:1 level:0.90 muted:NO];
    CheckLevel(volume.level, 0.35);
    [volume observeOutput:2 level:0.12 muted:NO];
    CheckLevel(volume.level, 0.35);
    ResonoOutputVolume *resumed = [[ResonoOutputVolume alloc] initWithSource:source];
    CheckLevel(resumed.level, 0.35);
}

static void CheckAcceptedOvershoot(void) {
    VolumeSource *source = [[VolumeSource alloc] initWithDevice:(id)[NSObject new] mode:SourceModePlay
                                                          rate:48000 file:nil seconds:0 systemAudio:NO];
    source.writable = YES;
    ResonoOutputVolume *volume = [[ResonoOutputVolume alloc] initWithSource:source];
    [volume receivedRemoteVolume:127];
    [volume setPanelLevel:0.01];
    source.reply(127); // Accepted without moving. Keep the software attenuation.
    CheckLevel(volume.level, 0.01);
    CheckLevel(source.playbackGain, 0.01);

    [volume setPanelLevel:0.01];
    source.reply(16); // A nonzero hardware minimum is above the requested nonzero value.
    CheckLevel(source.playbackGain, 0.01 / (16.0 / 127));
    CheckLevel(volume.level, 0.01);
    [volume setPanelLevel:32.0 / 127];
    source.reply(33); // One protocol step is allowed for rounding.
    CheckLevel(source.playbackGain, 1);
    CheckLevel(volume.level, 33.0 / 127);
    [volume setPanelLevel:0];
    source.reply(1); // Mute stays silent even at the one-step boundary.
    CheckLevel(source.playbackGain, 0);
    CheckLevel(volume.level, 0);
}

// A level write can take effect on the headphones even if its acknowledgment is lost.
static void CheckUnacknowledgedIncrease(BOOL disconnect) {
    VolumeSource *source = [[VolumeSource alloc] initWithDevice:(id)[NSObject new] mode:SourceModePlay
                                                          rate:48000 file:nil seconds:0 systemAudio:NO];
    source.writable = YES;
    ResonoOutputVolume *volume = [[ResonoOutputVolume alloc] initWithSource:source];
    [volume receivedRemoteVolume:25];
    [volume setPanelLevel:1];
    assert(source.lastCommand == 127);
    [volume setPanelLevel:0.1];
    assert(source.commands == 1);
    CheckLevel(source.playbackGain, 0.1); // Protect the lower level while still waiting.
    if (disconnect) {
        [volume receivedRemoteVolume:-1];
        source.reply(127); // Late completion from the closed channel.
    } else source.reply(-1);
    CheckLevel(source.playbackGain, 0.1);
    CheckLevel(volume.level, 0.1);
    [volume setPanelLevel:0.07];
    CheckLevel(source.playbackGain, 0.07); // Retain the ceiling throughout fallback.
    [volume receivedRemoteVolume:127];
    CheckLevel(volume.level, 0.07);
}

@interface VolumeSocket : L2CAPSocket
@property (nonatomic, copy) NSData *lastPacket;
@end
@implementation VolumeSocket
- (BOOL)send:(NSData *)packet { self.lastPacket = packet; return YES; }
@end

// Echo the last outgoing transaction label and PDU in a synthetic AVRCP reply.
static void Respond(VolumeSocket *socket, uint8_t code, const uint8_t *params, size_t length) {
    NSMutableData *response = [socket.lastPacket mutableCopy];
    assert(response.length >= 13);
    response.length = 13;
    uint8_t *bytes = response.mutableBytes;
    bytes[0] |= 2;
    bytes[3] = code;
    bytes[11] = 0;
    bytes[12] = (uint8_t)length;
    [response appendBytes:params length:length];
    socket.packetHandler(response);
}

static void RemoteButton(VolumeSocket *socket, uint8_t operation, BOOL release) {
    uint8_t packet[] = {0x10, 0x11, 0x0e, 0, 0x48, 0x7c, operation | (release ? 0x80 : 0), 0};
    socket.packetHandler([NSData dataWithBytes:packet length:sizeof(packet)]);
}

static void CheckRelativeButtons(void) {
    int pair[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
    VolumeSocket *socket = [[VolumeSocket alloc] initWithFD:pair[0] outMTU:128];
    AvrcpController *controller = [[AvrcpController alloc] initWithSocket:socket];
    VolumeSource *source = [VolumeSource new];
    source.playbackGain = 0.5;
    ResonoOutputVolume *volume = [[ResonoOutputVolume alloc] initWithSource:(id)source];
    __block NSUInteger otherOperations = 0;
    controller.operationHandler = ^(AvrcpOperation op) {
        if (![volume handleRemoteVolumeButton:op]) otherOperations++;
    };
    RemoteButton(socket, AvrcpOperationVolumeDown, NO);
    RemoteButton(socket, AvrcpOperationVolumeDown, YES);
    CheckLevel(source.playbackGain, 0.4375);
    RemoteButton(socket, AvrcpOperationVolumeUp, NO);
    RemoteButton(socket, AvrcpOperationVolumeUp, YES);
    CheckLevel(source.playbackGain, 0.5);
    RemoteButton(socket, AvrcpOperationPlay, NO);
    RemoteButton(socket, AvrcpOperationPlay, YES);
    assert(otherOperations == 1);

    [volume setPanelLevel:0];
    RemoteButton(socket, AvrcpOperationVolumeDown, NO);
    CheckLevel(source.playbackGain, 0);
    [volume setPanelLevel:1];
    RemoteButton(socket, AvrcpOperationVolumeUp, NO);
    CheckLevel(source.playbackGain, 1);

    [volume receivedRemoteVolume:64];
    RemoteButton(socket, AvrcpOperationVolumeDown, NO);
    CheckLevel(volume.level, 64.0 / 127);
    assert(!source.commands);
    [volume setPanelLevel:0.25]; // Readable amp rejects a write.
    RemoteButton(socket, AvrcpOperationVolumeDown, NO);
    CheckLevel(volume.level, 0.25);
    [volume receivedRemoteVolume:-1];
    RemoteButton(socket, AvrcpOperationVolumeDown, NO);
    CheckLevel(volume.level, 0.1875);
    [controller close];
    close(pair[1]);
}

static void CheckAcknowledgment(void) {
    int pair[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
    VolumeSocket *socket = [[VolumeSocket alloc] initWithFD:pair[0] outMTU:128];
    AvrcpController *controller = [[AvrcpController alloc] initWithSocket:socket];
    [controller start];
    const uint8_t capabilities[] = {3, 1, 13};
    Respond(socket, 12, capabilities, sizeof(capabilities));
    assert(controller.absoluteVolumeSupported);
    __block int result = -2;
    [controller setAbsoluteVolume:64 completion:^(int confirmed) { result = confirmed; }];
    assert(result == -2);
    const uint8_t quantized = 60;
    Respond(socket, 9, &quantized, 1);
    assert(result == 60);
    [controller setAbsoluteVolume:70 completion:^(int confirmed) { result = confirmed; }];
    Respond(socket, 10, &quantized, 1);
    assert(result == -1);

    result = -2;
    [controller setAbsoluteVolume:42 completion:^(int confirmed) { result = confirmed; }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (result == -2 && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    assert(result == -1);
    [controller close];
    close(pair[1]);
}

int main(void) {
    @autoreleasepool {
        CheckRestoredListeningLevel();
        CheckHandoffs();
        CheckAcceptedOvershoot();
        CheckUnacknowledgedIncrease(NO);
        CheckUnacknowledgedIncrease(YES);
        CheckAcknowledgment();
        CheckRelativeButtons();
    }
}
