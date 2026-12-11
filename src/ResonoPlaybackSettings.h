#import <AppKit/AppKit.h>
#import "A2DPSource.h"
#import "AudioProcessing.h"

NS_ASSUME_NONNULL_BEGIN

// One profile per Bluetooth device; all mutations and menu actions run on the main thread.
@interface ResonoPlaybackSettings : NSObject
- (nullable instancetype)initWithDefaults:(NSUserDefaults *)defaults deviceAddress:(nullable NSString *)address;
@property (nonatomic, readonly) CodecOptions *options;
@property (nonatomic) HAEQBand equalizerBand;
@property (nonatomic) BOOL videoMode;
@property (nonatomic) double playbackGain;
- (void)rememberCapabilities:(NSArray<RemoteCodec *> *)codecs;
- (void)rememberCodec:(CodecID)codec maximumKbps:(double)maximum;
- (BOOL)shouldStream:(NSArray<RemoteCodec *> *)codecs;
- (BOOL)selectCodec:(nullable CodecID)codec;
- (BOOL)selectLDACPreset:(NSInteger)identifier;
- (NSArray<NSMenuItem *> *)codecItemsDidChange:(void (^)(void))didChange;
- (NSArray<NSMenuItem *> *)ldacQualityItemsForRate:(double)rate didChange:(void (^)(void))didChange;
@property (nonatomic, readonly) NSArray<NSString *> *capabilityLines;
- (NSArray<NSString *> *)healthLinesForSource:(nullable A2DPSource *)source;
@end

NS_ASSUME_NONNULL_END
