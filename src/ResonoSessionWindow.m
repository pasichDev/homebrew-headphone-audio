#import "ResonoSessionWindow.h"
#import "ResonoLiberty5Request.h"
#include <math.h>

static NSTextField *Text(NSString *text, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return label;
}

static NSTextField *Wrapping(CGFloat size, NSColor *color) {
    NSTextField *label = [NSTextField wrappingLabelWithString:@""];
    label.font = [NSFont systemFontOfSize:size];
    label.textColor = color;
    label.selectable = NO;
    return label;
}

static NSStackView *Column(CGFloat spacing) {
    NSStackView *column = [NSStackView stackViewWithViews:@[]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = spacing;
    return column;
}

// Adds a view to a column and stretches it to the column's width.
static void Fill(NSStackView *column, NSView *view) {
    [column addArrangedSubview:view];
    [view.widthAnchor constraintEqualToAnchor:column.widthAnchor].active = YES;
}

static NSStackView *Row(NSString *title, NSView *control) {
    NSTextField *label = Text(title, 13, NSFontWeightRegular, NSColor.secondaryLabelColor);
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[label, spacer, control]];
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 8;
    return row;
}

static NSBox *Rule(void) {
    NSBox *rule = [NSBox new];
    rule.boxType = NSBoxSeparator;
    return rule;
}

static NSString *Percentage(double fraction) {
    return [NSNumberFormatter localizedStringFromNumber:@(fraction) numberStyle:NSNumberFormatterPercentStyle];
}

@interface ResonoWindowTrace : NSView
@property HABitrateTrace trace;
@property double time;
@end
@implementation ResonoWindowTrace
- (void)drawRect:(NSRect)dirtyRect {
    NSColor *stroke = [NSColor colorWithSRGBRed:.77 green:.77 blue:1 alpha:1];
    HADrawBitrate(NSGraphicsContext.currentContext.CGContext, self.bounds, &_trace, _time,
                  stroke.CGColor, [stroke colorWithAlphaComponent:.18].CGColor,
                  [NSColor colorWithWhite:1 alpha:.12].CGColor);
}
@end

@interface ResonoWindowMeter : NSView
@end
@implementation ResonoWindowMeter
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:14 yRadius:14];
    NSColor *left = [NSColor colorWithSRGBRed:.15 green:.17 blue:.30 alpha:1];
    NSColor *right = [NSColor colorWithSRGBRed:.23 green:.22 blue:.37 alpha:1];
    [[[NSGradient alloc] initWithStartingColor:left endingColor:right] drawInBezierPath:shape angle:12];
}
@end

@interface ResonoWindowSlider : NSSlider
@property (nonatomic, readonly) BOOL trackingPointer;
@end
@implementation ResonoWindowSlider
- (void)mouseDown:(NSEvent *)event {
    _trackingPointer = YES;
    [super mouseDown:event];
    _trackingPointer = NO;
}
@end

@interface ResonoWindowDocument : NSView
@end
@implementation ResonoWindowDocument
- (BOOL)isFlipped { return YES; }
@end

@interface ResonoSessionWindow () <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation ResonoSessionWindow {
    __weak id _target;
    SEL _action;
    NSArray<NSString *> *_sectionNames, *_sectionSymbols;
    NSTableView *_sections;
    NSTextField *_device, *_status, *_output;
    NSArray<NSStackView *> *_pages;
    NSButton *_button;
    NSTextField *_kbps;
    ResonoWindowTrace *_trace;
    NSPopUpButton *_codec, *_quality;
    NSStackView *_qualityRow, *_healthRows;
    NSArray<NSString *> *_health;
    NSArray<NSSegmentedControl *> *_modes;
    NSTextField *_battery, *_volumeValue, *_hint, *_capabilities;
    NSStackView *_batteryRow, *_volumeRow;
    ResonoWindowSlider *_volume;
    NSSlider *_frequency, *_gain, *_q;
    NSTextField *_frequencyValue, *_gainValue, *_qValue;
    NSButton *_reset;
    double _currentFrequency, _currentGain, _currentQ;
    BOOL _choosing;
}

