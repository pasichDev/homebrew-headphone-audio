#import <AppKit/AppKit.h>
#import "BitrateTrace.h"

@interface PlaybackPanel : NSViewController
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^optionItems)(void);
- (instancetype)initWithTarget:(id)target action:(SEL)action;
- (void)showDevice:(NSString *)device status:(NSString *)status action:(NSString *)action enabled:(BOOL)enabled
       streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps
           trace:(const HABitrateTrace *)trace time:(double)time;
@end
