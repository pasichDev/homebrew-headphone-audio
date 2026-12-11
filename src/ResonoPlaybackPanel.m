#import "ResonoPlaybackPanel.h"
#import "ResonoPlaybackDetails.h"
#include <math.h>

static NSTextField *Label(CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:@""];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    return field;
}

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
    SEL _action;
    NSTextField *_device, *_status, *_value;
    NSButton *_button;
    ResonoMeterView *_meter;
    ResonoTraceView *_trace;
    NSStackView *_stack;
    NSButton *_disclosure;
    ResonoPlaybackDetails *_details;
}
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithNibName:nil bundle:nil])) { _target = target; _action = action; }
    return self;
}
- (void)loadView {
    self.view = [[ResonoPanelBackground alloc] initWithFrame:NSMakeRect(0,0,352,200)];
    _stack = [NSStackView stackViewWithViews:@[]];
    _stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _stack.alignment = NSLayoutAttributeLeading;
    _stack.spacing = 7;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_stack];
    [_stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20].active = YES;
    [_stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:17].active = YES;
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
    _disclosure.image = [NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil];
    [_disclosure setAccessibilityExpanded:NO];
    [_stack addArrangedSubview:_disclosure];
    [_stack setCustomSpacing:9 afterView:_button];
    [_disclosure.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;

    _details = [[ResonoPlaybackDetails alloc] initWithFrame:NSZeroRect];
    __weak ResonoPlaybackPanel *weakSelf = self;
    _details.codecItems = ^{ return weakSelf.codecItems ? weakSelf.codecItems() : @[]; };
    _details.ldacQualityItems = ^{ return weakSelf.ldacQualityItems ? weakSelf.ldacQualityItems() : @[]; };
    _details.dspChanged = ^(BOOL video,double frequency,double gain,double q) {
        if (weakSelf.dspChanged) weakSelf.dspChanged(video,frequency,gain,q);
    };
    _details.layoutChanged = ^{ [weakSelf fitPanel]; if (weakSelf.detailsChanged) weakSelf.detailsChanged(); };
    [_stack addArrangedSubview:_details];
    _details.hidden = YES;
    [_details.widthAnchor constraintEqualToAnchor:_stack.widthAnchor].active = YES;
}
- (BOOL)detailsExpanded { return _details != nil && !_details.hidden; }
- (void)toggleDetails:(id)sender {
    BOOL opening = !self.detailsExpanded;
    _details.hidden = !opening;
    [_disclosure setAccessibilityExpanded:opening];
    _disclosure.image = [NSImage imageWithSystemSymbolName:opening ? @"chevron.down" : @"chevron.right" accessibilityDescription:nil];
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
    NSSize size = NSMakeSize(352, ceil(_stack.fittingSize.height) + 35);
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
