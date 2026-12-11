#import "PlaybackSettings.h"
#include <assert.h>

// Exercise the engine's negotiation with a synthetic device and no Bluetooth channel.
@interface A2DPSource (NegotiationTests)
- (void)capabilitiesDone;
- (id)chooseCodec;
@end

@interface OfflineSource : A2DPSource
@end
@implementation OfflineSource
- (void)configureAfterLinkSettles {}
@end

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

static void CheckLDAC(PlaybackSettings *settings, RemoteCodec *remote) {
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
        NSString *suite = [@"HeadphoneAudio.Test." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        PlaybackSettings *first = [[PlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"aa:bb:cc:dd:ee:01"];
        PlaybackSettings *other = [[PlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"aa:bb:cc:dd:ee:02"];
        assert(![[PlaybackSettings alloc] initWithDefaults:defaults deviceAddress:nil]);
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
        first.equalizerBand = (HAEQBand){120, 3, 0.7};

        PlaybackSettings *restored = [[PlaybackSettings alloc] initWithDefaults:defaults deviceAddress:@"AA-BB-CC-DD-EE-01"];
        assert([restored.options.preferredCodec isEqual:CodecIDAAC]);
        assert([restored.options.maxKbps[CodecIDAAC] isEqual:@256]);
        assert(restored.videoMode && restored.equalizerBand.gainDB == 3);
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