- (instancetype)initWithTarget:(id)target action:(SEL)action {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 580)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:YES];
    if (!(self = [super initWithWindow:window])) return nil;
    _target = target;
    _action = action;
    _sectionNames = @[NSLocalizedString(@"Listening session", nil), NSLocalizedString(@"Device profile", nil),
                      NSLocalizedString(@"Compatibility", nil), NSLocalizedString(@"Audio settings", nil)];
    _sectionSymbols = @[@"waveform", @"headphones", @"checklist", @"slider.horizontal.3"];
    window.title = @"Resono";
    window.titleVisibility = NSWindowTitleHidden;
    window.titlebarAppearsTransparent = YES;
    window.releasedWhenClosed = NO;
    window.delegate = self;
    window.minSize = NSMakeSize(760, 480);
    NSSplitViewController *split = [NSSplitViewController new];
    NSSplitViewItem *sidebar = [NSSplitViewItem sidebarWithViewController:[self sidebarController]];
    sidebar.minimumThickness = 220;
    sidebar.maximumThickness = 300;
    sidebar.canCollapse = NO;
    [split addSplitViewItem:sidebar];
    [split addSplitViewItem:[NSSplitViewItem splitViewItemWithViewController:[self contentController]]];
    window.contentViewController = split;
    [window setContentSize:NSMakeSize(900, 580)];
    [window center];
    window.frameAutosaveName = @"ResonoSessionWindow";
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(willChoose:)
                                               name:NSPopUpButtonWillPopUpNotification object:nil];
    [self showSection:0];
    [self showDSPWithVideo:NO frequency:1000 gain:0 q:1 editable:NO];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

#pragma mark Sidebar

