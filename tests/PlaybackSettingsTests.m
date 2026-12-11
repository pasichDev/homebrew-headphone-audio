#import "ResonoPlaybackSettings.h"
#import "A2DPProtocol.h"
#include <assert.h>

// Exercise the engine's negotiation with a synthetic device and no Bluetooth channel.
@interface A2DPSource (NegotiationTests)
- (void)capabilitiesDone;
- (void)configure;
- (id)chooseCodec;
@end

@interface OfflineSource : A2DPSource
@end
@implementation OfflineSource
- (void)configureAfterLinkSettles {}
@end

@interface RejectingPeer : OfflineSource
@property (nonatomic, readonly) NSUInteger configurationWrites;
@property (nonatomic, readonly) uint8_t acceptedSEID;
@end
@implementation RejectingPeer
- (void)sendCommand:(uint8_t)signal payload:(const uint8_t *)payload length:(size_t)length
              reply:(void (^)(uint8_t, const uint8_t *, size_t))reply {
    assert(signal == kSigSetConfiguration && length > 0);
    uint8_t seid = payload[0] >> 2;
    _configurationWrites++;
    assert(_configurationWrites <= 2);
    if (seid == 1) {
        const uint8_t unsupported[] = {kCatMediaCodec, 0x29};
        reply(kMsgReject, unsupported, sizeof(unsupported));
        return;
    }
    _acceptedSEID = seid;
    reply(kMsgAccept, NULL, 0);
}
- (void)openWhenQuiet:(NSUInteger)polls {}
@end

static void CheckPeerRejection(void) {
    RejectingPeer *source = [[RejectingPeer alloc] initWithDevice:(id)[NSObject new] mode:SourceModePlay rate:48000
                                                            file:nil seconds:0 systemAudio:NO];
    A2DPCodec *codec = [A2DPCodec codecWithID:CodecIDSBC];
    NSMutableArray *endpoints = [source valueForKey:@"endpoints"];
    for (NSUInteger seid = 1; seid <= 2; seid++) {
        id endpoint = [NSClassFromString(@"SinkEndpoint") new];
        [endpoint setValue:@(seid) forKey:@"seid"];
        [endpoint setValue:codec forKey:@"codec"];
        [endpoint setValue:codec.fullCapabilityElement forKey:@"codecElement"];
        [endpoints addObject:endpoint];
    }
    [source configure];
    assert(source.configurationWrites == 2 && source.acceptedSEID == 2);
    assert(!source.fallbackCodec && [source.configuration.codec isEqual:CodecIDSBC]);
    assert([[source chooseCodec] valueForKey:@"endpoint"] == endpoints[1]);

    CodecOptions *preference = [CodecOptions new];
    preference.preferredCodec = CodecIDSBC;
    [source updateOptions:preference];
    assert([[source chooseCodec] valueForKey:@"endpoint"] == endpoints[0]);
}

static void CheckAlternateEndpoint(void) {
    OfflineSource *source = [[OfflineSource alloc] initWithDevice:(id)[NSObject new] mode:SourceModePlay rate:48000
                                                             file:nil seconds:0 systemAudio:NO];
    A2DPCodec *aac = [A2DPCodec codecWithID:CodecIDAAC];
    NSMutableData *unusable = [aac.fullCapabilityElement mutableCopy];
    uint8_t *bytes = unusable.mutableBytes;
    bytes[3] = 0;
    bytes[4] &= 0x0f;
    NSMutableArray *endpoints = [source valueForKey:@"endpoints"];
    for (NSData *capability in @[unusable, aac.fullCapabilityElement, aac.fullCapabilityElement]) {
        id endpoint = [NSClassFromString(@"SinkEndpoint") new];
        [endpoint setValue:aac forKey:@"codec"];
        [endpoint setValue:capability forKey:@"codecElement"];
        [endpoints addObject:endpoint];
    }
    [source capabilitiesDone];
    assert(source.remoteCodecs.count == 2);
    assert(!source.remoteCodecs.firstObject.sampleRates.count && source.remoteCodecs.lastObject.sampleRates.count);
    id selected = [source chooseCodec];
    assert([selected valueForKey:@"endpoint"] == endpoints[1]);
    assert(![selected valueForKey:@"fallbackCodec"]);
}

static RemoteCodec *Endpoint(const uint8_t *bytes, size_t size) {
    return [A2DPCodec remoteCodecForElement:[NSData dataWithBytes:bytes length:size]];
}

