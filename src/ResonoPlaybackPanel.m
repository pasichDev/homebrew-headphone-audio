#import "ResonoPlaybackPanel.h"
#import "ResonoPlaybackDetails.h"
#import "ResonoLiberty5Request.h"
#include <math.h>

static NSString *const DetailsExpandedPreference = @"PlaybackPanelDetailsExpanded";

static NSTextField *Label(CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:@""];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    return field;
}

static NSString *Percentage(NSInteger percent) {
    return [NSNumberFormatter localizedStringFromNumber:@(percent / 100.0) numberStyle:NSNumberFormatterPercentStyle];
}

@interface ResonoBatteryReading : NSStackView
- (instancetype)initWithName:(NSString *)name;
- (void)updatePercent:(NSNumber *)value charging:(BOOL)charging;
@end

@implementation ResonoBatteryReading {
    NSString *_name;
    NSTextField *_label;
    NSImageView *_bolt;
    NSInteger _percent;
    BOOL _charging;
}
- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _name = name;
    _percent = -1;
    self.spacing = 2;
    self.alignment = NSLayoutAttributeCenterY;
    _label = Label(12, NSFontWeightMedium, NSColor.secondaryLabelColor);
    _label.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    _bolt = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"bolt.fill" accessibilityDescription:nil]];
    _bolt.contentTintColor = NSColor.systemGreenColor;
    [_bolt setAccessibilityElement:NO];
    [_bolt.widthAnchor constraintEqualToConstant:10].active = YES;
    [_bolt.heightAnchor constraintEqualToConstant:12].active = YES;
    [self addArrangedSubview:_label];
    [self addArrangedSubview:_bolt];
    self.hidden = YES;
    return self;
}
- (void)updatePercent:(NSNumber *)value charging:(BOOL)charging {
    double reported = value ? value.doubleValue : -1;
    NSInteger percent = reported >= 0 && reported <= 100 ? lround(reported) : -1;
    if (_percent == percent && _charging == charging) return;
    _percent = percent;
    _charging = charging;
    self.hidden = percent < 0;
    if (self.hidden) return;
    _label.stringValue = [NSString stringWithFormat:@"%@ %@", _name, Percentage(percent)];
    _bolt.hidden = !charging;
    NSString *description = charging
        ? [NSString stringWithFormat:NSLocalizedString(@"%@, charging", nil), _label.stringValue] : _label.stringValue;
    [_label setAccessibilityLabel:description];
    self.toolTip = description;
}
@end

@interface ResonoVolumeSlider : NSSlider
@property (nonatomic, readonly) BOOL trackingPointer;
@end
@implementation ResonoVolumeSlider
- (void)mouseDown:(NSEvent *)event {
    _trackingPointer = YES;
    [super mouseDown:event];
    _trackingPointer = NO;
}
@end

@interface ResonoTraceView : NSView
@property HABitrateTrace trace;
@property double time;
@end
@implementation ResonoTraceView
- (void)drawRect:(NSRect)dirtyRect {
    NSColor *stroke = [NSColor colorWithSRGBRed:.77 green:.77 blue:1 alpha:1];
    HADrawBitrate(NSGraphicsContext.currentContext.CGContext, self.bounds, &_trace, _time,
                  stroke.CGColor, [stroke colorWithAlphaComponent:.18].CGColor,
                  [NSColor colorWithWhite:1 alpha:.12].CGColor);
}
@end

@interface ResonoPanelBackground : NSView
@end
@implementation ResonoPanelBackground
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(dirtyRect);
}
@end

@interface ResonoMeterView : NSView
@end
@implementation ResonoMeterView
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:14 yRadius:14];
    NSColor *left = [NSColor colorWithSRGBRed:.15 green:.17 blue:.30 alpha:1];
    NSColor *right = [NSColor colorWithSRGBRed:.23 green:.22 blue:.37 alpha:1];
    [[[NSGradient alloc] initWithStartingColor:left endingColor:right] drawInBezierPath:shape angle:12];
}
@end