- (NSViewController *)sidebarController {
    NSViewController *controller = [NSViewController new];
    NSView *view = [NSView new];
    _device = Text(@"", 17, NSFontWeightSemibold, NSColor.labelColor);
    _status = Wrapping(12, NSColor.secondaryLabelColor);
    _status.maximumNumberOfLines = 3;
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"section"];
    _sections = [NSTableView new];
    [_sections addTableColumn:column];
    _sections.headerView = nil;
    _sections.style = NSTableViewStyleSourceList;
    _sections.rowSizeStyle = NSTableViewRowSizeStyleMedium;
    _sections.allowsEmptySelection = NO;
    _sections.dataSource = self;
    _sections.delegate = self;
    [_sections setAccessibilityLabel:@"Resono"];
    NSScrollView *list = [NSScrollView new];
    list.drawsBackground = NO;
    list.documentView = _sections;
    NSTextField *caption = Text(NSLocalizedString(@"Session output", nil), 11, NSFontWeightRegular, NSColor.secondaryLabelColor);
    _output = Text(@"macOS", 13, NSFontWeightSemibold, NSColor.labelColor);
    NSBox *rule = Rule();
    for (NSView *part in @[_device, _status, list, rule, caption, _output]) {
        part.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:part];
    }
    NSLayoutGuide *safe = view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_device.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
        [_device.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:18],
        [_device.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-14],
        [_status.topAnchor constraintEqualToAnchor:_device.bottomAnchor constant:3],
        [_status.leadingAnchor constraintEqualToAnchor:_device.leadingAnchor],
        [_status.trailingAnchor constraintEqualToAnchor:_device.trailingAnchor],
        [list.topAnchor constraintEqualToAnchor:_status.bottomAnchor constant:14],
        [list.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
        [list.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
        [list.bottomAnchor constraintEqualToAnchor:rule.topAnchor constant:-8],
        [rule.leadingAnchor constraintEqualToAnchor:_device.leadingAnchor],
        [rule.trailingAnchor constraintEqualToAnchor:_device.trailingAnchor],
        [caption.topAnchor constraintEqualToAnchor:rule.bottomAnchor constant:10],
        [caption.leadingAnchor constraintEqualToAnchor:_device.leadingAnchor],
        [caption.trailingAnchor constraintEqualToAnchor:_device.trailingAnchor],
        [_output.topAnchor constraintEqualToAnchor:caption.bottomAnchor constant:2],
        [_output.leadingAnchor constraintEqualToAnchor:_device.leadingAnchor],
        [_output.trailingAnchor constraintEqualToAnchor:_device.trailingAnchor],
        [_output.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-16]
    ]];
    controller.view = view;
    return controller;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return _sectionNames.count; }
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTableCellView *cell = [tableView makeViewWithIdentifier:@"section" owner:self];
    if (!cell) {
        cell = [NSTableCellView new];
        cell.identifier = @"section";
        NSImageView *image = [NSImageView new];
        NSTextField *text = [NSTextField labelWithString:@""];
        text.lineBreakMode = NSLineBreakByTruncatingTail;
        for (NSView *part in @[image, text]) {
            part.translatesAutoresizingMaskIntoConstraints = NO;
            [cell addSubview:part];
        }
        cell.imageView = image;
        cell.textField = text;
        [NSLayoutConstraint activateConstraints:@[
            [image.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:2],
            [image.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
            [image.widthAnchor constraintEqualToConstant:20],
            [text.leadingAnchor constraintEqualToAnchor:image.trailingAnchor constant:6],
            [text.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-2],
            [text.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor]
        ]];
    }
    cell.textField.stringValue = _sectionNames[row];
    cell.imageView.image = [NSImage imageWithSystemSymbolName:_sectionSymbols[row] accessibilityDescription:nil];
    return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    if (_sections.selectedRow >= 0) [self showSection:_sections.selectedRow];
}
- (void)showSection:(NSInteger)index {
    for (NSUInteger i = 0; i < _pages.count; i++) _pages[i].hidden = (NSInteger)i != index;
    if (_sections.selectedRow != index)
        [_sections selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
}

#pragma mark Pages

- (NSStackView *)pageWithTitle:(NSString *)title {
    NSStackView *page = Column(14);
    NSTextField *heading = Text(title, 26, NSFontWeightBold, NSColor.labelColor);
    [page addArrangedSubview:heading];
    [page setCustomSpacing:18 afterView:heading];
    return page;
}

- (NSSegmentedControl *)modeControl {
    NSSegmentedControl *mode = [NSSegmentedControl segmentedControlWithLabels:@[NSLocalizedString(@"Music", nil), NSLocalizedString(@"Video", nil)]
                                                                 trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(editedDSP:)];
    [mode setAccessibilityLabel:NSLocalizedString(@"Playback mode", nil)];
    return mode;
}

- (NSPopUpButton *)choiceNamed:(NSString *)name {
    NSPopUpButton *choice = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    choice.menu.autoenablesItems = NO;
    [choice addItemWithTitle:@"—"];
    [choice.widthAnchor constraintGreaterThanOrEqualToConstant:150].active = YES;
    [choice setAccessibilityLabel:name];
    return choice;
}

- (NSSlider *)sliderNamed:(NSString *)title minimum:(double)min maximum:(double)max
                     page:(NSStackView *)page value:(NSTextField * __strong *)valueLabel {
    NSSlider *slider = [NSSlider sliderWithValue:min minValue:min maxValue:max target:self action:@selector(editedDSP:)];
    slider.continuous = NO;
    [slider setAccessibilityLabel:title];
    [slider.widthAnchor constraintGreaterThanOrEqualToConstant:240].active = YES;
    NSTextField *value = Text(@"—", 12, NSFontWeightRegular, NSColor.labelColor);
    value.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    value.alignment = NSTextAlignmentRight;
    [value.widthAnchor constraintEqualToConstant:76].active = YES;
    NSStackView *adjust = [NSStackView stackViewWithViews:@[slider, value]];
    adjust.spacing = 8;
    Fill(page, Row(title, adjust));
    *valueLabel = value;
    return slider;
}

- (NSStackView *)sessionPage {
    NSStackView *page = [self pageWithTitle:_sectionNames[0]];
    ResonoWindowMeter *meter = [ResonoWindowMeter new];
    NSTextField *caption = Text(NSLocalizedString(@"Bluetooth bitrate", nil), 12, NSFontWeightSemibold, [NSColor colorWithWhite:1 alpha:.82]);
    _kbps = Text(@"—", 20, NSFontWeightSemibold, NSColor.whiteColor);
    _kbps.font = [NSFont monospacedDigitSystemFontOfSize:20 weight:NSFontWeightSemibold];
    _trace = [ResonoWindowTrace new];
    [_trace setAccessibilityElement:NO];
    NSTextField *earlier = Text(NSLocalizedString(@"30 seconds ago", nil), 10, NSFontWeightRegular, [NSColor colorWithWhite:1 alpha:.7]);
    NSTextField *now = Text(NSLocalizedString(@"Now", nil), 10, NSFontWeightRegular, [NSColor colorWithWhite:1 alpha:.7]);
    for (NSView *part in @[caption, _kbps, _trace, earlier, now]) {
        part.translatesAutoresizingMaskIntoConstraints = NO;
        [meter addSubview:part];
    }
    [NSLayoutConstraint activateConstraints:@[
        [meter.heightAnchor constraintEqualToConstant:164],
        [caption.leadingAnchor constraintEqualToAnchor:meter.leadingAnchor constant:20],
        [caption.centerYAnchor constraintEqualToAnchor:_kbps.centerYAnchor],
        [_kbps.topAnchor constraintEqualToAnchor:meter.topAnchor constant:16],
        [_kbps.trailingAnchor constraintEqualToAnchor:meter.trailingAnchor constant:-20],
        [_trace.topAnchor constraintEqualToAnchor:_kbps.bottomAnchor constant:12],
        [_trace.leadingAnchor constraintEqualToAnchor:caption.leadingAnchor],
        [_trace.trailingAnchor constraintEqualToAnchor:_kbps.trailingAnchor],
        [_trace.bottomAnchor constraintEqualToAnchor:earlier.topAnchor constant:-8],
        [earlier.leadingAnchor constraintEqualToAnchor:caption.leadingAnchor],
        [earlier.bottomAnchor constraintEqualToAnchor:meter.bottomAnchor constant:-12],
        [now.trailingAnchor constraintEqualToAnchor:_kbps.trailingAnchor],
        [now.centerYAnchor constraintEqualToAnchor:earlier.centerYAnchor]
    ]];
    Fill(page, meter);

    _button = [NSButton buttonWithTitle:@"" target:_target action:_action];
    _button.bezelStyle = NSBezelStyleRounded;
    _button.controlSize = NSControlSizeLarge;
    [page addArrangedSubview:_button];
    [page setCustomSpacing:22 afterView:_button];

    NSStackView *quality = Column(10);
    [quality addArrangedSubview:Text(NSLocalizedString(@"Codec and quality", nil), 15, NSFontWeightSemibold, NSColor.labelColor)];
    _codec = [self choiceNamed:NSLocalizedString(@"Codec", nil)];
    _quality = [self choiceNamed:NSLocalizedString(@"LDAC quality", nil)];
    Fill(quality, Row(NSLocalizedString(@"Codec", nil), _codec));
    _qualityRow = Row(NSLocalizedString(@"LDAC quality", nil), _quality);
    Fill(quality, _qualityRow);
    NSSegmentedControl *mode = [self modeControl];
    Fill(quality, Row(NSLocalizedString(@"Playback mode", nil), mode));

    NSStackView *health = Column(10);
    [health addArrangedSubview:Text(NSLocalizedString(@"Connection health", nil), 15, NSFontWeightSemibold, NSColor.labelColor)];
    _healthRows = Column(8);
    Fill(health, _healthRows);

    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    NSStackView *columns = [NSStackView stackViewWithViews:@[quality, divider, health]];
    columns.alignment = NSLayoutAttributeTop;
    columns.distribution = NSStackViewDistributionFill;
    columns.spacing = 28;
    [quality.widthAnchor constraintEqualToAnchor:health.widthAnchor].active = YES;
    [divider.heightAnchor constraintEqualToAnchor:columns.heightAnchor].active = YES;
    Fill(page, columns);
    _modes = @[mode];
    return page;
}

- (NSStackView *)devicePage {
    NSStackView *page = [self pageWithTitle:_sectionNames[1]];
    _battery = Text(@"—", 13, NSFontWeightMedium, NSColor.labelColor);
    _battery.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    _batteryRow = Row(NSLocalizedString(@"Battery", nil), _battery);
    Fill(page, _batteryRow);
    _volume = [ResonoWindowSlider sliderWithValue:0 minValue:0 maxValue:1 target:self action:@selector(adjustVolume:)];
    [_volume setAccessibilityLabel:NSLocalizedString(@"Playback volume", nil)];
    [_volume.widthAnchor constraintGreaterThanOrEqualToConstant:240].active = YES;
    _volumeValue = Text(@"—", 12, NSFontWeightRegular, NSColor.labelColor);
    _volumeValue.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    _volumeValue.alignment = NSTextAlignmentRight;
    [_volumeValue.widthAnchor constraintEqualToConstant:76].active = YES;
    NSStackView *adjust = [NSStackView stackViewWithViews:@[_volume, _volumeValue]];
    adjust.spacing = 8;
    _volumeRow = Row(NSLocalizedString(@"Playback volume", nil), adjust);
    Fill(page, _volumeRow);
    _hint = Wrapping(13, NSColor.secondaryLabelColor);
    _hint.hidden = YES;
    Fill(page, _hint);
    return page;
}

- (NSStackView *)compatibilityPage {
    NSStackView *page = [self pageWithTitle:_sectionNames[2]];
    [page addArrangedSubview:Text(NSLocalizedString(@"Headphone capabilities", nil), 15, NSFontWeightSemibold, NSColor.labelColor)];
    _capabilities = Wrapping(13, NSColor.labelColor);
    _capabilities.selectable = YES;
    Fill(page, _capabilities);
    return page;
}

- (NSStackView *)audioPage {
    NSStackView *page = [self pageWithTitle:_sectionNames[3]];
    NSSegmentedControl *mode = [self modeControl];
    Fill(page, Row(NSLocalizedString(@"Playback mode", nil), mode));
    Fill(page, Rule());
    _reset = [NSButton buttonWithTitle:NSLocalizedString(@"Reset EQ", nil) target:self action:@selector(resetEQ:)];
    NSStackView *heading = Row(NSLocalizedString(@"Parametric EQ", nil), _reset);
    NSTextField *name = heading.arrangedSubviews.firstObject;
    name.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    name.textColor = NSColor.labelColor;
    Fill(page, heading);
    _frequency = [self sliderNamed:NSLocalizedString(@"Frequency", nil) minimum:log10(40.) maximum:log10(16000.) page:page value:&_frequencyValue];
    _gain = [self sliderNamed:NSLocalizedString(@"Gain", nil) minimum:-12 maximum:12 page:page value:&_gainValue];
    _q = [self sliderNamed:NSLocalizedString(@"Q factor", nil) minimum:0.25 maximum:8 page:page value:&_qValue];
    _modes = [_modes arrayByAddingObject:mode];
    return page;
}

- (NSViewController *)contentController {
    NSViewController *controller = [NSViewController new];
    NSScrollView *scroll = [NSScrollView new];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.automaticallyAdjustsContentInsets = YES;
    ResonoWindowDocument *document = [ResonoWindowDocument new];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.documentView = document;
    _pages = @[[self sessionPage], [self devicePage], [self compatibilityPage], [self audioPage]];
    NSStackView *stack = Column(0);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.detachesHiddenViews = YES;
    for (NSStackView *page in _pages) Fill(stack, page);
    [document addSubview:stack];
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [stack.topAnchor constraintEqualToAnchor:document.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:28],
        [stack.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-28],
        [stack.bottomAnchor constraintEqualToAnchor:document.bottomAnchor constant:-24]
    ]];
    controller.view = scroll;
    return controller;
}

