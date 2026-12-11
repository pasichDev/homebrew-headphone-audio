#import <AppKit/AppKit.h>
#import "BitrateTrace.h"

@class ResonoBatterySnapshot;

// What the app delegate tells a view of the current pair: the menu bar panel and the window.
@protocol ResonoPlaybackPresenting <NSObject>
@property (nonatomic, readonly) BOOL trackingVolume;
- (void)showDetailsWithCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint;
- (void)showDSPWithVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable;
// Snapshot can be nil. Percent is -1 and volume is outside 0...1 when unavailable.
- (void)showBattery:(ResonoBatterySnapshot *)snapshot overall:(NSInteger)percent
             volume:(double)level canChangeVolume:(BOOL)enabled;
- (void)showDevice:(NSString *)device status:(NSString *)status action:(NSString *)action enabled:(BOOL)enabled
       streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps
           trace:(const HABitrateTrace *)trace time:(double)time;
@end

@interface ResonoPlaybackPanel : NSViewController <ResonoPlaybackPresenting>
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^optionItems)(void);
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^codecItems)(void);
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^ldacQualityItems)(void);
@property (nonatomic, copy) void (^dspChanged)(BOOL video, double frequency, double gain, double q);
@property (nonatomic, copy) void (^volumeChanged)(double level);
@property (nonatomic, readonly) BOOL trackingVolume;
@property (nonatomic, copy) void (^detailsChanged)(void);
@property (nonatomic, readonly) BOOL detailsExpanded;
- (void)showDetailsWithCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint;
- (void)showDSPWithVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable;
// Snapshot can be nil. Percent is -1 and volume is outside 0...1 when unavailable.
- (void)showBattery:(ResonoBatterySnapshot *)snapshot overall:(NSInteger)percent
             volume:(double)level canChangeVolume:(BOOL)enabled;
- (instancetype)initWithTarget:(id)target action:(SEL)action;
- (instancetype)initWithTarget:(id)target action:(SEL)action defaults:(NSUserDefaults *)defaults;
- (void)showDevice:(NSString *)device status:(NSString *)status action:(NSString *)action enabled:(BOOL)enabled
       streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps
           trace:(const HABitrateTrace *)trace time:(double)time;
@end
