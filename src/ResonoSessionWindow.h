#import <AppKit/AppKit.h>
#import "ResonoPlaybackPanel.h"

// The full window: a sidebar with the pair and its sections, and one page per section.
// It shows the same state as the menu bar panel and edits it through the same callbacks.
@interface ResonoSessionWindow : NSWindowController <ResonoPlaybackPresenting>
- (instancetype)initWithTarget:(id)target action:(SEL)action;
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^codecItems)(void);
@property (nonatomic, copy) NSArray<NSMenuItem *> *(^ldacQualityItems)(void);
@property (nonatomic, copy) void (^dspChanged)(BOOL video, double frequency, double gain, double q);
@property (nonatomic, copy) void (^volumeChanged)(double level);
// Called when the window opens or closes.
@property (nonatomic, copy) void (^visibilityChanged)(void);
@property (nonatomic, readonly) BOOL visible;
// Shows the window and gives the app a Dock icon and a menu bar while it is open.
- (void)present;
@end