#pragma mark Choices

// Menus are built when they open, so a periodic refresh never replaces one in use.
- (void)willChoose:(NSNotification *)notification {
    NSPopUpButton *choice = notification.object;
    NSArray<NSMenuItem *> *items = nil;
    if (choice == _codec) items = self.codecItems ? self.codecItems() : nil;
    else if (choice == _quality) items = self.ldacQualityItems ? self.ldacQualityItems() : nil;
    else return;
    if (!items.count) return;
    _choosing = YES;
    [choice.menu removeAllItems];
    NSMenuItem *selected = nil;
    for (NSMenuItem *item in items) {
        [choice.menu addItem:item];
        if (item.state == NSControlStateValueOn) selected = item;
    }
    if (selected) [choice selectItem:selected];
    dispatch_async(dispatch_get_main_queue(), ^{ self->_choosing = NO; });
}

- (void)updateChoice:(NSPopUpButton *)choice items:(NSArray<NSMenuItem *> *)items {
    if (_choosing) return;
    NSMenuItem *selected = nil;
    BOOL selectable = NO;
    for (NSMenuItem *item in items) {
        if (!selected && item.state == NSControlStateValueOn) selected = item;
        if (item.enabled && !item.separatorItem) selectable = YES;
    }
    NSString *title = selected.title ?: items.firstObject.title ?: @"—";
    if (choice.numberOfItems != 1 || ![choice.titleOfSelectedItem isEqualToString:title]) {
        [choice removeAllItems];
        [choice addItemWithTitle:title];
    }
    choice.enabled = selectable;
}

