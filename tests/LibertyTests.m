#import "ResonoLiberty5Request.h"
#include <assert.h>

@interface ResonoLiberty5Request (ControlTests)
- (void)timedOut;
@end

@interface Probe : ResonoLiberty5Request
@property NSMutableArray<NSData *> *frames;
@property BOOL failWrite;
@end

@implementation Probe
- (void)beginControl {
    self.frames = [NSMutableArray array];
    [self rfcommChannelOpenComplete:nil status:kIOReturnSuccess];
}
- (IOReturn)sendFrame:(NSData *)frame {
    [self.frames addObject:[frame copy]];
    return self.failWrite ? kIOReturnError : kIOReturnSuccess;
}
@end

static NSMutableData *State(uint8_t ambient, uint8_t ldac) {
    NSMutableData *state = [NSMutableData dataWithLength:154];
    uint8_t *bytes = state.mutableBytes;
    memcpy(bytes + 16, "3957", 4);
    const uint8_t modes[] = {ambient, 0x52, 1, 2, 3, 42, 3};
    memcpy(bytes + 119, modes, sizeof(modes));
    bytes[126] = 0x33;
    bytes[129] = ldac;
    return state;
}

static NSMutableData *Inbound(uint8_t group, uint8_t command, NSData *body) {
    NSUInteger length = 10 + body.length;
    uint8_t header[] = {9,255,0,0,1,group,command,(uint8_t)length,(uint8_t)(length >> 8)};
    NSMutableData *frame = [NSMutableData dataWithBytes:header length:sizeof(header)];
    if (body) [frame appendData:body];
    uint8_t checksum = 0;
    const uint8_t *bytes = frame.bytes;
    for (NSUInteger i = 0; i < frame.length; i++) checksum += bytes[i];
    [frame appendBytes:&checksum length:1];
    return frame;
}

static void Deliver(Probe *probe, uint8_t group, uint8_t command, NSData *body) {
    NSData *frame = Inbound(group, command, body);
    uint8_t *bytes = (uint8_t *)frame.bytes;
    [probe rfcommChannelData:nil data:bytes length:7];
    [probe rfcommChannelData:nil data:bytes+7 length:frame.length-7];
}

static void CheckWrite(NSData *frame, uint8_t group, uint8_t command, NSData *body) {
    const uint8_t *bytes = frame.bytes;
    assert(frame.length == body.length + 10 && bytes[0] == 8 && bytes[1] == 0xee);
    assert(bytes[5] == group && bytes[6] == command && bytes[7] == frame.length && !bytes[8]);
    if (body.length) assert(!memcmp(bytes + 9, body.bytes, body.length));
    uint8_t checksum = 0;
    for (NSUInteger i = 0; i < frame.length - 1; i++) checksum += bytes[i];
    assert(bytes[frame.length - 1] == checksum);
}

static void CheckAmbient(BOOL useUpdate) {
    Probe *probe = [[Probe alloc] initWithDevice:nil];
    __block NSUInteger completions = 0;
    [probe setAmbientMode:2 completion:^(NSString *error) { assert(!error); completions++; }];
    CheckWrite(probe.frames.lastObject, 1, 1, nil);
    Deliver(probe, 1, 1, State(0, 0));
    const uint8_t expected[] = {2, 0x52, 1, 2, 3, 42, 3};
    NSData *modes = [NSData dataWithBytes:expected length:sizeof(expected)];
    CheckWrite(probe.frames.lastObject, 6, 0x81, modes);
    Deliver(probe, 1, 0xff, nil);
    Deliver(probe, 6, 0x81, nil);
    CheckWrite(probe.frames.lastObject, 1, 1, nil);
    Deliver(probe, 1, 1, State(0, 0));
    assert(!completions && probe.frames.count == 3);
    if (useUpdate) Deliver(probe, 6, 1, modes);
    else Deliver(probe, 1, 1, State(2, 0));
    [probe timedOut];
    assert(completions == 1);
}

static void CheckErrors(void) {
    for (NSUInteger test = 0; test < 10; test++) {
        Probe *probe = [[Probe alloc] initWithDevice:nil];
        __block NSUInteger completions = 0;
        [probe setAmbientMode:1 completion:^(NSString *error) { assert(error); completions++; }];
        NSMutableData *state = State(0,0);
        uint8_t *bytes = state.mutableBytes;
        switch (test) {
            case 0: bytes[16] = 'X'; break;
            case 1: bytes[126] = 0; break;
            case 2: bytes[119] = 3; break;
            case 3: bytes[129] = 2; break;
            case 4: [state setLength:153]; break;
            case 5: [state setLength:155]; break;
            case 6: case 7: case 8: break;
            case 9: probe.failWrite = YES; break;
        }
        if (test == 8) {
            NSMutableData *frame = Inbound(1, 1, state);
            ((uint8_t *)frame.mutableBytes)[frame.length - 1] ^= 0xff;
            [probe rfcommChannelData:nil data:frame.mutableBytes length:frame.length];
            assert(probe.frames.count == 1 && !completions);
            [probe timedOut];
        } else {
            Deliver(probe, 1, 1, state);
            if (test == 6 || test == 7) {
                // Neither an ACK nor a wrong-mode notification confirms the setting.
                Deliver(probe, 6, 0x81, nil);
                const uint8_t wrong[] = {2,0,0,0,0,0,0};
                Deliver(probe, 6, 1, [NSData dataWithBytes:wrong length:sizeof(wrong)]);
                assert(!completions);
                if (test == 6) [probe timedOut];
                else [probe rfcommChannelClosed:nil];
            }
            if (test < 6) assert(probe.frames.count == 1);
        }
        assert(completions == 1);
    }
}

static void CheckLDAC(void) {
    for (NSUInteger test = 0; test < 4; test++) {
        Probe *probe = [[Probe alloc] initWithDevice:nil];
        __block NSUInteger completions = 0;
        [probe enableLDAC:^(NSString *error) { assert(!error); completions++; }];
        Deliver(probe, 1, 1, State(0, test == 0));
        if (test) {
            uint8_t on = 1;
            CheckWrite(probe.frames.lastObject, 1, 0xff, [NSData dataWithBytes:&on length:1]);
            assert(!completions);
            if (test == 1) Deliver(probe, 1, 0x7f, nil);
            else if (test == 2) [probe timedOut];
            else [probe rfcommChannelClosed:nil];
        } else assert(probe.frames.count == 1);
        assert(completions == 1);
    }
}

int main(void) {
    @autoreleasepool {
        CheckAmbient(NO);
        CheckAmbient(YES);
        CheckErrors();
        CheckLDAC();
        Probe *probe = [[Probe alloc] initWithDevice:nil];
        __block NSUInteger calls = 0;
        [probe setAmbientMode:5 completion:^(NSString *error) { assert(error); calls++; }];
        assert(calls == 1 && !probe.frames.count);
        [probe setAmbientMode:0 completion:^(NSString *error) { assert(!error); calls++; }];
        Deliver(probe, 1, 1, State(0,0));
        assert(calls == 2 && probe.frames.count == 1);
    }
    return 0;
}
