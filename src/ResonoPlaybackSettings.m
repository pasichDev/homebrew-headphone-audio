#import "ResonoPlaybackSettings.h"
#import "A2DPProtocol.h"
#include <math.h>

@interface ResonoCodecChoiceItem : NSMenuItem
@property (nonatomic, copy) void (^choose)(void);
@end
@implementation ResonoCodecChoiceItem
- (void)apply:(id)sender { if (self.enabled && self.choose) self.choose(); }
@end

static NSMenuItem *Choice(NSString *name, BOOL selected, BOOL enabled, void (^choose)(void)) {
    ResonoCodecChoiceItem *item = [[ResonoCodecChoiceItem alloc] initWithTitle:name action:@selector(apply:) keyEquivalent:@""];
    item.target = item;
    item.enabled = enabled;
    item.state = selected ? NSControlStateValueOn : NSControlStateValueOff;
    item.choose = choose;
    return item;
}

static NSMenuItem *Message(NSString *text) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:text action:nil keyEquivalent:@""];
    item.enabled = NO;
    return item;
}

static CodecID KnownID(RemoteCodec *remote) {
    if (remote.codec) return remote.codec;
    const uint8_t *bytes = remote.element.bytes;
    if (remote.element.length >= 2 && bytes[1] == kCodecMPEG24) return CodecIDAAC;
    if (remote.element.length >= 2 && bytes[1] == kCodecSBC) return CodecIDSBC;
    if (A2DPIsVendorElement(remote.element, 0x012D, 0x00AA, 10)) return CodecIDLDAC;
    if (A2DPIsVendorElement(remote.element, kAptxVendorID, kAptxCodecID, 9)) return CodecIDAptX;
    if (A2DPIsVendorElement(remote.element, kAptxHDVendorID, kAptxHDCodecID, 9)) return CodecIDAptXHD;
    return nil;
}

static NSString *CodecName(RemoteCodec *remote) {
    CodecID codec = KnownID(remote);
    if ([codec isEqual:CodecIDSBC]) return @"SBC";
    if ([codec isEqual:CodecIDAAC]) return @"AAC";
    if ([codec isEqual:CodecIDLDAC]) return @"LDAC";
    if ([codec isEqual:CodecIDAptX]) return @"aptX";
    if ([codec isEqual:CodecIDAptXHD]) return @"aptX HD";
    return remote.name;
}

// Capability bitmaps use descending significance in the order of entries below.
static NSArray *ValuesForMask(NSUInteger mask, NSArray *values) {
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger bit = 1u << (values.count - 1);
    for (id value in values) {
        if (mask & bit) [result addObject:value];
        bit >>= 1;
    }
    return result;
}

static NSString *DescribeEndpoint(RemoteCodec *remote) {
    NSData *element = remote.element;
    const uint8_t *bytes = element.bytes;
    NSArray<NSNumber *> *rates = remote.sampleRates;
    NSArray<NSString *> *modes = @[];
    CodecID codec = KnownID(remote);
    NSString *mono = NSLocalizedString(@"Mono", nil), *stereo = NSLocalizedString(@"Stereo", nil);
    NSString *dual = NSLocalizedString(@"Dual channel", nil);
    if ([codec isEqual:CodecIDSBC] && element.length >= 6) {
        rates = ValuesForMask(bytes[2] >> 4, @[@16000, @32000, @44100, @48000]);
        modes = ValuesForMask(bytes[2] & 15, @[mono, dual, stereo, NSLocalizedString(@"Joint stereo", nil)]);
    } else if ([codec isEqual:CodecIDAAC] && element.length >= 8) {
        rates = ValuesForMask((bytes[3] << 4) | (bytes[4] >> 4),
                              @[@8000, @11025, @12000, @16000, @22050, @24000, @32000, @44100, @48000, @64000, @88200, @96000]);
        modes = ValuesForMask(bytes[4] & 15, @[mono, stereo, @"5.1", @"7.1"]);
    } else if ([codec isEqual:CodecIDLDAC] && element.length >= 10) {
        rates = ValuesForMask(bytes[8] & 63, @[@44100, @48000, @88200, @96000, @176400, @192000]);
        modes = ValuesForMask(bytes[9] & 7, @[mono, dual, stereo]);
    } else if (([codec isEqual:CodecIDAptX] || [codec isEqual:CodecIDAptXHD]) && element.length >= 9) {
        rates = ValuesForMask(bytes[8] >> 4, @[@16000, @32000, @44100, @48000]);
        modes = ValuesForMask(bytes[8] & 3, @[stereo, mono]);
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:CodecName(remote)];
    NSMutableArray *frequencies = [NSMutableArray array];
    for (NSNumber *rate in rates) [frequencies addObject:[NSString stringWithFormat:@"%g", rate.doubleValue / 1000]];
    if (frequencies.count)
        [parts addObject:[NSString stringWithFormat:NSLocalizedString(@"%@ kHz", nil), [frequencies componentsJoinedByString:@"/"]]];
    if (modes.count) [parts addObject:[modes componentsJoinedByString:@", "]];
    if (!remote.codec || !remote.sampleRates.count) [parts addObject:NSLocalizedString(@"Unavailable in this build", nil)];
    return [parts componentsJoinedByString:@" · "];
}