static void CheckLDAC(ResonoPlaybackSettings *settings, RemoteCodec *remote) {
    A2DPCodec *encoder = [A2DPCodec codecWithID:CodecIDLDAC];
    assert([settings shouldStream:@[remote]] == (encoder != nil));
    assert([settings selectCodec:CodecIDLDAC] == (encoder != nil));
    assert(![settings selectLDACPreset:99]);
    if (!encoder) {
        assert(![settings selectLDACPreset:0]);
        assert(![settings ldacQualityItemsForRate:48000 didChange:^{}].firstObject.enabled);
        return;
    }
    assert([encoder presetForOptions:settings.options].isAdaptive);
    const double rates[] = {44100, 48000, 88200, 96000};
    const double tiers[][2] = {{909,990}, {606,660}, {303,330}};
    for (NSInteger preset = 0; preset < 3; preset++) {
        assert([settings selectLDACPreset:preset]);
        for (int i = 0; i < 4; i++) {
            CodecConfiguration *configuration = [encoder configurationForCapability:remote.element sampleRate:rates[i] options:settings.options];
            assert(configuration && configuration.nominalKbps == tiers[preset][i % 2]);
            NSArray<NSMenuItem *> *items = [settings ldacQualityItemsForRate:rates[i] didChange:^{}];
            NSUInteger selected = [items indexOfObjectPassingTest:^BOOL(NSMenuItem *item, NSUInteger index, BOOL *stop) {
                return item.state == NSControlStateValueOn;
            }];
            assert(selected != NSNotFound);
            assert(items[selected].title.doubleValue == configuration.nominalKbps);
        }
    }
    assert([settings selectLDACPreset:-1]);
    assert([encoder presetForOptions:settings.options].isAdaptive);
}

int main(void) {
    @autoreleasepool {
        CheckAlternateEndpoint();
        CheckPeerRejection();
        NSString *suite = [@"HeadphoneAudio.Test." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        ResonoPlaybackSettings *first = [[ResonoPlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"aa:bb:cc:dd:ee:01"];
        ResonoPlaybackSettings *other = [[ResonoPlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"aa:bb:cc:dd:ee:02"];
        assert(![[ResonoPlaybackSettings alloc] initWithDefaults:defaults deviceAddress:nil]);
        assert(![first shouldStream:@[]]);
        assert(![first selectCodec:CodecIDSBC]);
        A2DPCodec *aac = [A2DPCodec codecWithID:CodecIDAAC];
        RemoteCodec *native = [A2DPCodec remoteCodecForElement:aac.fullCapabilityElement];
        assert(native.sampleRates.count);
        const uint8_t ldac[] = {0,0xff,0x2d,0x01,0,0,0xaa,0,0x3c,1};
        RemoteCodec *premium = Endpoint(ldac, sizeof(ldac));
        [first rememberCapabilities:@[native, premium]];
        assert([first.capabilityLines[1] containsString:@"LDAC"]);
        assert([first.capabilityLines[1] containsString:@"44.1/48/88.2/96"]);
        assert([first shouldStream:@[native]] == !HA_EXTENDED_CODECS);
        assert([first selectCodec:CodecIDAAC] && [first shouldStream:@[native]]);
        assert(![first selectCodec:CodecIDSBC]);
        [first rememberCodec:CodecIDAAC maximumKbps:256];
        [first rememberCodec:CodecIDAAC maximumKbps:NAN];
        first.videoMode = YES;
        assert(first.playbackGain == 1);
        first.playbackGain = 0;
        first.playbackGain = NAN;
        first.equalizerBand = (HAEQBand){120, 3, 0.7};

        ResonoPlaybackSettings *restored = [[ResonoPlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"AA-BB-CC-DD-EE-01"];
        assert([restored.options.preferredCodec isEqual:CodecIDAAC]);
        assert([restored.options.maxKbps[CodecIDAAC] isEqual:@256]);
        assert(restored.videoMode && restored.equalizerBand.gainDB == 3);
        assert(restored.playbackGain == 0 && other.playbackGain == 1);
        assert([restored.capabilityLines isEqual:first.capabilityLines]);
        assert(!other.options.preferredCodec && !other.options.maxKbps.count);
        assert(!other.videoMode && other.equalizerBand.gainDB == 0 && ![other selectCodec:CodecIDAAC]);
        assert([restored selectCodec:nil] && !restored.options.preferredCodec);
        CheckLDAC(restored, premium);
        [restored rememberCapabilities:@[native]];
        assert(![restored selectCodec:CodecIDLDAC] && ![restored selectLDACPreset:0]);
        assert([restored healthLinesForSource:nil].count == 1);
        [defaults removePersistentDomainForName:suite];
    }
    return 0;
}