#pragma mark Presenting

- (BOOL)visible { return self.window.visible; }
- (BOOL)trackingVolume { return _volume.trackingPointer; }

- (void)showDevice:(NSString *)device status:(NSString *)status action:(NSString *)action enabled:(BOOL)enabled
       streaming:(BOOL)streaming paused:(BOOL)paused kbps:(double)kbps
           trace:(const HABitrateTrace *)trace time:(double)time {
    _device.stringValue = device ?: @"";
    _device.toolTip = device;
    _status.stringValue = status ?: @"";
    _button.title = action ?: @"";
    _button.enabled = enabled;
    [_button sizeToFit];
    BOOL session = streaming || paused;
    _output.stringValue = session ? @"Resono" : @"macOS";
    _kbps.stringValue = streaming && kbps > 0 ? [NSString stringWithFormat:NSLocalizedString(@"%.0f kbps", nil), kbps] : @"—";
    _trace.trace = session && trace ? *trace : (HABitrateTrace){0};
    _trace.time = time;
    _trace.needsDisplay = YES;
}

- (void)showBattery:(ResonoBatterySnapshot *)snapshot overall:(NSInteger)percent
             volume:(double)level canChangeVolume:(BOOL)enabled {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSArray *names = @[NSLocalizedString(@"Left", nil), NSLocalizedString(@"Right", nil), NSLocalizedString(@"Case", nil)];
    NSArray *values = @[snapshot.leftPercent ?: NSNull.null, snapshot.rightPercent ?: NSNull.null, snapshot.casePercent ?: NSNull.null];
    BOOL charging[] = {snapshot.leftCharging, snapshot.rightCharging, NO};
    for (NSUInteger i = 0; i < names.count; i++) {
        if (values[i] == NSNull.null) continue;
        NSString *part = [NSString stringWithFormat:@"%@ %@", names[i], Percentage([values[i] doubleValue] / 100)];
        [parts addObject:charging[i] ? [NSString stringWithFormat:NSLocalizedString(@"%@, charging", nil), part] : part];
    }
    if (!parts.count && percent >= 0 && percent <= 100) [parts addObject:Percentage(percent / 100.0)];
    _batteryRow.hidden = parts.count == 0;
    _battery.stringValue = [parts componentsJoinedByString:@"  ·  "];
    BOOL knownVolume = level >= 0 && level <= 1;
    _volumeRow.hidden = !knownVolume;
    _volume.enabled = knownVolume && enabled && self.volumeChanged != nil;
    if (knownVolume && !(_volume.enabled && _volume.trackingPointer)) {
        _volume.doubleValue = level;
        _volumeValue.stringValue = Percentage(level);
        [_volume setAccessibilityValueDescription:_volumeValue.stringValue];
    }
}

