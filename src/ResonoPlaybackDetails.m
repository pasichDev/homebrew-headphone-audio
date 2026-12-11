#import "ResonoPlaybackDetails.h"
#include <math.h>

static NSString *const ConnectionTabPreference = @"PlaybackPanelConnectionTabSelected";

static const CGFloat ContentWidth = 300;

static NSStackView *Column(void) {
    NSStackView *column = [NSStackView stackViewWithViews:@[]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = 8;
    return column;
}

static NSTextField *Text(NSString *text, CGFloat size, NSFontWeight weight) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    return label;
}

static NSStackView *Row(NSString *title, NSView *control) {
    NSTextField *label = Text(title, 12, NSFontWeightMedium);
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[label,spacer,control]];
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 5;
    [row.widthAnchor constraintEqualToConstant:ContentWidth].active = YES;
    return row;
}

@interface ResonoDetailDocument : NSView
@end
@implementation ResonoDetailDocument
- (BOOL)isFlipped { return YES; }
@end

@implementation ResonoPlaybackDetails {
    NSUserDefaults *_defaults;
    NSSegmentedControl *_tabs, *_mode;
    NSButton *_codec, *_quality, *_reset;
    NSStackView *_sound, *_connection, *_qualityRow;
    NSSlider *_frequency, *_gain, *_q;
    NSTextField *_frequencyValue, *_gainValue, *_qValue;
    NSTextField *_capabilities, *_health, *_playbackHint;
    NSScrollView *_scroll;
    ResonoDetailDocument *_document;
    NSLayoutConstraint *_scrollHeight;
    double _currentFrequency, _currentGain, _currentQ;
}

- (instancetype)initWithFrame:(NSRect)frame {
    return [self initWithFrame:frame defaults:NSUserDefaults.standardUserDefaults];
}
- (instancetype)initWithFrame:(NSRect)frame defaults:(NSUserDefaults *)defaults {
    if (!(self = [super initWithFrame:frame])) return nil;
    _defaults = defaults;
    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;
    self.spacing = 12;
    _tabs = [NSSegmentedControl segmentedControlWithLabels:@[NSLocalizedString(@"Sound", nil),NSLocalizedString(@"Connection", nil)]
                                             trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changedTab:)];
    _tabs.selectedSegment = [_defaults boolForKey:ConnectionTabPreference] ? 1 : 0;
    _tabs.segmentDistribution = NSSegmentDistributionFillEqually;
    [_tabs setAccessibilityLabel:NSLocalizedString(@"Connection details", nil)];
    [self addArrangedSubview:_tabs];
    [_tabs.widthAnchor constraintEqualToConstant:312].active = YES;

    _sound = Column();
    _playbackHint = [NSTextField wrappingLabelWithString:@""];
    _playbackHint.font = [NSFont systemFontOfSize:12];
    _playbackHint.textColor = NSColor.secondaryLabelColor;
    _playbackHint.hidden = YES;
    [_sound addArrangedSubview:_playbackHint];
    [_playbackHint.widthAnchor constraintEqualToConstant:ContentWidth].active = YES;
    _codec = [self choiceFor:NSLocalizedString(@"Codec", nil) action:@selector(chooseCodec:)];
    _quality = [self choiceFor:NSLocalizedString(@"LDAC quality", nil) action:@selector(chooseQuality:)];
    [_sound addArrangedSubview:Row(NSLocalizedString(@"Codec", nil), _codec)];
    _qualityRow = Row(NSLocalizedString(@"LDAC quality", nil), _quality);
    [_sound addArrangedSubview:_qualityRow];
    _mode = [NSSegmentedControl segmentedControlWithLabels:@[NSLocalizedString(@"Music", nil),NSLocalizedString(@"Video", nil)]
                                             trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(editedDSP:)];
    _mode.controlSize = NSControlSizeSmall;
    [_mode setAccessibilityLabel:NSLocalizedString(@"Playback mode", nil)];
    [_sound addArrangedSubview:Row(NSLocalizedString(@"Playback mode", nil), _mode)];
    NSBox *rule = [NSBox new];
    rule.boxType = NSBoxSeparator;
    [_sound addArrangedSubview:rule];
    [rule.widthAnchor constraintEqualToConstant:ContentWidth].active = YES;
    _reset = [NSButton buttonWithTitle:NSLocalizedString(@"Reset EQ", nil) target:self action:@selector(resetEQ:)];
    _reset.controlSize = NSControlSizeSmall;
    [_sound addArrangedSubview:Row(NSLocalizedString(@"Parametric EQ", nil), _reset)];
    _frequency = [self addSlider:NSLocalizedString(@"Frequency", nil) minimum:log10(40.) maximum:log10(16000.) valueLabel:&_frequencyValue];
    _gain = [self addSlider:NSLocalizedString(@"Gain", nil) minimum:-12 maximum:12 valueLabel:&_gainValue];
    _q = [self addSlider:NSLocalizedString(@"Q factor", nil) minimum:0.25 maximum:8 valueLabel:&_qValue];

    _connection = Column();
    _capabilities = [self addInformation:NSLocalizedString(@"Headphone capabilities", nil)];
    _health = [self addInformation:NSLocalizedString(@"Connection health", nil)];

    _document = [ResonoDetailDocument new];
    _scroll = [NSScrollView new];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _scroll.horizontalScrollElasticity = NSScrollElasticityNone;
    _scroll.documentView = _document;
    [self addArrangedSubview:_scroll];
    [_scroll.widthAnchor constraintEqualToConstant:312].active = YES;
    _scrollHeight = [_scroll.heightAnchor constraintEqualToConstant:120];
    _scrollHeight.active = YES;
    [self changedTab:nil];
    [self updateVideo:NO frequency:1000 gain:0 q:1 editable:NO];
    return self;
}

