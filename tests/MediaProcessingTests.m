#import "MediaStreamer.h"
#import "SystemAudio.h"
#include <assert.h>
#include <errno.h>
#include <sys/socket.h>
#include <unistd.h>

@interface SyntheticCapture : SystemAudioSource
@property (nonatomic) uint64_t simulatedDrops;
@property (nonatomic, readonly) NSUInteger availabilityReads;
@end
@implementation SyntheticCapture {
    NSUInteger _phase;
    NSUInteger _availabilityReads;
}
- (NSUInteger)availabilityReads { return _availabilityReads; }
- (size_t)availableFrames { _availabilityReads++; return 96; }
- (size_t)queuedFrames { return 96; }
- (uint64_t)droppedFrames { return 10 + self.simulatedDrops; }
- (size_t)chunkFrames { return 96; }
- (size_t)read:(uint8_t *)out frames:(size_t)frames {
    for (size_t i = 0; i < frames; i++) {
        PutS24(out + 6*i, 0.1f * sin(2*M_PI * (_phase++ % 48) / 48.0));
        PutS24(out + 6*i + 3, 0);
    }
    return frames;
}
@end

@interface RecoveringSocket : L2CAPSocket
@end
@implementation RecoveringSocket {
    unsigned _attempts;
}
- (ssize_t)sendBytes:(const void *)bytes length:(size_t)length {
    _attempts++;
    if (_attempts == 1 || _attempts == 2) {
        errno = _attempts == 1 ? EAGAIN : EIO;
        return -1;
    }
    return [super sendBytes:bytes length:length];
}
@end

@interface EnergyEncoder : NSObject <A2DPEncoder>
@property (nonatomic) double lastPeak;
@end
@implementation EnergyEncoder
- (size_t)framesPerCall { return 96; }
- (double)bitrateKbps { return 100; }
- (NSArray<NSData *> *)encode:(const uint8_t *)pcm error:(NSString **)error {
    double peak = 0;
    for (size_t i = 0; i < self.framesPerCall; i++) {
        const uint8_t *p = pcm + 6*i;
        int32_t x = p[0] | (p[1] << 8) | (p[2] << 16);
        if (x >= 0x800000) x -= 0x1000000;
        peak = fmax(peak, fabs((double)x) / 8388608.0);
        assert(!(p[3] | p[4] | p[5]));
    }
    self.lastPeak = peak;
    return @[[NSData dataWithBytes:"p" length:1]];
}
@end

static void StreamPackets(MediaStreamer *stream, int receiver) {
    uint64_t goal = stream.health.packetsSent + 16;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    uint8_t buffer[128];
    [stream start];
    while (stream.health.packetsSent < goal && deadline.timeIntervalSinceNow > 0) {
        (void)recv(receiver, buffer, sizeof(buffer), MSG_DONTWAIT);
        usleep(2000);
    }
    [stream pause];
    assert(stream.health.packetsSent >= goal);
}

int main(void) {
    @autoreleasepool {
        int pair[2];
        assert(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
        L2CAPSocket *socket = [[RecoveringSocket alloc] initWithFD:pair[0] outMTU:895];
        SyntheticCapture *capture = [SyntheticCapture new];
        EnergyEncoder *encoder = [EnergyEncoder new];
        MediaStreamer *stream = [[MediaStreamer alloc] initWithSocket:socket rate:48000 source:capture encoder:encoder label:@"test"];
        stream.videoMode = YES;
        assert(capture.videoMode && !stream.health.available);
        stream.equalizerBand = (HAEQBand){1000, -12, 1};
        StreamPackets(stream, pair[1]);
        HAMediaHealth h = stream.health;
        assert(h.available && h.packetsSent >= 16 && h.blockedWrites >= 1 && h.writeFailures == 1 && h.droppedFrames == 0);
        assert(h.queuedMs >= 2 && h.queuedMs <= 6);
        assert(fabs(encoder.lastPeak - 0.02512) < 0.0005);
        assert(stream.playbackGain == 1);
        stream.playbackGain = 0.5;
        StreamPackets(stream, pair[1]);
        assert(fabs(encoder.lastPeak - 0.01256) < 0.0005);
        stream.playbackGain = 0;
        StreamPackets(stream, pair[1]);
        assert(encoder.lastPeak == 0);
        stream.playbackGain = 1;
        StreamPackets(stream, pair[1]);
        assert(fabs(encoder.lastPeak - 0.02512) < 0.0005);
        NSUInteger reads = capture.availabilityReads;
        capture.simulatedDrops = 48;
        assert(stream.health.droppedFrames == 48 && capture.availabilityReads == reads);
        [socket close];
        close(pair[1]);
    }
}