- (void)adjustVolume:(NSSlider *)sender {
    if (!sender.enabled || !self.volumeChanged) return;
    _volumeValue.stringValue = Percentage(sender.doubleValue);
    self.volumeChanged(sender.doubleValue);
}

- (void)showHealth:(NSArray<NSString *> *)lines {
    if ([_health isEqualToArray:lines]) return;
    _health = [lines copy];
    for (NSView *row in _healthRows.arrangedSubviews.copy) [row removeFromSuperview];
    for (NSString *line in lines) {
        // Lines arrive as "Name: value". A line without a value is a summary.
        NSRange colon = [line rangeOfString:@": " options:NSBackwardsSearch];
        if (colon.location == NSNotFound) {
            NSTextField *summary = Wrapping(13, NSColor.secondaryLabelColor);
            summary.stringValue = line;
            Fill(_healthRows, summary);
            continue;
        }
        NSTextField *value = Text([line substringFromIndex:NSMaxRange(colon)], 13, NSFontWeightSemibold, NSColor.labelColor);
        value.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightSemibold];
        [value setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        Fill(_healthRows, Row([line substringToIndex:colon.location], value));
        Fill(_healthRows, Rule());
    }
}

- (void)showDetailsWithCapabilities:(NSArray<NSString *> *)lines health:(NSArray<NSString *> *)health hint:(NSString *)hint {
    [self updateChoice:_codec items:self.codecItems ? self.codecItems() : @[]];
    NSArray *quality = self.ldacQualityItems ? self.ldacQualityItems() : @[];
    [self updateChoice:_quality items:quality];
    _qualityRow.hidden = quality.count == 0;
    [self showHealth:health.count ? health : @[NSLocalizedString(@"Live transport measurements appear during playback.", nil)]];
    NSString *capabilities = lines.count ? [lines componentsJoinedByString:@"\n"] :
        NSLocalizedString(@"Start a music session to read this pair’s codecs and sample rates.", nil);
    if (![_capabilities.stringValue isEqualToString:capabilities]) _capabilities.stringValue = capabilities;
    _hint.stringValue = hint ?: @"";
    _hint.hidden = !hint.length;
}

