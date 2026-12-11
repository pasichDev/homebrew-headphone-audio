#import "CodecCheck.h"
#import "A2DPCodec.h"
#import "TestSources.h"

static BOOL CheckFormat(A2DPCodec *codec, NSData *element, double rate, uint16_t mtu) {
    CodecOptions *options = [CodecOptions new];
    options.sbcXQ = YES;
    CodecConfiguration *config = [codec configurationForCapability:element sampleRate:rate options:options];
    NSString *error = nil;
    id<A2DPEncoder> encoder = config ? [codec encoderForConfiguration:config outMTU:mtu options:options error:&error] : nil;
    if (!encoder.framesPerCall || config.sampleRate != rate) {
        fprintf(stderr, "%s %.0fHz MTU %u: %s\n", codec.displayName.UTF8String, rate, mtu, error.UTF8String ?: "no encoder");
        return NO;
    }
    NSMutableData *pcm = [NSMutableData dataWithLength:encoder.framesPerCall * kPCMBytesPerSample];
    ToneSource *tone = [[ToneSource alloc] initWithRate:rate seconds:1];
    size_t packets = 0;
    for (size_t frames = 0; frames < rate; frames += encoder.framesPerCall) {
        [tone read:pcm.mutableBytes frames:encoder.framesPerCall];
        NSArray<NSData *> *batch = [encoder encode:pcm.bytes error:&error];
        if (!batch) return NO;
        for (NSData *packet in batch) {
            if (!packet.length || packet.length > mtu) return NO;
            const uint8_t *data = packet.bytes;
            if (![codec.identifier isEqual:CodecIDAptX]) {
                if (packet.length <= 12 || (data[0] >> 6) != 2 ||
                    ((data[2] << 8) | data[3]) != (uint16_t)packets) return NO;
            }
            if ([codec.identifier isEqual:CodecIDLDAC]) {
                NSUInteger rateID = [@[@44100, @48000, @88200, @96000] indexOfObject:@(rate)];
                const uint8_t *configured = config.element.bytes;
                // RTP header, payload header, LDAC sync byte, then sampling and channel configuration.
                if (packet.length < 16 || data[13] != 0xaa || (data[14] >> 5) != rateID ||
                    ((data[14] >> 3) & 3) != (configured[9] == 2 ? 1 : 2)) return NO;
            }
            packets++;
        }
    }
    return packets > 0;
}
int CheckCodecs(bool includeSystemAAC) {
    NSMutableArray *expected = [@[CodecIDAAC, CodecIDSBC] mutableCopy];
#if HA_EXTENDED_CODECS
    [expected addObjectsFromArray:@[CodecIDLDAC, CodecIDAptX, CodecIDAptXHD]];
#endif
    if (A2DPCodec.allCodecs.count != expected.count) return 1;
    for (CodecID codecID in expected) {
        A2DPCodec *codec = [A2DPCodec codecWithID:codecID];
        if (!codec) return 1;
        if (!includeSystemAAC && [codecID isEqual:CodecIDAAC]) continue;
        NSMutableArray *elements = [NSMutableArray arrayWithObject:codec.fullCapabilityElement];
        if ([codecID isEqual:CodecIDLDAC]) {
            NSMutableData *dual = [codec.fullCapabilityElement mutableCopy];
            ((uint8_t *)dual.mutableBytes)[9] = 2;
            [elements addObject:dual];
        }
        NSUInteger cases = 0;
        for (NSData *element in elements) {
            NSArray *rates = [codec sampleRatesInCapability:element];
            if (!rates.count) return 1;
            for (NSNumber *rate in rates) for (NSNumber *mtu in @[@679, @895]) @autoreleasepool {
                if (!CheckFormat(codec, element, rate.doubleValue, mtu.unsignedShortValue)) {
                    fprintf(stderr, "FAIL %s %.0f Hz MTU %u\n", codec.displayName.UTF8String, rate.doubleValue, mtu.unsignedShortValue);
                    return 1;
                }
                cases++;
            }
        }
        printf("%s: %zu configurations passed\n", codec.displayName.UTF8String, (size_t)cases);
    }
    return 0;
}
