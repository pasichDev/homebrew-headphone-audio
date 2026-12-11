#import "ResonoLiberty5Request.h"

// The Liberty 5 service and command layout are published in OpenSCQ30's A3957 profile.
static BluetoothRFCOMMChannelID ControlChannel(IOBluetoothDevice *device) {
    if (!device.isPaired || !device.isConnected) return 0;
    const uint8_t bytes[] = {0x0c,0xf1,0x2d,0x31,0xfa,0xc3,0x45,0x53,0xbd,0x80,0xd6,0x83,0x2e,0x7b,0x39,0x57};
    IOBluetoothSDPUUID *uuid = [IOBluetoothSDPUUID uuidWithBytes:bytes length:sizeof(bytes)];
    IOBluetoothSDPServiceRecord *record = [device getServiceRecordForUUID:uuid];
    BluetoothRFCOMMChannelID channel = 0;
    if (record && [record getRFCOMMChannelID:&channel] == kIOReturnSuccess) return channel;
    return 0;
}

static BOOL IsLiberty5(IOBluetoothDevice *device) {
    NSString *name = [device.name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    return [name isEqual:@"soundcore liberty 5"] || [name isEqual:@"liberty 5"] || [name isEqual:@"a3957"];
}

BOOL Liberty5HasControlService(IOBluetoothDevice *device) {
    return IsLiberty5(device) && ControlChannel(device) != 0;
}

static uint8_t Sum(const uint8_t *bytes, NSUInteger length) {
    uint8_t sum = 0;
    for (NSUInteger i = 0; i < length; i++) sum += bytes[i];
    return sum;
}

// Liberty 5 reports ten levels, encoded from 0 to 9. A missing component reports 0xff.
static NSNumber *BatteryPercent(uint8_t level) {
    return level < 10 ? @((level + 1) * 10) : nil;
}

@implementation ResonoBatterySnapshot
- (instancetype)initWithStateBytes:(const uint8_t *)bytes {
    if ((self = [super init])) {
        _leftPercent = BatteryPercent(bytes[2]);
        _rightPercent = BatteryPercent(bytes[3]);
        _casePercent = BatteryPercent(bytes[37]);
        _leftCharging = _leftPercent != nil && bytes[4] == 1;
        _rightCharging = _rightPercent != nil && bytes[5] == 1;
    }
    return self;
}
@end

typedef NS_ENUM(NSUInteger, LibertyOperation) { LibertyReadBattery, LibertyEnableLDAC, LibertySetAmbientMode };
typedef void (^LibertyCompletion)(ResonoBatterySnapshot *, NSString *);

@implementation ResonoLiberty5Request {
    IOBluetoothDevice *_device;
    IOBluetoothRFCOMMChannel *_channel;
    NSMutableData *_incoming;
    LibertyCompletion _completion;
    LibertyOperation _operation;
    NSInteger _ambientMode;
    NSUInteger _generation;
    BOOL _sentSetting, _requestedConfirmation, _openingChannel;
}

- (instancetype)initWithDevice:(IOBluetoothDevice *)device {
    if ((self = [super init])) {
        _device = device;
        _incoming = [NSMutableData data];
    }
    return self;
}

- (void)finishWithBattery:(ResonoBatterySnapshot *)snapshot error:(NSString *)error {
    if (!_completion) return;
    LibertyCompletion completion = _completion;
    _completion = nil;
    _openingChannel = NO;
    [_channel setDelegate:nil];
    [_channel closeChannel];
    _channel = nil;
    completion(snapshot, error);
}

- (void)finish:(NSString *)error {
    [self finishWithBattery:nil error:error];
}

- (void)cancel {
    [self finish:[NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil].localizedDescription];
}

- (void)readBattery:(LibertyCompletion)completion {
    [self start:LibertyReadBattery ambientMode:0 completion:completion];
}

- (void)enableLDAC:(void (^)(NSString *))completion {
    [self start:LibertyEnableLDAC ambientMode:0 completion:^(ResonoBatterySnapshot *snapshot, NSString *error) {
        completion(error);
    }];
}

- (void)setAmbientMode:(NSInteger)mode completion:(void (^)(NSString *))completion {
    if (mode < 0 || mode > 2) {
        completion(NSLocalizedString(@"Unrecognized Liberty 5 response. Use the soundcore app.", nil));
        return;
    }
    [self start:LibertySetAmbientMode ambientMode:mode completion:^(ResonoBatterySnapshot *snapshot, NSString *error) {
        completion(error);
    }];
}

- (void)start:(LibertyOperation)operation ambientMode:(NSInteger)mode completion:(LibertyCompletion)completion {
    if (_completion) {
        completion(nil, NSLocalizedString(@"A headphone setting change is already in progress.", nil));
        return;
    }
    _operation = operation;
    _ambientMode = mode;
    _completion = [completion copy];
    _sentSetting = NO;
    _requestedConfirmation = NO;
    [_incoming setLength:0];
    NSUInteger generation = ++_generation;
    __weak ResonoLiberty5Request *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        ResonoLiberty5Request *request = weakSelf;
        if (request && request->_generation == generation) [request timedOut];
    });
    [self beginControl];
}