- (NSButton *)choiceFor:(NSString *)name action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:@"—" target:self action:action];
    button.controlSize = NSControlSizeSmall;
    button.image = [NSImage imageWithSystemSymbolName:@"chevron.up.chevron.down" accessibilityDescription:nil];
    button.imagePosition = NSImageTrailing;
    [button.widthAnchor constraintLessThanOrEqualToConstant:185].active = YES;
    [(NSButtonCell *)button.cell setLineBreakMode:NSLineBreakByTruncatingTail];
    [button setAccessibilityLabel:name];
    return button;
}
- (NSSlider *)addSlider:(NSString *)title minimum:(double)min maximum:(double)max valueLabel:(NSTextField * __strong *)valueLabel {
    NSSlider *slider = [NSSlider sliderWithValue:min minValue:min maxValue:max target:self action:@selector(editedDSP:)];
    slider.controlSize = NSControlSizeSmall;
    slider.continuous = NO;
    [slider setAccessibilityLabel:title];
    [slider.widthAnchor constraintEqualToConstant:117].active = YES;
    NSTextField *value = Text(@"—", 11, NSFontWeightRegular);
    value.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    value.alignment = NSTextAlignmentRight;
    [value.widthAnchor constraintEqualToConstant:65].active = YES;
    NSStackView *adjust = [NSStackView stackViewWithViews:@[slider,value]];
    adjust.alignment = NSLayoutAttributeCenterY;
    adjust.spacing = 5;
    [_sound addArrangedSubview:Row(title,adjust)];
    *valueLabel = value;
    return slider;
}
- (NSTextField *)addInformation:(NSString *)heading {
    [_connection addArrangedSubview:Text(heading, 12, NSFontWeightSemibold)];
    NSTextField *value = [NSTextField wrappingLabelWithString:@""];
    value.font = [NSFont systemFontOfSize:12];
    value.textColor = NSColor.secondaryLabelColor;
    [value.widthAnchor constraintEqualToConstant:ContentWidth].active = YES;
    [_connection addArrangedSubview:value];
    [_connection setCustomSpacing:13 afterView:value];
    return value;
}
- (void)changedTab:(id)sender {
    for (NSView *view in _document.subviews.copy) [view removeFromSuperview];
    [_document addSubview:_tabs.selectedSegment == 0 ? _sound : _connection];
    [self fitDocument];
    [_document scrollPoint:NSZeroPoint];
    if (sender) {
        [_defaults setBool:(_tabs.selectedSegment == 1) forKey:ConnectionTabPreference];
        if (self.layoutChanged) self.layoutChanged();
    }
}
- (void)fitDocument {
    NSStackView *page = _tabs.selectedSegment == 0 ? _sound : _connection;
    CGFloat height = MAX(1, ceil(page.fittingSize.height));
    _document.frame = NSMakeRect(0,0,ContentWidth,height);
    page.frame = _document.bounds;
    // The document scrolls independently on small displays and for long endpoint lists.
    _scrollHeight.constant = MIN(220, height);
}
- (void)updateButton:(NSButton *)button choices:(NSArray<NSMenuItem *> *)items {
    NSMenuItem *selected = nil;
    for (NSMenuItem *item in items)
        if (item.state == NSControlStateValueOn) { selected = item; break; }
    NSString *title = selected.title ?: items.firstObject.title ?: @"—";
    button.title = title;
    button.toolTip = title;
    button.enabled = items.count > 0 && [items indexOfObjectPassingTest:^BOOL(NSMenuItem *item, NSUInteger idx, BOOL *stop) {
        return item.enabled && !item.separatorItem;
    }] != NSNotFound;
    [button setAccessibilityValue:title];
}
- (void)openChoices:(NSArray<NSMenuItem *> *)items button:(NSButton *)button {
    if (!items.count) return;
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    NSMenuItem *selected = nil;
    for (NSMenuItem *item in items) {
        [menu addItem:item];
        if (item.state == NSControlStateValueOn) selected = item;
    }
    [menu popUpMenuPositioningItem:selected atLocation:NSMakePoint(0,NSMaxY(button.bounds)) inView:button];
}
- (void)chooseCodec:(NSButton *)button { if (self.codecItems) [self openChoices:self.codecItems() button:button]; }
- (void)chooseQuality:(NSButton *)button { if (self.ldacQualityItems) [self openChoices:self.ldacQualityItems() button:button]; }

