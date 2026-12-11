#import "Liberty5.h"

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

BOOL Liberty5HasControlService(IOBluetoothDevice *device) { return ControlChannel(device) != 0; }

static uint8_t Sum(const uint8_t *bytes, NSUInteger length) {
    uint8_t sum = 0;
    for (NSUInteger i = 0; i < length; i++) sum += bytes[i];
    return sum;
}

@implementation Liberty5Request {
    IOBluetoothDevice *_device;
    IOBluetoothRFCOMMChannel *_channel;
    NSMutableData *_incoming;
    void (^_completion)(NSString *);
    BOOL _sentSetting;
}

- (instancetype)initWithDevice:(IOBluetoothDevice *)device {
    if ((self = [super init])) {
        _device = device;
        _incoming = [NSMutableData data];
    }
    return self;
}

- (void)finish:(NSString *)error {
    if (!_completion) return;
    void (^completion)(NSString *) = _completion;
    _completion = nil;
    [_channel setDelegate:nil];
    [_channel closeChannel];
    _channel = nil;
    completion(error);
}

- (void)enableLDAC:(void (^)(NSString *))completion {
    _completion = [completion copy];
    if (!_device.isConnected) { [self finish:@"Підключіть Liberty 5 до Mac"]; return; }
    __weak Liberty5Request *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        Liberty5Request *request = weakSelf;
        if (request) [request finish:request->_sentSetting ? nil : @"Канал керування Liberty 5 не відповідає"];
    });
    IOReturn status = [_device performSDPQuery:self];
    if (status != kIOReturnSuccess) [self openChannel];
}

- (void)sdpQueryComplete:(IOBluetoothDevice *)device status:(IOReturn)status {
    if (_completion && device == _device) [self openChannel];
}

- (void)openChannel {
    BluetoothRFCOMMChannelID channelID = ControlChannel(_device);
    if (!channelID) { [self finish:@"Сервіс керування моделі A3957 недоступний"]; return; }
    IOBluetoothRFCOMMChannel *channel = nil;
    IOReturn status = [_device openRFCOMMChannelAsync:&channel withChannelID:channelID delegate:self];
    if (status != kIOReturnSuccess) {
        [self finish:[NSString stringWithFormat:@"Mac не відкрив канал керування (0x%08x)",status]];
    } else if (_completion) _channel = channel;
}

- (void)writeCommand:(uint8_t)command value:(BOOL)includeValue {
    uint8_t bytes[] = {0x08,0xee,0,0,0,0x01,command,0,0,0x01,0};
    uint16_t length = includeValue ? 11 : 10;
    bytes[7] = (uint8_t)length;
    bytes[length-1] = Sum(bytes, length-1);
    IOReturn status = [_channel writeSync:bytes length:length];
    if (status != kIOReturnSuccess) {
        [self finish:[NSString stringWithFormat:@"Помилка передачі команди 01-%02x (0x%08x)",command,status]];
    } else if (includeValue) _sentSetting = YES;
}

- (void)rfcommChannelOpenComplete:(IOBluetoothRFCOMMChannel *)channel status:(IOReturn)status {
    if (!_completion) return;
    if (status != kIOReturnSuccess) {
        [self finish:[NSString stringWithFormat:@"Канал Soundcore недоступний (0x%08x)",status]];
        return;
    }
    _channel = channel;
    [self writeCommand:0x01 value:NO];
}

- (void)rfcommChannelData:(IOBluetoothRFCOMMChannel *)channel data:(void *)dataPointer length:(size_t)length {
    if (!_completion) return;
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
        // The A3957 state response stores its LDAC flag at body offset 129.
        BOOL ldacAlreadyEnabled = frameSize >= 140 && bytes[9 + 129] == 1;
        [_incoming replaceBytesInRange:NSMakeRange(0,frameSize) withBytes:NULL length:0];
        if (group == 1 && command == 1 && frameSize >= 140 && !_sentSetting) {
            if (ldacAlreadyEnabled) [self finish:nil];
            else [self writeCommand:0xff value:YES];
        } else if (group == 1 && (command == 0xff || command == 0x7f) && _sentSetting) {
            [self finish:nil];
        }
    }
}

- (void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel *)channel {
    [self finish:_sentSetting ? nil : @"Навушники закрили канал керування"];
}
@end