- (void)showDSPWithVideo:(BOOL)video frequency:(double)frequency gain:(double)gain q:(double)q editable:(BOOL)editable {
    editable = editable && self.dspChanged != nil;
    _currentFrequency = fmin(16000, fmax(40, frequency));
    _currentGain = fmin(12, fmax(-12, gain));
    _currentQ = fmin(8, fmax(0.25, q));
    for (NSSegmentedControl *mode in _modes) {
        mode.selectedSegment = video ? 1 : 0;
        mode.enabled = editable;
    }
    _frequency.doubleValue = log10(_currentFrequency);
    _gain.doubleValue = _currentGain;
    _q.doubleValue = _currentQ;
    _frequencyValue.stringValue = [NSString localizedStringWithFormat:NSLocalizedString(@"%.0f Hz", nil), _currentFrequency];
    _gainValue.stringValue = [NSString localizedStringWithFormat:NSLocalizedString(@"%+.1f dB", nil), _currentGain];
    _qValue.stringValue = [NSString localizedStringWithFormat:@"%.2f", _currentQ];
    [_frequency setAccessibilityValueDescription:_frequencyValue.stringValue];
    [_gain setAccessibilityValueDescription:_gainValue.stringValue];
    [_q setAccessibilityValueDescription:_qValue.stringValue];
    for (NSControl *control in @[_frequency, _gain, _q]) control.enabled = editable;
    _reset.enabled = editable && (_currentGain != 0 || _currentFrequency != 1000 || _currentQ != 1);
}