@implementation ResonoPlaybackPanel {
    __weak id _target;
    NSUserDefaults *_defaults;
    SEL _action;
    NSTextField *_device, *_status, *_value;
    NSButton *_button;
    ResonoMeterView *_meter;
    ResonoTraceView *_trace;
    NSStackView *_stack, *_batteryRow, *_volumeRow;
    ResonoPanelBackground *_document;
    ResonoBatteryReading *_leftCharge, *_rightCharge, *_caseCharge, *_overallCharge;
    ResonoVolumeSlider *_volume;
    NSImageView *_speaker;
    NSTextField *_volumeValue;
    NSInteger _displayedVolume;
    NSButton *_disclosure;
    ResonoPlaybackDetails *_details;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    return [self initWithTarget:target action:action defaults:NSUserDefaults.standardUserDefaults];
}
- (instancetype)initWithTarget:(id)target action:(SEL)action defaults:(NSUserDefaults *)defaults {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _target = target;
        _action = action;
        _defaults = defaults;
    }
    return self;
}
- (void)loadView {
    _document = [[ResonoPanelBackground alloc] initWithFrame:NSMakeRect(0,0,352,200)];
    NSScrollView *viewport = [[NSScrollView alloc] initWithFrame:_document.frame];
    viewport.hasVerticalScroller = YES;
    viewport.autohidesScrollers = YES;
    viewport.scrollerStyle = NSScrollerStyleOverlay;
    viewport.drawsBackground = NO;
    viewport.horizontalScrollElasticity = NSScrollElasticityNone;
    viewport.documentView = _document;
    self.view = viewport;
    _stack = [NSStackView stackViewWithViews:@[]];
    _stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _stack.alignment = NSLayoutAttributeLeading;
    _stack.spacing = 7;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_document addSubview:_stack];
    [_stack.leadingAnchor constraintEqualToAnchor:_document.leadingAnchor constant:20].active = YES;
    [_stack.topAnchor constraintEqualToAnchor:_document.topAnchor constant:17].active = YES;
    [_stack.widthAnchor constraintEqualToConstant:312].active = YES;

    NSTextField *app = Label(12, NSFontWeightSemibold, NSColor.secondaryLabelColor);
    app.stringValue = @"Headphone Audio";
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *options = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"ellipsis.circle" accessibilityDescription:nil]
                                           target:self action:@selector(openOptions:)];
    options.bordered = NO;
    options.toolTip = NSLocalizedString(@"App actions", nil);
    [options setAccessibilityLabel:options.toolTip];
    NSStackView *header = [NSStackView stackViewWithViews:@[app,spacer,options]];
    [_stack addArrangedSubview:header];
    [header.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;
    [_stack setCustomSpacing:9 afterView:header];

    _device = Label(25, NSFontWeightSemibold, NSColor.labelColor);
    _device.maximumNumberOfLines = 1;
    [_stack addArrangedSubview:_device];
    [_device.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;
    _status = [NSTextField wrappingLabelWithString:@""];
    _status.font = [NSFont systemFontOfSize:13];
    _status.textColor = NSColor.secondaryLabelColor;
    [_stack addArrangedSubview:_status];
    [_status.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;
    [_stack setCustomSpacing:14 afterView:_status];

    _leftCharge = [[ResonoBatteryReading alloc] initWithName:NSLocalizedString(@"Left", nil)];
    _rightCharge = [[ResonoBatteryReading alloc] initWithName:NSLocalizedString(@"Right", nil)];
    _caseCharge = [[ResonoBatteryReading alloc] initWithName:NSLocalizedString(@"Case", nil)];
    _overallCharge = [[ResonoBatteryReading alloc] initWithName:NSLocalizedString(@"Battery", nil)];
    _batteryRow = [NSStackView stackViewWithViews:@[_leftCharge, _rightCharge, _caseCharge, _overallCharge]];
    _batteryRow.spacing = 14;
    _batteryRow.hidden = YES;
    [_batteryRow setAccessibilityLabel:NSLocalizedString(@"Battery", nil)];
    [_stack addArrangedSubview:_batteryRow];

    _meter = [ResonoMeterView new];
    [_stack addArrangedSubview:_meter];
    [_meter.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;
    [_meter.heightAnchor constraintEqualToConstant:89].active = YES;
    NSTextField *caption = Label(11, NSFontWeightMedium, [NSColor colorWithWhite:1 alpha:.76]);
    caption.stringValue = NSLocalizedString(@"Bitrate over the last 30 s", nil);
    _value = Label(15, NSFontWeightSemibold, NSColor.whiteColor);
    _value.font = [NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightSemibold];
    _trace = [ResonoTraceView new];
    [_trace setAccessibilityElement:NO];
    for (NSView *part in @[caption, _value, _trace]) {
        part.translatesAutoresizingMaskIntoConstraints = NO;
        [_meter addSubview:part];
    }
    [NSLayoutConstraint activateConstraints:@[
        [caption.leadingAnchor constraintEqualToAnchor:_meter.leadingAnchor constant:13],
        [caption.centerYAnchor constraintEqualToAnchor:_value.centerYAnchor],
        [_value.topAnchor constraintEqualToAnchor:_meter.topAnchor constant:11],
        [_value.trailingAnchor constraintEqualToAnchor:_meter.trailingAnchor constant:-13],
        [_trace.topAnchor constraintEqualToAnchor:_value.bottomAnchor constant:7],
        [_trace.leadingAnchor constraintEqualToAnchor:caption.leadingAnchor],
        [_trace.trailingAnchor constraintEqualToAnchor:_value.trailingAnchor],
        [_trace.bottomAnchor constraintEqualToAnchor:_meter.bottomAnchor constant:-10]
    ]];
    [_stack setCustomSpacing:13 afterView:_meter];
    _speaker = [NSImageView new];
    _speaker.contentTintColor = NSColor.secondaryLabelColor;
    [_speaker setAccessibilityElement:NO];
    _volume = [[ResonoVolumeSlider alloc] initWithFrame:NSZeroRect];
    _volume.minValue = 0;
    _volume.maxValue = 1;
    _volume.continuous = YES;
    _volume.controlSize = NSControlSizeSmall;
    _volume.target = self;
    _volume.action = @selector(adjustVolume:);
    _volume.toolTip = NSLocalizedString(@"Playback volume", nil);
    [_volume setAccessibilityLabel:_volume.toolTip];
    [_volume setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _volumeValue = Label(12, NSFontWeightMedium, NSColor.secondaryLabelColor);
    _volumeValue.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    _volumeValue.alignment = NSTextAlignmentRight;
    [_volumeValue setAccessibilityElement:NO];
    _displayedVolume = -1;
    _volumeRow = [NSStackView stackViewWithViews:@[_speaker, _volume, _volumeValue]];
    _volumeRow.hidden = YES;
    _volumeRow.spacing = 9;
    _volumeRow.alignment = NSLayoutAttributeCenterY;
    [_stack addArrangedSubview:_volumeRow];
    [NSLayoutConstraint activateConstraints:@[
        [_speaker.widthAnchor constraintEqualToConstant:20],
        [_speaker.heightAnchor constraintEqualToConstant:18],
        [_volumeValue.widthAnchor constraintEqualToConstant:43],
        [_volumeRow.widthAnchor constraintEqualToAnchor:_stack.widthAnchor]
    ]];
    [_stack setCustomSpacing:11 afterView:_volumeRow];
    _button = [NSButton buttonWithTitle:@"" target:_target action:_action];
    _button.bezelStyle = NSBezelStyleRounded;
    _button.controlSize = NSControlSizeLarge;
    _button.keyEquivalent = @"\r";
    [_stack addArrangedSubview:_button];
    [_button.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;

    _disclosure = [NSButton buttonWithTitle:NSLocalizedString(@"Connection details", nil)
                                     target:self action:@selector(toggleDetails:)];
    _disclosure.bordered = NO;
    _disclosure.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    _disclosure.contentTintColor = NSColor.secondaryLabelColor;
    _disclosure.imagePosition = NSImageLeading;
    _disclosure.alignment = NSTextAlignmentLeft;
    [_stack addArrangedSubview:_disclosure];
    [_stack setCustomSpacing:9 afterView:_button];
    [_disclosure.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;

    _details = [[ResonoPlaybackDetails alloc] initWithFrame:NSZeroRect defaults:_defaults];
    __weak ResonoPlaybackPanel *weakSelf = self;
    _details.codecItems = ^{ return weakSelf.codecItems ? weakSelf.codecItems() : @[]; };
    _details.ldacQualityItems = ^{ return weakSelf.ldacQualityItems ? weakSelf.ldacQualityItems() : @[]; };
    _details.dspChanged = ^(BOOL video,double frequency,double gain,double q) {
        if (weakSelf.dspChanged) weakSelf.dspChanged(video,frequency,gain,q);
    };
    _details.layoutChanged = ^{ [weakSelf fitPanel]; if (weakSelf.detailsChanged) weakSelf.detailsChanged(); };
    [_stack addArrangedSubview:_details];
    [self applyDetailsExpanded:[_defaults boolForKey:DetailsExpandedPreference]];
    [_details.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;
}
- (void)displayVolume:(double)level {
    NSInteger percent = lround(100 * level);
    if (_displayedVolume == percent) return;
    _displayedVolume = percent;
    _volumeValue.stringValue = Percentage(percent);
    [_volume setAccessibilityValueDescription:_volumeValue.stringValue];
    NSString *symbol = percent == 0 ? @"speaker.slash.fill" : percent <= 33 ? @"speaker.wave.1.fill" :
        percent <= 66 ? @"speaker.wave.2.fill" : @"speaker.wave.3.fill";
    _speaker.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
}
- (void)adjustVolume:(NSSlider *)sender {
    if (!sender.enabled || !self.volumeChanged) return;
    [self displayVolume:sender.doubleValue];
    self.volumeChanged(sender.doubleValue);
}
- (BOOL)trackingVolume { return _volume.trackingPointer; }
- (void)showBattery:(ResonoBatterySnapshot *)snapshot overall:(NSInteger)percent
             volume:(double)level canChangeVolume:(BOOL)enabled {
    (void)self.view;
    BOOL batteryWasHidden = _batteryRow.hidden, volumeWasHidden = _volumeRow.hidden;
    [_leftCharge updatePercent:snapshot.leftPercent charging:snapshot.leftCharging];
    [_rightCharge updatePercent:snapshot.rightPercent charging:snapshot.rightCharging];
    [_caseCharge updatePercent:snapshot.casePercent charging:NO];
    BOOL noParts = _leftCharge.hidden && _rightCharge.hidden && _caseCharge.hidden;
    [_overallCharge updatePercent:noParts && percent >= 0 && percent <= 100 ? @(percent) : nil charging:NO];
    _batteryRow.hidden = noParts && _overallCharge.hidden;
    BOOL knownVolume = level >= 0 && level <= 1;
    _volumeRow.hidden = !knownVolume;
    _volume.enabled = knownVolume && enabled && self.volumeChanged != nil;
    if (knownVolume && !(_volume.enabled && _volume.trackingPointer)) {
        if (_volume.doubleValue != level) _volume.doubleValue = level;
        [self displayVolume:level];
    }
    if (batteryWasHidden != _batteryRow.hidden || volumeWasHidden != _volumeRow.hidden) [self fitPanel];
}
- (BOOL)detailsExpanded { return _details != nil && !_details.hidden; }
- (void)applyDetailsExpanded:(BOOL)expanded {
    _details.hidden = !expanded;
    [_disclosure setAccessibilityExpanded:expanded];
    _disclosure.image = [NSImage imageWithSystemSymbolName:expanded ? @"chevron.down" : @"chevron.right" accessibilityDescription:nil];
}
- (void)toggleDetails:(id)sender {
    BOOL expanded = !self.detailsExpanded;
    [self applyDetailsExpanded:expanded];
    [_defaults setBool:expanded forKey:DetailsExpandedPreference];
    if (self.detailsChanged) self.detailsChanged();
    [self fitPanel];
}
- (void)showDetailsWithCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint {
    (void)self.view;
    [_details updateCapabilities:lines health:health hint:hint];
    [self fitPanel];
}
- (void)showDSPWithVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable {
    (void)self.view;
    [_details updateVideo:video frequency:frequency gain:gain q:q editable:editable && self.dspChanged != nil];
}
- (void)fitPanel {
    [self.view layoutSubtreeIfNeeded];
    CGFloat contentHeight = ceil(_stack.fittingSize.height) + 35;
    if (_document.frame.size.height != contentHeight) [_document setFrameSize:NSMakeSize(352,contentHeight)];
    NSScreen *screen = self.view.window.screen ?: NSScreen.mainScreen;
    CGFloat available = screen ? MAX(100, NSHeight(screen.visibleFrame) - 24) : contentHeight;
    NSSize size = NSMakeSize(352, MIN(contentHeight, available));
    if (!NSEqualSizes(size, self.preferredContentSize)) self.preferredContentSize = size;
}
- (void)openOptions:(NSButton *)button {
    NSMenu *menu = [NSMenu new];
    if (self.optionItems) {
        for (NSMenuItem *item in self.optionItems()) [menu addItem:item];
        [menu addItem:NSMenuItem.separatorItem];
    }
    NSMenuItem *quit = [menu addItemWithTitle:NSLocalizedString(@"Quit Headphone Audio", nil) action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,0) inView:button];
}
- (void)showDevice:(NSString *)device status:(NSString *)status action:(NSString *)action enabled:(BOOL)enabled
       streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps
           trace:(const HABitrateTrace *)trace time:(double)time {
    (void)self.view;
    _device.stringValue = device;
    _device.toolTip = device;
    _status.stringValue = status;
    _button.title = action;
    _button.enabled = enabled;
    _meter.hidden = !(streaming || paused);
    if (!_meter.hidden) {
        _value.stringValue = streaming && kbps > 0 ? [NSString stringWithFormat:NSLocalizedString(@"%.0f kbps", nil), kbps] : @"—";
        _trace.trace = *trace;
        _trace.time = time;
        _trace.needsDisplay = YES;
    }
    [self fitPanel];
}
@end
