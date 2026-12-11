#import "ResonoPlaybackPanel.h"
#import <CoreGraphics/CoreGraphics.h>
#include <assert.h>
#include <stdio.h>

static NSControl *FindControl(NSView *view, SEL action) {
    if ([view isKindOfClass:NSControl.class] && [(NSControl *)view action] == action) return (NSControl *)view;
    for (NSView *child in view.subviews) {
        NSControl *match = FindControl(child, action);
        if (match) return match;
    }
    return nil;
}

static ResonoPlaybackPanel *OpenPanel(NSString *suite) {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    ResonoPlaybackPanel *panel = [[ResonoPlaybackPanel alloc] initWithTarget:nil action:NULL defaults:defaults];
    [panel showDevice:@"Headphones" status:@"System audio" action:@"Enable" enabled:YES streaming:NO paused:NO
                 kbps:0 trace:NULL time:0];
    return panel;
}

static void ChooseTab(NSSegmentedControl *tabs, NSInteger index) {
    assert(tabs != nil);
    tabs.selectedSegment = index;
    assert([tabs sendAction:tabs.action to:tabs.target]);
}

int main(void) {
    @autoreleasepool {
        uint32_t displays = 0;
        if (CGGetActiveDisplayList(0, NULL, &displays) != kCGErrorSuccess || !displays) {
            puts("AppKit requires a WindowServer session for the offscreen panel test.");
            return 77;
        }
        [NSApplication sharedApplication];
        NSString *suite = [@"Resono.PanelTests." stringByAppendingString:NSUUID.UUID.UUIDString];

        ResonoPlaybackPanel *first = OpenPanel(suite);
        assert(!first.detailsExpanded);
        CGFloat collapsedHeight = first.preferredContentSize.height;
        NSButton *disclosure = (id)FindControl(first.view, @selector(toggleDetails:));
        assert(disclosure != nil);
        [disclosure performClick:nil];
        assert(first.detailsExpanded && disclosure.accessibilityExpanded);
        assert(first.preferredContentSize.height > collapsedHeight);
        NSSegmentedControl *tabs = (id)FindControl(first.view, @selector(changedTab:));
        assert(tabs != nil && tabs.selectedSegment == 0);
        ChooseTab(tabs, 1);

        [first showDevice:@"Select your headphones" status:@"Disconnected" action:@"Open Settings" enabled:YES
                streaming:NO paused:NO kbps:0 trace:NULL time:0];
        [first showBattery:nil overall:-1 volume:NAN canChangeVolume:NO];
        [first showDetailsWithCapabilities:@[] health:@[] hint:nil];
        assert(first.detailsExpanded && tabs.selectedSegment == 1);

        ResonoPlaybackPanel *restored = OpenPanel(suite);
        assert(restored.detailsExpanded && restored.preferredContentSize.height > collapsedHeight);
        tabs = (id)FindControl(restored.view, @selector(changedTab:));
        assert(tabs != nil && tabs.selectedSegment == 1);
        disclosure = (id)FindControl(restored.view, @selector(toggleDetails:));
        assert(disclosure.accessibilityExpanded);
        [disclosure performClick:nil];
        assert(!restored.detailsExpanded && !disclosure.accessibilityExpanded);

        ResonoPlaybackPanel *closed = OpenPanel(suite);
        assert(!closed.detailsExpanded);
        [(NSButton *)FindControl(closed.view, @selector(toggleDetails:)) performClick:nil];
        tabs = (id)FindControl(closed.view, @selector(changedTab:));
        assert(tabs != nil && tabs.selectedSegment == 1);
        ChooseTab(tabs, 0);
        ResonoPlaybackPanel *sound = OpenPanel(suite);
        tabs = (id)FindControl(sound.view, @selector(changedTab:));
        assert(sound.detailsExpanded && tabs != nil && tabs.selectedSegment == 0);
        [[[NSUserDefaults alloc] initWithSuiteName:suite] removePersistentDomainForName:suite];
    }
}