- (void)editedDSP:(NSControl *)sender {
    double frequency = sender == _frequency ? round(pow(10, _frequency.doubleValue)) : _currentFrequency;
    double gain = sender == _gain ? round(_gain.doubleValue * 2) / 2 : _currentGain;
    double q = sender == _q ? round(_q.doubleValue * 100) / 100 : _currentQ;
    BOOL video = [sender isKindOfClass:NSSegmentedControl.class] ? [(NSSegmentedControl *)sender selectedSegment] == 1
                                                                 : _modes.firstObject.selectedSegment == 1;
    [self showDSPWithVideo:video frequency:frequency gain:gain q:q editable:YES];
    if (self.dspChanged) self.dspChanged(video, frequency, gain, q);
}

- (void)resetEQ:(id)sender {
    BOOL video = _modes.firstObject.selectedSegment == 1;
    [self showDSPWithVideo:video frequency:1000 gain:0 q:1 editable:YES];
    if (self.dspChanged) self.dspChanged(video, 1000, 0, 1);
}

#pragma mark Window

- (NSMenu *)mainMenu {
    NSMenu *bar = [NSMenu new];
    NSMenuItem *app = [bar addItemWithTitle:@"Resono" action:nil keyEquivalent:@""];
    app.submenu = [[NSMenu alloc] initWithTitle:@"Resono"];
    [app.submenu addItemWithTitle:NSLocalizedString(@"About Resono", nil) action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [app.submenu addItem:NSMenuItem.separatorItem];
    [app.submenu addItemWithTitle:NSLocalizedString(@"Hide Resono", nil) action:@selector(hide:) keyEquivalent:@"h"];
    [app.submenu addItem:NSMenuItem.separatorItem];
    [app.submenu addItemWithTitle:NSLocalizedString(@"Quit Resono", nil) action:@selector(terminate:) keyEquivalent:@"q"];
    NSString *windowTitle = NSLocalizedString(@"Window", nil);
    NSMenuItem *window = [bar addItemWithTitle:windowTitle action:nil keyEquivalent:@""];
    window.submenu = [[NSMenu alloc] initWithTitle:windowTitle];
    [window.submenu addItemWithTitle:NSLocalizedString(@"Minimize", nil) action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [window.submenu addItemWithTitle:NSLocalizedString(@"Close", nil) action:@selector(performClose:) keyEquivalent:@"w"];
    NSApp.windowsMenu = window.submenu;
    return bar;
}

- (void)present {
    if (!NSApp.mainMenu) NSApp.mainMenu = [self mainMenu];
    NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
    [NSApp activate];
    [self.window makeKeyAndOrderFront:nil];
    if (self.visibilityChanged) self.visibilityChanged();
}

- (void)windowWillClose:(NSNotification *)notification {
    // Back to a menu bar app once the window is gone.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.window.visible) NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
        if (self.visibilityChanged) self.visibilityChanged();
    });
}
@end