- (void)timedOut {
    if (_sentSetting && _operation == LibertySetAmbientMode) {
        [self finish:NSLocalizedString(@"Liberty 5 did not confirm the noise control change.", nil)];
    } else {
        // Enabling LDAC can reboot the headphones before they acknowledge the write.
        [self finish:_sentSetting ? nil : NSLocalizedString(@"Liberty 5 control channel is not responding.", nil)];
    }
}

- (void)beginControl {
    if (!_device.isConnected || !IsLiberty5(_device)) {
        [self finish:NSLocalizedString(@"Connect Liberty 5 to your Mac.", nil)];
        return;
    }
    // Scheduled reads use the paired device's cached service record.
    if (_operation == LibertyReadBattery) { [self openChannel]; return; }
    IOReturn status = [_device performSDPQuery:self];
    if (status != kIOReturnSuccess) [self openChannel];
}

- (void)sdpQueryComplete:(IOBluetoothDevice *)device status:(IOReturn)status {
    if (_completion && _operation != LibertyReadBattery && device == _device && !_channel && !_openingChannel) [self openChannel];
}

- (void)closeUnusedChannel:(IOBluetoothRFCOMMChannel *)channel {
    id delegate = channel.delegate;
    if (delegate == self || (!delegate && channel.isOpen)) {
        [channel setDelegate:nil];
        [channel closeChannel];
    }
}

- (void)openChannel {
    BluetoothRFCOMMChannelID channelID = ControlChannel(_device);
    if (!channelID) { [self finish:NSLocalizedString(@"The A3957 control service is unavailable.", nil)]; return; }
    IOBluetoothRFCOMMChannel *channel = nil;
    NSUInteger generation = _generation;
    _openingChannel = YES;
    IOReturn status = [_device openRFCOMMChannelAsync:&channel withChannelID:channelID delegate:self];
    if (!_completion || generation != _generation) {
        if (channel != _channel) [self closeUnusedChannel:channel];
        return;
    }
    _openingChannel = NO;
    if (status == kIOReturnSuccess) {
        _channel = channel;
    } else {
        [self finish:[NSString stringWithFormat:NSLocalizedString(@"The Mac could not open the control channel (0x%08x).", nil),status]];
    }
}

- (IOReturn)sendFrame:(NSData *)frame {
    return [_channel writeSync:(void *)frame.bytes length:(UInt16)frame.length];
}

- (void)writeGroup:(uint8_t)group command:(uint8_t)command payload:(NSData *)body {
    uint8_t header[] = {0x08,0xee,0,0,0,group,command,(uint8_t)(10 + body.length),0};
    NSMutableData *frame = [NSMutableData dataWithBytes:header length:sizeof(header)];
    if (body) [frame appendData:body];
    uint8_t checksum = Sum(frame.bytes, frame.length);
    [frame appendBytes:&checksum length:1];
    IOReturn status = [self sendFrame:frame];
    if (status != kIOReturnSuccess) {
        [self finish:[NSString stringWithFormat:NSLocalizedString(@"Could not send command %02x-%02x (0x%08x).", nil),group,command,status]];
    }
}

- (void)readAmbientConfirmation {
    if (!_completion || _requestedConfirmation) return;
    _requestedConfirmation = YES;
    [self writeGroup:1 command:1 payload:nil];
}