static NSString *const ProfilePrefix = @"PlaybackProfile.";
static NSString *const LastProfileKey = @"LastPlaybackProfileAddress";

static NSString *CanonicalAddress(NSString *address) {
    return [address.uppercaseString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
}

@implementation ResonoPlaybackSettings {
    NSUserDefaults *_defaults;
    NSString *_key;
    NSArray<RemoteCodec *> *_lastCapabilities;
}

+ (instancetype)lastProfileWithDefaults:(NSUserDefaults *)defaults {
    NSString *address = [defaults stringForKey:LastProfileKey];
    if (!address.length || ![defaults dictionaryForKey:[ProfilePrefix stringByAppendingString:address]]) {
        // Older builds already saved per-device settings, but did not record a last profile.
        NSDictionary *stored = defaults.dictionaryRepresentation;
        NSMutableArray<NSString *> *addresses = [NSMutableArray array];
        for (NSString *key in stored) {
            if ([key hasPrefix:ProfilePrefix] && key.length > ProfilePrefix.length && [stored[key] isKindOfClass:NSDictionary.class])
                [addresses addObject:[key substringFromIndex:ProfilePrefix.length]];
        }
        address = addresses.count == 1 ? addresses.firstObject : nil;
        if (!address && addresses.count) {
            NSMutableArray *outputs = [[defaults stringArrayForKey:@"AutomaticOutputs"] mutableCopy] ?: [NSMutableArray array];
            NSString *legacy = [defaults stringForKey:@"AutomaticOutput"];
            if (legacy.length) [outputs insertObject:legacy atIndex:0];
            for (NSString *output in outputs.reverseObjectEnumerator) {
                NSString *uid = CanonicalAddress(output);
                if (uid.length < 17) continue;
                NSString *candidate = [uid substringToIndex:17];
                if ([addresses containsObject:candidate]) { address = candidate; break; }
            }
        }
        if (address) [defaults setObject:address forKey:LastProfileKey];
    }
    return address ? [[self alloc] initWithDefaults:defaults deviceAddress:address] : nil;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults deviceAddress:(NSString *)address {
    if (!(self = [super init])) return nil;
    _deviceAddress = CanonicalAddress(address);
    if (!_deviceAddress.length) return nil;
    _key = [ProfilePrefix stringByAppendingString:_deviceAddress];
    _defaults = defaults;
    NSMutableArray *restored = [NSMutableArray array];
    id saved = [self profile][@"endpoints"];
    if ([saved isKindOfClass:NSArray.class]) {
        for (id data in saved) {
            if ([data isKindOfClass:NSData.class] && [data length] >= 2 && [data length] <= UINT8_MAX)
                [restored addObject:[A2DPCodec remoteCodecForElement:data]];
        }
    }
    _lastCapabilities = [restored copy];
    return self;
}

- (NSDictionary *)profile { return [_defaults dictionaryForKey:_key] ?: @{}; }

- (NSString *)displayName {
    id name = [self profile][@"displayName"];
    return [name isKindOfClass:NSString.class] && [name length] ? name : nil;
}

- (void)rememberAsLastWithName:(NSString *)name {
    if (name.length && ![name isEqual:self.displayName]) [self setValue:name forProfileField:@"displayName"];
    if (![_deviceAddress isEqual:[_defaults stringForKey:LastProfileKey]]) [_defaults setObject:_deviceAddress forKey:LastProfileKey];
}

- (void)setValue:(id)value forProfileField:(NSString *)key {
    NSMutableDictionary *profile = [[self profile] mutableCopy];
    profile[key] = value;
    [_defaults setObject:profile forKey:_key];
}

- (CodecOptions *)options {
    CodecOptions *options = [CodecOptions new];
    options.sbcXQ = YES;
    NSDictionary *profile = [self profile];
    NSString *codec = profile[@"codec"];
    if ([codec isKindOfClass:NSString.class] && [A2DPCodec codecWithID:codec]) options.preferredCodec = codec;
    id tier = profile[@"ldacPreset"];
    if ([tier isKindOfClass:NSNumber.class] && [[A2DPCodec codecWithID:CodecIDLDAC] presetWithID:[tier integerValue]])
        options.presets = @{CodecIDLDAC: tier};
    NSDictionary *storedLimits = profile[@"limits"];
    if ([storedLimits isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *limits = [NSMutableDictionary dictionary];
        for (A2DPCodec *encoder in A2DPCodec.allCodecs) {
            id limit = storedLimits[encoder.identifier];
            if ([limit isKindOfClass:NSNumber.class] && isfinite([limit doubleValue]) && [limit doubleValue] > 0)
                limits[encoder.identifier] = limit;
        }
        options.maxKbps = limits;
    }
    return options;
}

- (BOOL)videoMode { return [[[self profile] objectForKey:@"videoMode"] isEqual:@YES]; }
- (void)setVideoMode:(BOOL)videoMode { [self setValue:@(videoMode) forProfileField:@"videoMode"]; }

- (double)playbackGain {
    id stored = [self profile][@"playbackGain"];
    if (![stored isKindOfClass:NSNumber.class]) return 1;
    double gain = [stored doubleValue];
    return gain >= 0 && gain <= 1 ? gain : 1;
}
- (void)setPlaybackGain:(double)gain {
    if (gain >= 0 && gain <= 1 && gain != self.playbackGain)
        [self setValue:@(gain) forProfileField:@"playbackGain"];
}

- (NSNumber *)preferredVolume {
    id value = [self profile][@"preferredVolume"];
    if (![value isKindOfClass:NSNumber.class]) return nil;
    double level = [value doubleValue];
    return level >= 0 && level <= 1 ? value : nil;
}
- (void)setPreferredVolume:(NSNumber *)value {
    if (value && (![value isKindOfClass:NSNumber.class] || !(value.doubleValue >= 0 && value.doubleValue <= 1))) return;
    if (value != self.preferredVolume && ![value isEqual:self.preferredVolume])
        [self setValue:value forProfileField:@"preferredVolume"];
}

- (HAEQBand)equalizerBand {
    NSDictionary *band = [self profile][@"equalizer"];
    if (![band isKindOfClass:NSDictionary.class]) return HAEQDefaultBand();
    for (NSString *key in @[@"frequency", @"gain", @"q"])
        if (![band[key] isKindOfClass:NSNumber.class]) return HAEQDefaultBand();
    return HAEQNormalizeBand((HAEQBand){[band[@"frequency"] doubleValue], [band[@"gain"] doubleValue], [band[@"q"] doubleValue]});
}
- (void)setEqualizerBand:(HAEQBand)band {
    band = HAEQNormalizeBand(band);
    [self setValue:@{@"frequency": @(band.frequencyHz), @"gain": @(band.gainDB), @"q": @(band.q)} forProfileField:@"equalizer"];
}

- (void)rememberCapabilities:(NSArray<RemoteCodec *> *)codecs {
    // An interrupted discovery can finish with no endpoints. Keep the last usable list
    // for offline editing; the engine still negotiates against the current discovery.
    if (!codecs.count) return;
    _lastCapabilities = [codecs copy];
    [self setValue:[codecs valueForKey:@"element"] forProfileField:@"endpoints"];
}
- (void)rememberCodec:(CodecID)codec maximumKbps:(double)maximum {
    if (![A2DPCodec codecWithID:codec] || !isfinite(maximum) || maximum <= 0) return;
    NSDictionary *stored = [self profile][@"limits"];
    NSMutableDictionary *limits = [stored isKindOfClass:NSDictionary.class] ? [stored mutableCopy] : [NSMutableDictionary dictionary];
    limits[codec] = @(maximum);
    [self setValue:limits forProfileField:@"limits"];
}

- (BOOL)shouldStream:(NSArray<RemoteCodec *> *)codecs {
    CodecID preferred = self.options.preferredCodec;
    for (RemoteCodec *remote in codecs) {
        A2DPCodec *encoder = remote.codec ? [A2DPCodec codecWithID:remote.codec] : nil;
        if (encoder && remote.sampleRates.count &&
            (!HA_EXTENDED_CODECS || encoder.premium || [remote.codec isEqual:preferred])) return YES;
    }
    return NO;
}

- (BOOL)canSelectCodec:(CodecID)codec {
    if (![A2DPCodec codecWithID:codec]) return NO;
    for (RemoteCodec *remote in _lastCapabilities)
        if ([remote.codec isEqual:codec] && remote.sampleRates.count) return YES;
    return NO;
}
- (BOOL)selectCodec:(CodecID)codec {
    if (codec && ![self canSelectCodec:codec]) return NO;
    [self setValue:codec forProfileField:@"codec"];
    return YES;
}
- (BOOL)selectLDACPreset:(NSInteger)identifier {
    if (![self canSelectCodec:CodecIDLDAC] || ![[A2DPCodec codecWithID:CodecIDLDAC] presetWithID:identifier]) return NO;
    [self setValue:@(identifier) forProfileField:@"ldacPreset"];
    return YES;
}

- (NSArray<NSMenuItem *> *)codecItemsWithSelectionGuard:(BOOL (^)(void))canApply didChange:(void (^)(void))didChange {
    CodecID preferred = self.options.preferredCodec;
    NSMutableArray *items = [NSMutableArray arrayWithObject:Choice(NSLocalizedString(@"Automatic", nil), !preferred, YES, ^{
        if (canApply() && [self selectCodec:nil] && didChange) didChange();
    })];
    for (A2DPCodec *codec in A2DPCodec.allCodecs) {
        BOOL available = [self canSelectCodec:codec.identifier];
        if (!available && ![preferred isEqual:codec.identifier]) continue;
        [items addObject:Choice(codec.displayName, [preferred isEqual:codec.identifier], available, ^{
            if (canApply() && [self selectCodec:codec.identifier] && didChange) didChange();
        })];
    }
    if (!_lastCapabilities.count) [items addObject:Message(NSLocalizedString(@"Connect once to discover codecs", nil))];
    return items;
}

- (NSArray<NSMenuItem *> *)ldacQualityItemsForRate:(double)rate
                                selectionGuard:(BOOL (^)(void))canApply didChange:(void (^)(void))didChange {
    if (![self canSelectCodec:CodecIDLDAC]) return @[Message(NSLocalizedString(@"LDAC unavailable for this device", nil))];
    A2DPCodec *ldac = [A2DPCodec codecWithID:CodecIDLDAC];
    NSInteger current = [ldac presetForOptions:self.options].identifier;
    NSMutableArray *items = [NSMutableArray array];
    for (CodecPreset *tier in ldac.presets) {
        NSString *label = NSLocalizedString(@"Adaptive", nil);
        if (!tier.isAdaptive) {
            label = rate > 0 ? [NSString stringWithFormat:NSLocalizedString(@"%.0f kbps", nil), [tier kbpsAtSampleRate:rate]] :
                [NSString stringWithFormat:NSLocalizedString(@"%.0f / %.0f kbps (44.1 / 48 kHz families)", nil), tier.kbps44, tier.kbps];
        }
        [items addObject:Choice(label, current == tier.identifier, YES, ^{
            if (canApply() && [self selectLDACPreset:tier.identifier] && didChange) didChange();
        })];
    }
    return items;
}
- (NSArray<NSString *> *)capabilityLines {
    NSMutableOrderedSet *lines = [NSMutableOrderedSet orderedSet];
    for (RemoteCodec *codec in _lastCapabilities) [lines addObject:DescribeEndpoint(codec)];
    return lines.count ? lines.array : @[NSLocalizedString(@"Connect once to discover codecs", nil)];
}
- (NSArray<NSString *> *)healthLinesForSource:(A2DPSource *)source {
    HAMediaHealth h = source ? source.health : (HAMediaHealth){0};
    if (!h.available) return @[NSLocalizedString(@"Available during music playback", nil)];
    NSMutableArray *lines = [NSMutableArray arrayWithArray:@[
        h.writeFailures || h.droppedFrames ? NSLocalizedString(@"Drops or write errors in this stream", nil) :
            NSLocalizedString(@"No sender errors in this stream", nil),
        [NSString stringWithFormat:NSLocalizedString(@"Packets sent: %llu", nil), (unsigned long long)h.packetsSent],
        [NSString stringWithFormat:NSLocalizedString(@"Write failures: %llu", nil), (unsigned long long)h.writeFailures],
        [NSString stringWithFormat:NSLocalizedString(@"Dropped PCM frames: %llu", nil), (unsigned long long)h.droppedFrames],
        [NSString stringWithFormat:NSLocalizedString(@"Buffer-full events: %llu", nil), (unsigned long long)h.blockedWrites],
        [NSString stringWithFormat:NSLocalizedString(@"Sender queue: %.1f ms", nil), h.queuedMs]
    ]];
    double delay = source.headsetDelayMs;
    if (delay > 0) [lines addObject:[NSString stringWithFormat:NSLocalizedString(@"Headset-reported delay: %.1f ms", nil), delay]];
    return lines;
}
@end
