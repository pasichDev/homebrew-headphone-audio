#import <AppKit/AppKit.h>
#import "A2DPSource.h"
#import "AudioProcessing.h"

NS_ASSUME_NONNULL_BEGIN

// One profile per Bluetooth device; all mutations and menu actions run on the main thread.
@interface ResonoPlaybackSettings : NSObject
+ (nullable instancetype)lastProfileWithDefaults:(NSUserDefaults *)defaults;
- (nullable instancetype)initWithDefaults:(NSUserDefaults *)defaults deviceAddress:(nullable NSString *)address;
@property (nonatomic, readonly) NSString *deviceAddress;
@property (nonatomic, readonly, nullable) NSString *displayName;
- (void)rememberAsLastWithName:(nullable NSString *)name;
@property (nonatomic, readonly) CodecOptions *options;
@property (nonatomic) HAEQBand equalizerBand;
@property (nonatomic) BOOL videoMode;
@property (nonatomic) double playbackGain;
@property (nonatomic, copy, nullable) NSNumber *preferredVolume;
- (void)rememberCapabilities:(NSArray<RemoteCodec *> *)codecs;
- (void)rememberCodec:(CodecID)codec maximumKbps:(double)maximum;
- (BOOL)shouldStream:(NSArray<RemoteCodec *> *)codecs;
- (BOOL)selectCodec:(nullable CodecID)codec;
- (BOOL)selectLDACPreset:(NSInteger)identifier;
// Revalidate the displayed pair when a tracked menu item is invoked, before persisting its selection.
- (NSArray<NSMenuItem *> *)codecItemsWithSelectionGuard:(BOOL (^)(void))canApply didChange:(void (^)(void))didChange;
- (NSArray<NSMenuItem *> *)ldacQualityItemsForRate:(double)rate
                                selectionGuard:(BOOL (^)(void))canApply didChange:(void (^)(void))didChange;
@property (nonatomic, readonly) NSArray<NSString *> *capabilityLines;
- (NSArray<NSString *> *)healthLinesForSource:(nullable A2DPSource *)source;
@end

NS_ASSUME_NONNULL_END