- (void)handleGroup:(uint8_t)group command:(uint8_t)command body:(NSData *)body {
    const uint8_t *bytes = body.bytes;
    if (group == 1 && command == 1) {
        // The A3957 battery fields precede the settings block. Its opaque bytes
        // can change independently of the battery layout (byte 126 can be 0x32 or 0x33).
        BOOL recognized = body.length == 154 && !memcmp(bytes + 16, "3957", 4);
        if (_operation != LibertyReadBattery && recognized)
            recognized = bytes[126] == 0x33 && bytes[119] <= 2 && bytes[129] <= 1;
        if (!recognized) {
            [self finish:NSLocalizedString(@"Unrecognized Liberty 5 response. Use the soundcore app.", nil)];
            return;
        }
        if (_operation == LibertyReadBattery) {
            [self finishWithBattery:[[ResonoBatterySnapshot alloc] initWithStateBytes:bytes] error:nil];
            return;
        }
        if (_operation == LibertyEnableLDAC) {
            if (bytes[129]) { [self finish:nil]; return; }
            if (_sentSetting) return;
            _sentSetting = YES;
            uint8_t on = 1;
            [self writeGroup:1 command:0xff payload:[NSData dataWithBytes:&on length:1]];
        } else {
            if (bytes[119] == _ambientMode) { [self finish:nil]; return; }
            if (_sentSetting) return;
            uint8_t settings[7];
            memcpy(settings, bytes + 119, sizeof(settings));
            settings[0] = (uint8_t)_ambientMode;
            _sentSetting = YES;
            [self writeGroup:6 command:0x81 payload:[NSData dataWithBytes:settings length:sizeof(settings)]];
            // Some firmware sends a mode update without an ACK. Read the full state
            // once as a fallback when the earbuds emit neither.
            NSUInteger generation = _generation;
            __weak ResonoLiberty5Request *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                ResonoLiberty5Request *request = weakSelf;
                if (request && request->_generation == generation) [request readAmbientConfirmation];
            });
        }
    } else if (_sentSetting && _operation == LibertySetAmbientMode && group == 6) {
        if (command == 1 && body.length == 7 && bytes[0] == _ambientMode) [self finish:nil];
        else if (command == 0x81) [self readAmbientConfirmation];
    } else if (_sentSetting && _operation == LibertyEnableLDAC && group == 1 && (command == 0xff || command == 0x7f)) {
        [self finish:nil];
    }
}

- (void)rfcommChannelOpenComplete:(IOBluetoothRFCOMMChannel *)channel status:(IOReturn)status {
    if (!_completion || (channel != _channel && !(_openingChannel && !_channel && channel.delegate == self))) {
        // The open can finish after cancellation or after a new request has started.
        [self closeUnusedChannel:channel];
        return;
    }
    if (status != kIOReturnSuccess) {
        [self finish:[NSString stringWithFormat:NSLocalizedString(@"Soundcore control channel unavailable (0x%08x).", nil),status]];
        return;
    }
    _channel = channel;
    [self writeGroup:1 command:1 payload:nil];
}

- (void)rfcommChannelData:(IOBluetoothRFCOMMChannel *)channel data:(void *)dataPointer length:(size_t)length {
    if (!_completion || channel != _channel) return;
    [_incoming appendBytes:dataPointer length:length];
    const uint8_t header[] = {0x09,0xff,0,0,1};
    while (_incoming.length >= 9 && _completion) {
        const uint8_t *bytes = _incoming.bytes;
        size_t frameSize = (size_t)bytes[7] | ((size_t)bytes[8] << 8);
        if (memcmp(bytes, header, sizeof(header)) || frameSize < 10 || frameSize > 4096) {
            [_incoming replaceBytesInRange:NSMakeRange(0, 1) withBytes:NULL length:0];
            continue;
        }
        if (frameSize > _incoming.length) return;
        BOOL valid = Sum(bytes, frameSize-1) == bytes[frameSize-1];
        if (!valid) {
            [_incoming replaceBytesInRange:NSMakeRange(0, 1) withBytes:NULL length:0];
            continue;
        }
        uint8_t group = bytes[5], command = bytes[6];
        NSData *body = [NSData dataWithBytes:bytes + 9 length:frameSize - 10];
        [_incoming replaceBytesInRange:NSMakeRange(0,frameSize) withBytes:NULL length:0];
        [self handleGroup:group command:command body:body];
    }
}

- (void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel *)channel {
    if (channel != _channel) return;
    [self finish:_sentSetting && _operation == LibertyEnableLDAC ? nil : NSLocalizedString(@"The headphones closed the control channel.", nil)];
}
@end