- (void)updateCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint {
    _playbackHint.hidden = !hint.length;
    _playbackHint.stringValue = hint ?: @"";
    [self updateButton:_codec choices:self.codecItems ? self.codecItems() : @[]];
    NSArray *quality = self.ldacQualityItems ? self.ldacQualityItems() : @[];
    [self updateButton:_quality choices:quality];
    _qualityRow.hidden = quality.count == 0;
    NSString *caps = lines.count ? [lines componentsJoinedByString:@"\n"] :
        NSLocalizedString(@"Start a music session to read this pair’s codecs and sample rates.", nil);
    NSString *stats = health.count ? [health componentsJoinedByString:@"\n"] :
        NSLocalizedString(@"Live transport measurements appear during playback.", nil);
    if (![_capabilities.stringValue isEqualToString:caps]) _capabilities.stringValue = caps;
    if (![_health.stringValue isEqualToString:stats]) _health.stringValue = stats;
    [self fitDocument];
}
- (void)updateVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable {
    _currentFrequency = fmin(16000, fmax(40, frequency));
    _currentGain = fmin(12, fmax(-12, gain));
    _currentQ = fmin(8, fmax(0.25, q));
    _mode.selectedSegment = video ? 1 : 0;
    _frequency.doubleValue = log10(_currentFrequency);
    _gain.doubleValue = _currentGain;
    _q.doubleValue = _currentQ;
    _frequencyValue.stringValue = [NSString localizedStringWithFormat:NSLocalizedString(@"%.0f Hz", nil), _currentFrequency];
    _gainValue.stringValue = [NSString localizedStringWithFormat:NSLocalizedString(@"%+.1f dB", nil), _currentGain];
    _qValue.stringValue = [NSString localizedStringWithFormat:@"%.2f", _currentQ];
    [_frequency setAccessibilityValueDescription:_frequencyValue.stringValue];
    [_gain setAccessibilityValueDescription:_gainValue.stringValue];
    [_q setAccessibilityValueDescription:_qValue.stringValue];
    for (NSControl *control in @[_mode,_frequency,_gain,_q]) control.enabled = editable && self.dspChanged != nil;
    _reset.enabled = editable && self.dspChanged && (_currentGain != 0 || _currentFrequency != 1000 || _currentQ != 1);
}
- (void)editedDSP:(NSControl *)sender {
    double frequency = sender == _frequency ? round(pow(10, _frequency.doubleValue)) : _currentFrequency;
    double gain = sender == _gain ? round(_gain.doubleValue * 2) / 2 : _currentGain;
    double q = sender == _q ? round(_q.doubleValue * 100) / 100 : _currentQ;
    BOOL video = _mode.selectedSegment == 1;
    [self updateVideo:video frequency:frequency gain:gain q:q editable:YES];
    if (self.dspChanged) self.dspChanged(video,frequency,gain,q);
}
- (void)resetEQ:(id)sender {
    BOOL video = _mode.selectedSegment == 1;
    [self updateVideo:video frequency:1000 gain:0 q:1 editable:YES];
    if (self.dspChanged) self.dspChanged(video,1000,0,1);
}
@end
