#import <AppKit/AppKit.h>

@interface ResonoPlaybackDetails : NSStackView
- (instancetype)initWithFrame:(NSRect)frame defaults:(NSUserDefaults *)defaults;
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^codecItems)(void);
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^ldacQualityItems)(void);
@property (nonatomic, copy) void (^dspChanged)(BOOL video, double frequency, double gain, double q);
@property (nonatomic, copy) void (^layoutChanged)(void);
- (void)updateCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint;
- (void)updateVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable;
@end
