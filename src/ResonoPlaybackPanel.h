#import <AppKit/AppKit.h>
#import "BitrateTrace.h"

@interface ResonoPlaybackPanel : NSViewController
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^optionItems)(void);
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^codecItems)(void);
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^ldacQualityItems)(void);
@property (nonatomic, copy) void (^dspChanged)(BOOL video, double frequency, double gain, double q);
@property (nonatomic, copy) void (^detailsChanged)(void);
@property (nonatomic, readonly) BOOL detailsExpanded;
- (void)showDetailsWithCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint;
- (void)showDSPWithVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable;
- (instancetype)initWithTarget:(id)target action:(SEL)action;
- (void)showDevice:(NSString *)device status:(NSString *)status action:(NSString *)action enabled:(BOOL)enabled
       streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps
           trace:(const HABitrateTrace *)trace time:(double)time;
@end
